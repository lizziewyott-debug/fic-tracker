/// Fic Tracker: start-up.
///
/// Opens the library, loads the theme, makes the scheduled backup if one is due,
/// then shows the app. Nothing is sent anywhere.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/backup/backup_service.dart';
import 'core/db/app_database.dart';
import 'core/db/dao/settings_dao.dart';
import 'core/db/dao/work_dao.dart';
import 'theme/theme_controller.dart';

const String kAppVersion = '0.1.0';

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
