/// The Stage 2 screens against a real (temporary) SQLite library: the Up next
/// queue on the Dashboard and a fic, the notes export and what changed.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/downloads/chapter_change_store.dart';
import 'package:fic_tracker/core/downloads/chapter_diff.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
import 'package:fic_tracker/core/reading/up_next_store.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/dashboard/dashboard_screen.dart';
import 'package:fic_tracker/ui/export/notes_export_screen.dart';
import 'package:fic_tracker/ui/work/chapter_changes_screen.dart';
import 'package:fic_tracker/ui/work/work_detail_screen.dart';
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
    tempDir = await Directory.systemTemp.createTemp('fic_stage2_test_');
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

  Widget harness(Widget home) {
    return testApp(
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
  }

  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1100, 2600);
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

  testWidgets('a fic joins Up next and leaves it again',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id =
        await workDao.insert(SampleData.generate(1, randomSeed: 91).first);
    await tester.pumpWidget(harness(WorkDetailScreen(workId: id)));

    await pumpUntil(tester, find.byKey(const ValueKey<String>('work-up-next')));
    expect(find.text('Add to Up next'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('work-up-next')));
    await settleAsync(tester);
    expect(find.text('In Up next · remove'), findsOneWidget);
    expect(await UpNextStore.fromAppDatabase(database).count(), 1);

    await tester.tap(find.byKey(const ValueKey<String>('work-up-next')));
    await settleAsync(tester);
    expect(find.text('Add to Up next'), findsOneWidget);
    expect(await UpNextStore.fromAppDatabase(database).count(), 0);
  });

  testWidgets('the Dashboard shows the queue and drops a fic from it',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final List<Work> works = SampleData.generate(2, randomSeed: 92);
    await workDao.insertMany(works);
    final List<Work> saved = await workDao.all();
    await UpNextStore.fromAppDatabase(database).add(saved[0].id!);
    await UpNextStore.fromAppDatabase(database).add(saved[1].id!);

    await tester.pumpWidget(harness(const DashboardScreen()));
    await pumpUntil(tester, find.text('Continue reading'));

    expect(find.text(saved[0].title), findsOneWidget);
    expect(find.text(saved[1].title), findsOneWidget);
    expect(find.text('Drag a fic to change the order.'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove ${saved[0].title} from Up next'));
    await settleAsync(tester);
    expect(find.text(saved[0].title), findsNothing);
    expect(await UpNextStore.fromAppDatabase(database).count(), 1);
  });

  testWidgets('the preview holds a highlight and leaves a private note out',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id =
        await workDao.insert(SampleData.generate(1, randomSeed: 93).first);
    await ReaderStore.fromAppDatabase(database).addMark(ReaderMark(
      workId: id,
      kind: MarkKind.highlight,
      chapterIndex: 0,
      text: 'The lamp was still lit.',
      createdAt: DateTime(2026, 3, 1),
    ));
    await workDao.updateFields(id, <String, Object?>{
      'notes': 'A private thought.',
    });

    await tester.pumpWidget(harness(const NotesExportScreen()));
    await pumpUntil(
        tester, find.byKey(const ValueKey<String>('notes-preview')));

    await tester.tap(find.byKey(const ValueKey<String>('notes-preview')));
    await settleAsync(tester);
    expect(find.text('The file so far'), findsOneWidget);
    expect(find.textContaining('The lamp was still lit.'), findsOneWidget);
    expect(find.textContaining('A private thought.'), findsNothing);
    await tester.tap(find.text('Close'));
    await settleAsync(tester);

    await tester.tap(find.text('Include my notes'));
    await settleAsync(tester);
    await tester.tap(find.byKey(const ValueKey<String>('notes-preview')));
    await settleAsync(tester);
    expect(find.textContaining('A private thought.'), findsOneWidget);
  });

  testWidgets('what changed names the chapter and shows the words',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final Work work = SampleData.generate(1, randomSeed: 94).first;
    final int id = await workDao.insert(work);
    await ChapterChangeStore.fromAppDatabase(database)
        .replace(id, <ChapterChange>[
      const ChapterChange(
        index: 1,
        kind: ChapterChangeKind.changed,
        oldTitle: 'Two',
        newTitle: 'Two',
        oldText: 'The lamp was very bright.',
        newText: 'The lamp was dim.',
      ),
    ]);

    await tester.pumpWidget(harness(ChapterChangesScreen(
      workId: id,
      workTitle: work.title,
    )));
    await pumpUntil(tester, find.text('Chapter 2 · Changed'));
    expect(find.text('1 changed'), findsOneWidget);

    await tester.tap(find.text('Chapter 2 · Changed'));
    await settleAsync(tester);
    expect(
      find.textContaining('Words that left are struck through'),
      findsOneWidget,
    );
    expect(find.textContaining('very'), findsOneWidget);
    expect(find.textContaining('dim'), findsOneWidget);
  });
}
