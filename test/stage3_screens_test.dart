/// Smoke tests for the stage 3 screens: the downloads page, the reader and the
/// quote list. They build the real screens against a temporary SQLite library,
/// so a layout or wiring mistake shows up here rather than in the app.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/downloads/download_models.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/downloads/downloads_screen.dart';
import 'package:fic_tracker/ui/downloads/mass_download_screen.dart';
import 'package:fic_tracker/ui/reader/quotes_screen.dart';
import 'package:fic_tracker/ui/reader/reader_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'reader_fixtures.dart';
import 'test_support.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late WorkDao workDao;
  late SettingsDao settingsDao;
  late ThemeController themes;
  late BackupService backups;
  late ValueNotifier<int> revision;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fic_stage3_test_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    await database.open();
    workDao = WorkDao(database.db);
    settingsDao = SettingsDao(database.db);
    themes = ThemeController(settingsDao);
    backups = BackupService(
      database: database,
      settings: settingsDao,
      defaultFolder: Directory(p.join(tempDir.path, 'backups')),
    );
    revision = ValueNotifier<int>(0);
  });

  tearDown(() async {
    revision.dispose();
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Work makeWork() {
    return const Work(
      ao3Id: '7654321',
      title: 'The Lantern Keeper',
      wordCount: 4200,
      chaptersPosted: 2,
      chaptersTotal: 2,
      workStatus: WorkStatus.finished,
      readingStatus: ReadingStatus.reading,
      currentChapter: 1,
    );
  }

  Widget harness(Widget home) {
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: database,
      workDao: workDao,
      settings: settingsDao,
      rootFolder: tempDir.path,
    );
    return AppScope(
      database: database,
      workDao: workDao,
      settingsDao: settingsDao,
      backupService: backups,
      themes: themes,
      rootFolder: tempDir.path,
      appVersion: '0.3.0-test',
      libraryRevision: revision,
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child: MaterialApp(
        theme: buildAppTheme(AppPalette.blush),
        home: home,
      ),
    );
  }

  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> breathe(WidgetTester tester, {int rounds = 12}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 15));
    }
  }

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (int attempt = 0; attempt < 80; attempt++) {
      if (finder.evaluate().isNotEmpty) {
        return;
      }
      await breathe(tester, rounds: 1);
    }
    fail('Did not find $finder.');
  }

  testWidgets('the downloads page shows the settings and an empty notice list',
      (WidgetTester tester) async {
    useTallSurface(tester);

    await tester.pumpWidget(harness(const DownloadsScreen()));
    await pumpUntil(tester, find.text('What changed in your stories'));

    expect(find.text('Downloads and reading'), findsWidgets);
    expect(find.text('Nothing yet.'), findsOneWidget);
    expect(find.text('Skip files that are already up to date'), findsOneWidget);
    expect(find.text('Only download on Wi-Fi'), findsOneWidget);
  });

  testWidgets('the reader opens a saved story and shows its first chapter',
      (WidgetTester tester) async {
    useTallSurface(tester);
    // Saving a file and hashing it is real work, so it runs off the test clock.
    late int id;
    await tester.runAsync(() async {
      id = await workDao.insert(makeWork());
      final File file =
          File(p.join(tempDir.path, 'stories', 'The_Lantern_Keeper.epub'));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(buildEpub());
      final TestDownloads parts = TestDownloads.forAppDatabase(
        database: database,
        workDao: workDao,
        settings: settingsDao,
        rootFolder: tempDir.path,
      );
      final DownloadResult linked = await parts.downloads
          .linkFile((await workDao.findById(id))!, file.path);
      expect(linked.ok, isTrue, reason: linked.error);
    });

    await tester.pumpWidget(harness(ReaderScreen(workId: id)));
    await pumpUntil(
      tester,
      find.textContaining('lighthouse keeper', findRichText: true),
    );

    expect(
        find.textContaining('Chapter One', findRichText: true), findsWidgets);
    expect(find.text('The Lantern Keeper'), findsWidgets);
    final Work? after = await workDao.findById(id);
    expect(after!.readingStatus, ReadingStatus.reading);
  });

  testWidgets('the reader returns to the place inside a chapter',
      (WidgetTester tester) async {
    useTallSurface(tester);
    late int id;
    await tester.runAsync(() async {
      id = await workDao.insert(makeWork());
      final StringBuffer text =
          StringBuffer('A Made Up Story\n\nChapter 1\n\n');
      for (int i = 0; i < 300; i++) {
        text
          ..writeln('Paragraph $i of the invented story about a lighthouse.')
          ..writeln();
      }
      final File file = File(p.join(tempDir.path, 'stories', 'Long_Story.txt'));
      await file.parent.create(recursive: true);
      await file.writeAsString(text.toString());
      final TestDownloads parts = TestDownloads.forAppDatabase(
        database: database,
        workDao: workDao,
        settings: settingsDao,
        rootFolder: tempDir.path,
      );
      final DownloadResult linked = await parts.downloads
          .linkFile((await workDao.findById(id))!, file.path);
      expect(linked.ok, isTrue, reason: linked.error);
      // The place I stopped at, saved the way the reader saves it.
      await ReaderStore(database.db)
          .savePosition(ReadingPosition(workId: id, scrollOffset: 600));
    });

    await tester.pumpWidget(harness(ReaderScreen(workId: id)));
    await pumpUntil(
      tester,
      find.textContaining('lighthouse', findRichText: true),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final Iterable<ScrollableState> scrollables =
        tester.stateList<ScrollableState>(find.byType(Scrollable));
    expect(
      scrollables.any((ScrollableState s) => s.position.pixels > 100),
      isTrue,
      reason: 'the reader should scroll back to the saved place',
    );
  });

  testWidgets('a work with no file says so instead of showing a blank page',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(makeWork());

    await tester.pumpWidget(harness(ReaderScreen(workId: id)));
    await pumpUntil(
      tester,
      find.textContaining('no saved file yet', findRichText: true),
    );
  });

  testWidgets('mass download offers a list of works to pick from',
      (WidgetTester tester) async {
    useTallSurface(tester);
    await workDao.insert(makeWork());

    await tester.pumpWidget(harness(const MassDownloadScreen()));
    await pumpUntil(tester, find.text('Pick works myself'));

    expect(find.text('Mass download'), findsWidgets);
    expect(find.text('Which works'), findsOneWidget);
  });

  testWidgets('the quote list starts with a plain empty message',
      (WidgetTester tester) async {
    useTallSurface(tester);

    await tester.pumpWidget(harness(const QuotesScreen()));
    await pumpUntil(tester, find.text('No quotes yet'));
  });
}
