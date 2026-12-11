/// Fic Tracker: start-up.
///
/// Opens the library, loads the theme, makes the scheduled backup if one is due,
/// then shows the app. Nothing is sent anywhere.
library;

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/ao3/fetch/ao3_client.dart';
import 'core/ao3/fetch/page_source.dart';
import 'core/ao3/fetch/webview_page_source.dart';
import 'core/ao3/write/bookmark_tag_writer.dart';
import 'core/auth/secure_session_store.dart';
import 'core/auth/session.dart';
import 'core/backup/backup_service.dart';
import 'core/db/app_database.dart';
import 'core/db/dao/settings_dao.dart';
import 'core/db/dao/sync_dao.dart';
import 'core/db/dao/work_dao.dart';
import 'core/downloads/download_models.dart';
import 'core/downloads/download_queue.dart';
import 'core/downloads/download_service.dart';
import 'core/downloads/download_store.dart';
import 'core/models/work.dart';
import 'core/reader/book_opener.dart';
import 'core/reader/reader_store.dart';
import 'core/sync/sync_models.dart';
import 'core/sync/sync_scheduler.dart';
import 'core/sync/sync_service.dart';
import 'core/updates/update_controller.dart';
import 'core/updates/update_service.dart';
import 'theme/theme_controller.dart';
import 'ui/common/ao3_browser.dart';

const String kAppVersion = '0.6.0';

