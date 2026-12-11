/// Helpers for the stage 1 tests. Real SQLite files in a temp folder.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/downloads/download_queue.dart';
import 'package:fic_tracker/core/downloads/download_service.dart';
import 'package:fic_tracker/core/downloads/download_store.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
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

/// The download and reader parts a screen test needs.
///
/// The fake AO3 reader here answers every request with "no connection", so a
/// test never reaches the network. A test that wants a download passes its own
/// fake source to [DownloadService] instead.
class TestDownloads {
  TestDownloads({
    required this.downloadStore,
    required this.downloads,
    required this.downloadQueue,
    required this.readerStore,
  });

  final DownloadStore downloadStore;
  final DownloadService downloads;
  final DownloadQueue downloadQueue;
  final ReaderStore readerStore;

  static TestDownloads forAppDatabase({
    required AppDatabase database,
    required WorkDao workDao,
    required SettingsDao settings,
    required String rootFolder,
  }) {
    final DownloadStore store = DownloadStore.fromAppDatabase(database);
    final ReaderStore readerStore = ReaderStore.fromAppDatabase(database);
    final DownloadService downloads = DownloadService(
      source: _QuietSource(),
      workDao: workDao,
      store: store,
      settings: settings,
      syncDao: SyncDao(database),
      rootFolder: rootFolder,
    );
    return TestDownloads(
      downloadStore: store,
      downloads: downloads,
      downloadQueue: DownloadQueue(
        service: downloads,
        store: store,
        workDao: workDao,
      ),
      readerStore: readerStore,
    );
  }
}

/// An AO3 reader that never answers, so a test cannot touch the network.
class _QuietSource implements Ao3PageSource {
  @override
  Future<String> page(Uri uri) async =>
      throw const Ao3NetworkError('A test does not read AO3.');

  @override
  Future<String> pageOfPath(String path) => page(Uri.parse(path));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => null;

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('A test does not read AO3.');
}
