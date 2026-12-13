/// One open library, with everything that belongs to one profile.
///
/// The app builds one runtime for the profile it opens. Switching a profile
/// closes this one and builds the next, so two libraries are never open at
/// the same time and nothing of one profile leaks into another.
library;

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

import 'core/ao3/fetch/ao3_client.dart';
import 'core/ao3/fetch/page_source.dart';
import 'core/ao3/fetch/webview_page_source.dart';
import 'core/ao3/write/bookmark_tag_writer.dart';
import 'core/auth/secure_session_store.dart';
import 'core/auth/session.dart';
import 'core/backup/backup_locations.dart';
import 'core/backup/backup_service.dart';
import 'core/db/app_database.dart';
import 'core/db/dao/settings_dao.dart';
import 'core/db/dao/sync_dao.dart';
import 'core/db/dao/work_dao.dart';
import 'core/downloads/download_models.dart';
import 'core/downloads/download_queue.dart';
import 'core/downloads/download_service.dart';
import 'core/downloads/download_store.dart';
import 'core/i18n/strings.dart';
import 'core/models/work.dart';
import 'core/profiles/profile_store.dart';
import 'core/reader/book_opener.dart';
import 'core/reader/reader_store.dart';
import 'core/sync/sync_models.dart';
import 'core/sync/sync_scheduler.dart';
import 'core/sync/sync_service.dart';
import 'core/updates/update_controller.dart';
import 'core/updates/update_service.dart';
import 'core/windows/windows_extras.dart';
import 'theme/theme_controller.dart';
import 'ui/common/ao3_browser.dart';

/// The in-app sync timer, kept here so it lives as long as the runtime.
SyncScheduler? syncScheduler;

/// Everything one profile needs, opened and ready.
class AppRuntime {
  AppRuntime({
    required this.profile,
    required this.rootFolder,
    required this.database,
    required this.settings,
    required this.workDao,
    required this.backups,
    required this.themes,
    required this.language,
    required this.windowsExtras,
    required this.syncService,
    required this.sessionStore,
    required this.downloads,
    required this.downloadQueue,
    required this.downloadStore,
    required this.readerStore,
    required this.updates,
    required this.libraryRevision,
    this.startupNotice,
  });

  final Profile profile;

  /// The folder of this profile: its library, backups and downloads.
  final String rootFolder;

  final AppDatabase database;
  final SettingsDao settings;
  final WorkDao workDao;
  final BackupService backups;
  final ThemeController themes;
  final LanguageController language;
  final WindowsExtras windowsExtras;
  final SyncService syncService;
  final SessionStore sessionStore;
  final DownloadService downloads;
  final DownloadQueue downloadQueue;
  final DownloadStore downloadStore;
  final ReaderStore readerStore;
  final UpdateController updates;
  final ValueNotifier<int> libraryRevision;
  final String? startupNotice;

  bool _closed = false;

  /// Closes the library and stops the timers, so the next profile can open.
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    syncScheduler?.stop();
    syncScheduler = null;
    updates.stop();
    libraryRevision.dispose();
    try {
      await database.close();
    } on Object {
      // A library that will not close is left to the operating system.
    }
  }
}

/// The AO3 session store for one profile.
///
/// The first profile keeps the key 1.0.0 wrote, so an update does not ask for
/// the AO3 sign-in again. Every other profile gets its own prefix.
SecureSessionStore secureSessionStoreFor(
  Profile profile, {
  SecureKeyValueStore? storage,
}) =>
    SecureSessionStore(
      storage: storage,
      namespace: sessionNamespaceFor(profile.id),
    );

