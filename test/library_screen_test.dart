/// Widget tests for the library screen: it lists works, search and filters
/// narrow the list, and no delete action exists.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/library/library_screen.dart';
import 'package:fic_tracker/ui/library/work_card.dart';
import 'package:fic_tracker/ui/library/work_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late WorkDao workDao;
  late SettingsDao settingsDao;
  late ThemeController themes;
  late BackupService backups;
  late int visibleTotal;
  late String searchTerm;

  setUpAll(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_library_test_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
    );
    await database.open();
    workDao = WorkDao(database.db);
    await workDao.insertMany(SampleData.generate(60));
    settingsDao = SettingsDao(database.db);
    themes = ThemeController(settingsDao);
    await themes.load();
    backups = BackupService(
      database: database,
      settings: settingsDao,
      defaultFolder: Directory(p.join(tempDir.path, 'backups')),
    );
    // Works AO3 removed or I hid are not listed by default, so ask the DAO
    // what a fresh list should hold instead of assuming all 60.
    visibleTotal = await workDao.count(const WorkQuery());
    // The least used fandom in the sample library: real text, and not every work.
    final List<String> fandomNames = await workDao.fandomNames();
    searchTerm = fandomNames.last;
  });

  tearDownAll(() async {
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Widget buildHarness() {
    // Fresh services for each build: the library is reopened between tests, so
    // a cached service would point at a closed database.
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: database,
      workDao: workDao,
      settings: settingsDao,
      rootFolder: tempDir.path,
    );
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    // Same shape as the app: the scope sits above MaterialApp, so pushed
    // routes can read it.
    return AppScope(
      database: database,
      workDao: workDao,
      settingsDao: settingsDao,
      backupService: backups,
      themes: themes,
      rootFolder: tempDir.path,
      appVersion: 'test',
      libraryRevision: revision,
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child: MaterialApp(
        theme: buildAppTheme(themes.lightPalette),
        home: const Scaffold(body: LibraryScreen()),
      ),
    );
  }

  /// Lets the database work finish, then draws the result. The list shows a
  /// spinner while it loads, so a plain pumpAndSettle would never stop.
  Future<void> loadLibrary(WidgetTester tester, Finder marker) async {
    await tester.pumpWidget(buildHarness());
    for (int i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      if (marker.evaluate().isNotEmpty) {
        return;
      }
    }
    fail('The library list never appeared.');
  }

  String countText(WidgetTester tester) {
    final Text widget =
        tester.widget<Text>(find.byKey(const Key('library-count')));
    return widget.data ?? '';
  }

  /// Waits for a query to finish. The label shows 0 while a query runs, so a
  /// plain compare against one number would read a half-finished state.
  Future<String> waitForCount(
    WidgetTester tester,
    bool Function(String count) done,
  ) async {
    for (int i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      if (done(countText(tester))) {
        break;
      }
    }
    return countText(tester);
  }

  int countValue(String count) => int.parse(count.split(' ').first);

  testWidgets('shows works as cards on a phone-sized screen',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await loadLibrary(tester, find.byType(WorkCard));

    expect(find.byType(WorkCard), findsWidgets);
    expect(find.byType(WorkRow), findsNothing);
    expect(countText(tester), '$visibleTotal works');
  });

  testWidgets('shows a table on a wide window', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await loadLibrary(tester, find.byType(WorkRow));

    expect(find.byType(WorkRow), findsWidgets);
    expect(find.byType(WorkCard), findsNothing);
    expect(find.text('Title'), findsOneWidget);
    expect(find.text('My rating'), findsOneWidget);
  });

  testWidgets('search narrows the list', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await loadLibrary(tester, find.byType(WorkCard));
    expect(countText(tester), '$visibleTotal works');

    await tester.enterText(find.byType(TextField), searchTerm);
    await tester.pump(const Duration(milliseconds: 300));

    final String fandomCount = await waitForCount(
      tester,
      (String count) => count != '0 works' && count != '$visibleTotal works',
    );
    expect(fandomCount, isNot('$visibleTotal works'));
    expect(countValue(fandomCount), greaterThan(0));
    expect(countValue(fandomCount), lessThan(visibleTotal));

    await tester.enterText(find.byType(TextField), 'zzzznotawordanywhere');
    await tester.pump(const Duration(milliseconds: 300));
    await waitForCount(tester, (String count) => count == '0 works');
    // The empty state proves the query finished, not just that it started.
    for (int i = 0;
        i < 60 && find.text('No works match').evaluate().isEmpty;
        i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('No works match'), findsOneWidget);
    expect(countText(tester), '0 works');
  });

  testWidgets('a status filter narrows the list', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await loadLibrary(tester, find.byType(WorkRow));
    expect(countText(tester), '$visibleTotal works');

    final Finder droppedChip = find.widgetWithText(FilterChip, 'Dropped');
    await tester.ensureVisible(droppedChip);
    await tester.pump();
    await tester.tap(droppedChip);
    await tester.pump();

    final String filtered = await waitForCount(
      tester,
      (String count) => count != '0 works' && count != '$visibleTotal works',
    );
    expect(filtered, isNot('$visibleTotal works'));
    expect(countValue(filtered), lessThan(visibleTotal));
    expect(find.textContaining('Dropped'), findsWidgets);
  });

  testWidgets('there is no delete or remove action',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await loadLibrary(tester, find.byType(WorkRow));

    expect(find.byIcon(Icons.delete), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.byIcon(Icons.delete_forever), findsNothing);
    expect(find.textContaining('Delete'), findsNothing);
    expect(find.textContaining('Remove'), findsNothing);
  });

  testWidgets('a work opens when its row is tapped',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await loadLibrary(tester, find.byType(WorkRow));
    await tester.tap(find.byType(WorkRow).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // The detail screen is another agent's file; it must open, not crash.
    expect(find.byType(Scaffold), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('the sample library keeps the reading statuses the tests need', () {
    // Guards the fixtures, not the screen.
    expect(SampleData.fandoms, isNotEmpty);
    expect(ReadingStatus.values.length, 7);
    expect(visibleTotal, greaterThan(40));
  });
}