/// The in-app sync timer. Held here so the timer keeps running for the life of
/// the app, and so the next start-up step can find it.
SyncScheduler? syncScheduler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final Directory support = await getApplicationSupportDirectory();
  final String root = support.path;
  final AppDatabase database = AppDatabase(
    filePath: p.join(root, 'fic_tracker.sqlite'),
  );

  String? startupNotice;
  try {
    await database.open();
  } on NewerDatabaseVersion catch (error) {
    runApp(_StartupProblem(message: error.toString()));
    return;
  } on DatabaseMigrationFailure catch (error) {
    if (!database.isOpen) {
      runApp(_StartupProblem(message: error.toString()));
      return;
    }
    startupNotice = error.message;
  } on Object catch (error) {
    runApp(_StartupProblem(
      message: 'Fic Tracker could not open the library.\n\n$error',
    ));
    return;
  }

  final SettingsDao settings = SettingsDao.fromAppDatabase(database);
  final WorkDao workDao = WorkDao.fromAppDatabase(database);
  final ThemeController themes = ThemeController(settings);
  await themes.load();

  final BackupService backups = BackupService(
    database: database,
    settings: settings,
    defaultFolder: Directory(p.join(root, 'backups')),
  );

  try {
    final BackupInfo? made = await backups.runScheduledIfDue();
    if (made != null && !made.isVerified) {
      startupNotice = <String>[
        if (startupNotice != null) startupNotice,
        'The scheduled backup did not pass its check: '
            '${made.note ?? 'unknown problem'}. Make a new backup from Settings.',
      ].join('\n');
    }
  } on Object catch (error) {
    startupNotice = <String>[
      if (startupNotice != null) startupNotice,
      'The scheduled backup did not finish: $error',
    ].join('\n');
  }

  // AO3 has no API. On Windows the session cookie cannot be read out of the
  // built-in browser, so pages are read inside that browser, where the
  // signed-in session already lives. On Android the cookie is read and kept
  // in secure storage, and pages are read normally.
  final SyncDao syncDao = SyncDao(database);
  final SessionStore sessionStore;
  final Ao3PageSource pageSource;
  if (Platform.isWindows) {
    sessionStore = Ao3BrowserSessionStore(browser: Ao3Browser.instance);
    pageSource = WebViewPageSource(channel: Ao3Browser.instance);
  } else {
    final SecureSessionStore secure = SecureSessionStore();
    sessionStore = secure;
    pageSource = Ao3Client(session: secure.load);
  }

  // Bookmark tag editing waits in the same queue as every other AO3 request,
  // so the one-at-a-time rule holds for a write too.
  Ao3WriteSource.shared = pageSource;

  final SyncService syncService = SyncService(
    source: pageSource,
    sessionStore: sessionStore,
    workDao: workDao,
    syncDao: syncDao,
    settings: settings,
    backupService: backups,
  );
  // The "Wi-Fi only" switch needs a network check. It is set here so the
  // sync engine itself stays free of platform code.
  final Connectivity connectivity = Connectivity();
  Future<bool> onWifi() async {
    final List<ConnectivityResult> results =
        await connectivity.checkConnectivity();
    return results.contains(ConnectivityResult.wifi);
  }

  syncService.isOnWifi = onWifi;

  // Downloads and the reader share the same AO3 reader, so every request still
  // waits its turn in the one queue.
  final DownloadStore downloadStore = DownloadStore.fromAppDatabase(database);
  final ReaderStore readerStore = ReaderStore.fromAppDatabase(database);
  final DownloadService downloads = DownloadService(
    source: pageSource,
    workDao: workDao,
    store: downloadStore,
    settings: settings,
    syncDao: syncDao,
    rootFolder: root,
    opener: const BookOpener(),
  );
  downloads.isOnWifi = onWifi;
  try {
    await downloads.loadSettings();
  } on Object {
    // A broken setting falls back to the defaults, which download nothing on
    // their own.
  }
  final DownloadQueue downloadQueue = DownloadQueue(
    service: downloads,
    store: downloadStore,
    workDao: workDao,
  );
  // A queue that was running when the app closed is not running now. Mark it
  // paused, so the screen offers Resume instead of pretending it is working.
  try {
    final DownloadJob? openJob = await downloadQueue.openJob();
    if (openJob != null && openJob.state == DownloadJobState.running) {
      await downloadStore.setJobState(openJob.id!, DownloadJobState.paused);
    }
  } on Object {
    // A queue that cannot be read is left alone; nothing is lost.
  }

  // "Keep my next To Be Read stories offline" fills the list when the app opens.
  // It is off by default, and it only asks for works with no file yet.
  if (downloads.settings.offlineQueueOn) {
    try {
      if (await downloadQueue.openJob() == null) {
        final List<Work> missing = await downloads.offlineQueueWorks(
          downloads.settings.offlineQueueCount,
        );
        if (missing.isNotEmpty) {
          final int jobId = await downloadQueue.createJob(
            works: missing,
            formats: downloads.settings.formats,
            kind: DownloadSource.offlineQueue,
          );
          unawaited(downloadQueue.start(jobId));
        }
      }
    } on Object {
      // A list that cannot be filled is left for the Downloads screen.
    }
  }

  // Automatic downloads are off until I turn them on. When they are on, a sync
  // that finished well may start a queue; the queue still waits for AO3.
  syncService.onFinished = (SyncOutcome outcome) async {
    if (!outcome.isSuccess) {
      return;
    }
    final DownloadSettings downloadSettings = downloads.settings;
    List<Work> works = const <Work>[];
    DownloadSource kind = DownloadSource.autoNew;
    if (downloadSettings.autoDownloadNew) {
      works = await downloads.worksWithoutFiles(limit: 20);
    } else if (downloadSettings.autoDownloadUpdated) {
      kind = DownloadSource.autoUpdated;
      works = await downloads.worksWithOldFiles(limit: 10);
    }
    if (works.isEmpty) {
      return;
    }
    final int jobId = await downloadQueue.createJob(
      works: works,
      formats: downloadSettings.formats,
      kind: kind,
    );
    unawaited(downloadQueue.start(jobId));
  };

  try {
    await syncService.loadSettings();
  } on Object {
    // The saved sync settings could not be read. Defaults are safe, and the
    // settings screen can save them again.
  }
  syncScheduler = SyncScheduler(syncService)..start();

  // Updates are checked on GitHub. The first check waits 20 seconds, so the
  // library is on screen before the app asks GitHub anything.
  final UpdateController updates = UpdateController(
    service: UpdateService(currentVersion: kAppVersion),
    settings: settings,
    folder: Directory(p.join(root, 'updates')),
  );
  await updates.load();
  if (Platform.isAndroid) {
    // Opening the installer is Android code. It lives here so the update
    // engine itself can be tested without a phone.
    UpdateService.installOpener = (String path) async {
      final OpenResult result = await OpenFilex.open(
        path,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type == ResultType.done) {
        return null;
      }
      return 'The phone did not open the installer: ${result.message}.';
    };
  }
  updates.start();

  runApp(FicTrackerApp(
    database: database,
    workDao: workDao,
    settingsDao: settings,
    backupService: backups,
    themes: themes,
    rootFolder: root,
    appVersion: kAppVersion,
    libraryRevision: ValueNotifier<int>(0),
    startupNotice: startupNotice,
    syncService: syncService,
    ao3SessionStore: sessionStore,
    updates: updates,
    downloads: downloads,
    downloadQueue: downloadQueue,
    downloadStore: downloadStore,
    readerStore: readerStore,
  ));
}

class _StartupProblem extends StatelessWidget {
  const _StartupProblem({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 12),
                  const Text(
                    'Fic Tracker could not start',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  const Text(
                    'Your library file was not changed.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