/// Opens one profile. A problem throws, and the caller shows a plain message.
Future<AppRuntime> openAppRuntime({
  required Profile profile,
  required ProfileStore profiles,
  required String appVersion,
  WindowsHost? windowsHost,
  bool enableSync = true,
  bool safeMode = false,
}) async {
  final String root = profiles.folderFor(profile.id);
  await Directory(root).create(recursive: true);
  final AppDatabase database =
      AppDatabase(filePath: profiles.libraryPath(profile.id));
  String? startupNotice;
  await database.open();

  final SettingsDao settings = SettingsDao.fromAppDatabase(database);
  final WorkDao workDao = WorkDao.fromAppDatabase(database);
  final ThemeController themes = ThemeController(settings);
  await themes.load();

  final LanguageController language = LanguageController(settings: settings);
  await language.load();
  L10n.controller = language;

  final WindowsExtras windowsExtras =
      WindowsExtras(settings: settings, host: windowsHost);
  await windowsExtras.load();
  WindowsExtras.shared = windowsExtras;

  final BackupService backups = BackupService(
    database: database,
    settings: settings,
    defaultFolder: Directory(profiles.backupsFolder(profile.id)),
    locations: BackupLocationStore(rootFolder: root),
    appVersion: appVersion,
  );

  // Safe mode and demo mode start no background work. A backup made on a
  // schedule is background work, so it waits until the app is opened normally.
  if (enableSync && !safeMode) {
    try {
      final BackupRun? run = await backups.runScheduledIfDue();
      if (run != null && !run.device.isVerified) {
        startupNotice = 'The scheduled backup did not pass its check: '
            '${run.device.note ?? 'unknown problem'}. Make a new backup from '
            'Settings.';
      } else if (run != null && run.failed.isNotEmpty) {
        startupNotice = 'The scheduled backup was saved on this device, but '
            'not to ${run.failed.map((BackupSavedTo p) => p.locationName).join(', ')}. '
            'The app will try again.';
      }
    } on Object catch (error) {
      startupNotice = 'The scheduled backup did not finish: $error';
    }
  } else if (safeMode) {
    startupNotice = 'Safe mode is on. Syncing, automatic downloads and '
        'add-ons are off. You can restore a backup from Settings.';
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
    // Each profile keeps its own session, so two AO3 accounts can be signed in
    // on one phone without sharing a cookie. The first profile keeps the key
    // that 1.0.0 wrote, so an update does not ask for the AO3 sign-in again.
    final SecureSessionStore secure = secureSessionStoreFor(profile);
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
  final Connectivity connectivity = Connectivity();
  Future<bool> onWifi() async {
    final List<ConnectivityResult> results =
        await connectivity.checkConnectivity();
    return results.contains(ConnectivityResult.wifi);
  }

  syncService.isOnWifi = onWifi;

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
  try {
    final DownloadJob? openJob = await downloadQueue.openJob();
    if (openJob != null && openJob.state == DownloadJobState.running) {
      await downloadStore.setJobState(openJob.id!, DownloadJobState.paused);
    }
  } on Object {
    // A queue that cannot be read is left alone; nothing is lost.
  }

  // "Keep my next To Be Read stories offline" fills the list when the app opens.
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

  // Automatic downloads are off until I turn them on, and stay off in safe
  // mode.
  syncService.onFinished = (SyncOutcome outcome) async {
    if (safeMode) {
      return;
    }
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
    // The saved sync settings could not be read. Defaults are safe.
  }
  // Demo mode starts no timer, so a made-up library never asks AO3 anything.
  // Safe mode starts no timer either.
  if (enableSync && !safeMode) {
    syncScheduler = SyncScheduler(syncService)..start();
  }

  final UpdateController updates = UpdateController(
    service: UpdateService(currentVersion: appVersion),
    settings: settings,
    folder: Directory(p.join(root, 'updates')),
  );
  await updates.load();
  if (Platform.isAndroid) {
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
  if (!safeMode) {
    updates.start();
  }

  final AppRuntime runtime = AppRuntime(
    profile: profile,
    rootFolder: root,
    database: database,
    settings: settings,
    workDao: workDao,
    backups: backups,
    themes: themes,
    language: language,
    windowsExtras: windowsExtras,
    syncService: syncService,
    sessionStore: sessionStore,
    downloads: downloads,
    downloadQueue: downloadQueue,
    downloadStore: downloadStore,
    readerStore: readerStore,
    updates: updates,
    libraryRevision: ValueNotifier<int>(0),
    startupNotice: startupNotice,
  );
  return runtime;
}
