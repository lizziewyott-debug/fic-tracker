import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reading/content_notes.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/work/content_notes_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase database;
  late SettingsDao settings;
  late WorkDao workDao;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  setUp(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_content_notes_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
    );
    await database.open();
    settings = SettingsDao(database.db);
    workDao = WorkDao(database.db);
    themes = ThemeController(settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
  });

  tearDown(() async {
    revision.dispose();
    await database.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildApp(int workId) {
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: database,
      workDao: workDao,
      settings: settings,
      rootFolder: tempDir.path,
    );
    return AppScope(
      database: database,
      workDao: workDao,
      settingsDao: settings,
      backupService: BackupService(
        database: database,
        settings: settings,
        defaultFolder: Directory(p.join(tempDir.path, 'backups')),
      ),
      themes: themes,
      rootFolder: tempDir.path,
      appVersion: '0.1.0-test',
      libraryRevision: revision,
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child: MaterialApp(
        theme: buildAppTheme(themes.lightPalette),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ContentNotesCard(
              work: Work(id: workId, title: 'A made-up fic'),
            ),
          ),
        ),
      ),
    );
  }

  test('a note is saved, read, listed and cleared', () async {
    final ContentNotes store = ContentNotes(settings);

    await store.save(7, <String>['Sad ending', ' Slow burn ', '']);

    expect(await store.forWork(7), <String>['Sad ending', 'Slow burn']);
    expect((await store.all())[7], <String>['Sad ending', 'Slow burn']);

    await store.clear(7);
    expect(await store.forWork(7), isEmpty);
    expect(await store.all(), isEmpty);
  });

  test('a repeated note is kept once, and the list is capped', () async {
    final ContentNotes store = ContentNotes(settings);

    await store.save(3, <String>['Fluff', 'fluff', 'Angst']);

    expect(await store.forWork(3), <String>['Fluff', 'Angst']);

    final List<String> many = <String>[
      for (int i = 0; i < ContentNotes.maxNotes + 5; i++) 'note $i',
    ];
    await store.save(4, many);
    expect((await store.forWork(4)).length, ContentNotes.maxNotes);
  });

  test('a long note is cut to the limit', () async {
    final ContentNotes store = ContentNotes(settings);
    await store.save(5, <String>['x' * 100]);

    final String saved = (await store.forWork(5)).single;
    expect(saved.length, ContentNotes.maxLength);
  });

  test('the switch is saved', () async {
    final ContentNotes store = ContentNotes(settings);
    expect(await store.showOnLists(), isFalse);

    await store.setShowOnLists(true);

    expect(await store.showOnLists(), isTrue);
  });

  test('the list line joins the notes and stays short', () async {
    expect(
      ContentNotes.line(<String>['Sad ending', 'Slow burn']),
      'Sad ending, Slow burn',
    );
    expect(ContentNotes.line(<String>[]), '');
    expect(
      ContentNotes.line(<String>[for (int i = 0; i < 30; i++) 'Long note'])
          .length,
      lessThanOrEqualTo(120),
    );
  });

  test('the presets are there', () {
    expect(ContentNotes.presets, contains('Sad ending'));
    expect(ContentNotes.presets, contains('Slow burn'));
    expect(ContentNotes.presets.length, greaterThan(10));
  });

  test('prune drops only the fics that are gone', () async {
    final ContentNotes store = ContentNotes(settings);
    await store.save(1, <String>['Sad ending']);
    await store.save(2, <String>['Fluff']);

    await store.prune(<int>{2});

    expect(await store.forWork(1), isEmpty);
    expect(await store.forWork(2), <String>['Fluff']);
  });

  testWidgets('the card shows the notes and the editor opens',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildApp(1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Content notes'), findsOneWidget);
    expect(find.textContaining('Private.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('content-notes-open')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Content notes'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('content-note-preset-0')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('content-note-custom-field')),
        findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey<String>('content-note-preset-0')));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('content-note-chosen-Sad ending')),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('content-notes-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}
