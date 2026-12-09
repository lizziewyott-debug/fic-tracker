/// Helpers for the stage 1 tests. Real SQLite files in a temp folder.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/db/schema.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class TestLibrary {
  TestLibrary._(this.directory, this.database, this.workDao, this.settings);

  final Directory directory;
  final AppDatabase database;
  final WorkDao workDao;
  final SettingsDao settings;

  static Future<TestLibrary> open({
    int schemaVersion = kSchemaVersion,
    List<MigrationStep> migrationSteps = kMigrationSteps,
  }) async {
    sqfliteFfiInit();
    final Directory directory =
        await Directory.systemTemp.createTemp('fic_tracker_test_');
    final AppDatabase database = AppDatabase(
      filePath: p.join(directory.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
      schemaVersion: schemaVersion,
      migrationSteps: migrationSteps,
    );
    await database.open();
    return TestLibrary._(
      directory,
      database,
      WorkDao.fromAppDatabase(database),
      SettingsDao.fromAppDatabase(database),
    );
  }

  Future<void> dispose() async {
    await database.close();
    if (directory.existsSync()) {
      await directory.delete(recursive: true);
    }
  }
}
