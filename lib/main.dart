/// Fic Tracker: start-up.
///
/// Opens the library, loads the theme, makes the scheduled backup if one is due,
/// then shows the app. Nothing is sent anywhere.
library;

import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/ao3/fetch/ao3_client.dart';
import 'core/ao3/fetch/page_source.dart';
import 'core/ao3/fetch/webview_page_source.dart';
import 'core/auth/secure_session_store.dart';
import 'core/auth/session.dart';
import 'core/backup/backup_service.dart';
import 'core/db/app_database.dart';
import 'core/db/dao/settings_dao.dart';
import 'core/db/dao/sync_dao.dart';
import 'core/db/dao/work_dao.dart';
import 'core/sync/sync_scheduler.dart';
import 'core/sync/sync_service.dart';
import 'theme/theme_controller.dart';
import 'ui/common/ao3_browser.dart';

const String kAppVersion = '0.2.0';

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
  syncService.isOnWifi = () async {
    final List<ConnectivityResult> results =
        await connectivity.checkConnectivity();
    return results.contains(ConnectivityResult.wifi);
  };

  try {
    await syncService.loadSettings();
  } on Object {
    // The saved sync settings could not be read. Defaults are safe, and the
    // settings screen can save them again.
  }
  syncScheduler = SyncScheduler(syncService)..start();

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
