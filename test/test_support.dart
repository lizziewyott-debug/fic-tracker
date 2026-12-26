/// Helpers for the stage 1 tests. Real SQLite files in a temp folder.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/downloads/download_queue.dart';
import 'package:fic_tracker/core/downloads/download_service.dart';
import 'package:fic_tracker/core/downloads/download_store.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/db/schema.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/core/updates/update_controller.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    DatabaseFactory? factory,
  }) async {
    sqfliteFfiInit();
    final Directory directory =
        await Directory.systemTemp.createTemp('fic_tracker_test_');
    final AppDatabase database = AppDatabase(
      filePath: p.join(directory.path, 'library.sqlite'),
      factory: factory ?? databaseFactoryFfi,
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

/// Lets database work started by a widget finish before the test ends.
///
/// A widget test turns fake time. Real file work, such as a SQLite query
/// started from a notifier, finishes only while [WidgetTester.runAsync] runs,
/// and its continuation needs a frame after that. So each round is one real
/// pause and one frame. A query that is still open at the end of a test fails
/// it with "Pending timers", because sqflite keeps a 10 second timer for the
/// transaction. That is why a screen test can pass alone and fail in a full
/// run, where the machine is busy.
Future<void> settleAsync(WidgetTester tester, {int rounds = 60}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    // A little fake time as well: some awaits in the app fire a timer, and a
    // frame with no time never fires one. 10 ms is far below the app's own
    // waits, such as the 300 ms search debounce or the 5 second AO3 gap.
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// The app shape a screen test needs: one [AppScope] over a [MaterialApp].
///
/// Each screen test used to wire the same six services by hand. They live here
/// now, so a test passes the home widget and only the values it cares about.
Widget testApp({
  required AppDatabase database,
  required WorkDao workDao,
  required SettingsDao settings,
  required ThemeController themes,
  required ValueNotifier<int> libraryRevision,
  required String rootFolder,
  required Widget home,
  String appVersion = '1.1.0-test',
  BackupService? backupService,
  SyncService? syncService,
  UpdateController? updates,
  bool demoMode = false,
  bool portable = false,
  Future<void> Function()? onEnterDemo,
  Future<void> Function()? onLeaveDemo,
  ThemeData? theme,
  ThemeData? darkTheme,
  double textScale = 1.0,
}) {
  final TestDownloads parts = TestDownloads.forAppDatabase(
    database: database,
    workDao: workDao,
    settings: settings,
    rootFolder: rootFolder,
  );
  return AppScope(
    database: database,
    workDao: workDao,
    settingsDao: settings,
    backupService: backupService ??
        BackupService(
          database: database,
          settings: settings,
          defaultFolder: Directory(p.join(rootFolder, 'backups')),
        ),
    themes: themes,
    rootFolder: rootFolder,
    appVersion: appVersion,
    libraryRevision: libraryRevision,
    demoMode: demoMode,
    portable: portable,
    syncService: syncService,
    updates: updates,
    onEnterDemo: onEnterDemo,
    onLeaveDemo: onLeaveDemo,
    downloads: parts.downloads,
    downloadQueue: parts.downloadQueue,
    downloadStore: parts.downloadStore,
    readerStore: parts.readerStore,
    child: MaterialApp(
      theme: theme ?? buildAppTheme(themes.lightPalette),
      darkTheme: darkTheme,
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: home,
    ),
  );
}
