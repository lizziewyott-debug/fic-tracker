/// The Stage 4 screens: the Newly deleted card, On this day, Reading now, and
/// the list of fics AO3 removed.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/dashboard/dashboard_screen.dart';
import 'package:fic_tracker/ui/dashboard/removed_fics_screen.dart';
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
  late ValueNotifier<int> revision;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fic_stage4_test_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    await database.open();
    workDao = WorkDao(database.db);
    settingsDao = SettingsDao(database.db);
    themes = ThemeController(settingsDao);
    revision = ValueNotifier<int>(0);
  });

  tearDown(() async {
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Widget harness(Widget home) => testApp(
        database: database,
        workDao: workDao,
        settings: settingsDao,
        themes: themes,
        libraryRevision: revision,
        rootFolder: tempDir.path,
        appVersion: '1.2.0-test',
        theme: buildAppTheme(AppPalette.blush),
        home: home,
      );

  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1100, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (int attempt = 0; attempt < 100; attempt++) {
      if (finder.evaluate().isNotEmpty) {
        return;
      }
      await settleAsync(tester, rounds: 4);
    }
  }

  Work goneFic() => Work(
        ao3Id: 'gone-1',
        title: 'The Gone Lantern',
        wordCount: 1200,
        readingStatus: ReadingStatus.reading,
        currentChapter: 3,
        chaptersTotal: 12,
        notes: 'My private thought.',
        isDownloaded: true,
        isDeletedOnAo3: true,
        hiddenAt: DateTime(2026, 4, 1),
        authors: const <Author>[Author(name: 'penny_dreadful')],
      );

  Work finishedLastYear() {
    final DateTime now = DateTime.now();
    return Work(
      ao3Id: 'memory-1',
      title: 'A Year Ago Story',
      wordCount: 3000,
      readingStatus: ReadingStatus.read,
      dateFinished: DateTime(now.year - 1, now.month, now.day),
      authors: const <Author>[Author(name: 'someone_else')],
    );
  }

  Work readingNowFic() => const Work(
        ao3Id: 'reading-1',
        title: 'Reading At The Moment',
        wordCount: 5000,
        readingStatus: ReadingStatus.reading,
        currentChapter: 4,
        chaptersTotal: 10,
      );

  testWidgets('the Dashboard shows the deleted fic, the memory and my reading',
      (WidgetTester tester) async {
    useTallSurface(tester);
    await workDao.insertMany(<Work>[
      goneFic(),
      finishedLastYear(),
      readingNowFic(),
    ]);
    await tester.pumpWidget(harness(const DashboardScreen()));
    await pumpUntil(tester, find.text('Newly deleted'));

    expect(find.textContaining('1 fics AO3 no longer shows'), findsOneWidget);
    expect(find.text('The Gone Lantern'), findsWidgets);
    expect(find.text('A Year Ago Story'), findsOneWidget);
    expect(find.textContaining('Last year'), findsOneWidget);
    expect(find.text('Reading At The Moment'), findsOneWidget);
    expect(find.textContaining('chapter 4 of 10'), findsOneWidget);
  });

  testWidgets('the list opens and offers the notes export',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(goneFic());
    await tester.pumpWidget(harness(const DashboardScreen()));
    await pumpUntil(
        tester, find.byKey(const ValueKey<String>('dashboard-open-removed')));

    await tester
        .tap(find.byKey(const ValueKey<String>('dashboard-open-removed')));
    await settleAsync(tester);
    expect(find.text('Fics AO3 removed'), findsOneWidget);
    expect(find.text('The Gone Lantern'), findsOneWidget);
    expect(find.text('My note'), findsOneWidget);
    expect(find.text('File saved'), findsOneWidget);
    expect(find.textContaining('chapter 3 of 12'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey<String>('removed-export-$id')));
    await settleAsync(tester);
    expect(find.text('Export notes and highlights'), findsOneWidget);
  });

  testWidgets('the empty words are honest when nothing is gone',
      (WidgetTester tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(harness(const RemovedFicsScreen()));
    await pumpUntil(
        tester, find.byKey(const ValueKey<String>('removed-empty')));
    expect(find.text('No fic you saved is gone from AO3.'), findsOneWidget);
  });

  testWidgets('a gone fic still opens its own page',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(goneFic());
    await tester.pumpWidget(harness(const RemovedFicsScreen()));
    await pumpUntil(tester, find.byKey(ValueKey<String>('removed-open-$id')));

    await tester.tap(find.byKey(ValueKey<String>('removed-open-$id')));
    await settleAsync(tester);
    expect(find.text('The Gone Lantern'), findsWidgets);
    expect(find.text('My private thought.'), findsOneWidget);
  });
}
