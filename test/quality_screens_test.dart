/// Stage 5 quality tests: the screens that had no test of their own.
///
/// The column chooser, Currently Reading, and the tag actions.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/library/column_chooser_dialog.dart';
import 'package:fic_tracker/ui/reading/currently_reading_screen.dart';
import 'package:fic_tracker/ui/tags/tag_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    tempDir = await Directory.systemTemp.createTemp('fic_quality_test_');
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

  Widget app(Widget home) {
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
      appVersion: '1.1.0-test',
      libraryRevision: revision,
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child: MaterialApp(
        theme: buildAppTheme(themes.lightPalette),
        home: home,
      ),
    );
  }

  /// Lets real database work finish under the test clock.
  Future<void> pumpWork(WidgetTester tester, {int rounds = 40}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
  }

  group('the column chooser', () {
    late LibraryColumnStore store;
    ColumnConfig? result;
    bool opened = false;

    Widget host() {
      return app(
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await showColumnChooser(context, store: store);
                  opened = true;
                },
                child: const Text('Choose'),
              ),
            ),
          ),
        ),
      );
    }

    setUp(() {
      store = LibraryColumnStore(settings);
      result = null;
      opened = false;
    });

    /// Waits until the chooser has given its answer, instead of a fixed number
    /// of pumps: saving writes to the database, and a busy machine answers
    /// late.
    Future<void> waitForClose(WidgetTester tester) async {
      for (int i = 0; i < 120 && !opened; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    /// Finds the tick box of one column by its label.
    Checkbox tickFor(WidgetTester tester, String label) {
      final Finder tile = find.ancestor(
        of: find.text(label),
        matching: find.byType(ListTile),
      );
      return tester.widget<Checkbox>(
        find.descendant(of: tile, matching: find.byType(Checkbox)),
      );
    }

    testWidgets('hiding a column and saving keeps the choice', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host());
      await pumpWork(tester);
      await tester.tap(find.text('Choose'));
      await pumpWork(tester, rounds: 6);
      expect(find.text('Library columns'), findsOneWidget);

      tickFor(tester, 'Words').onChanged!(false);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('save-columns')));
      await waitForClose(tester);

      expect(opened, isTrue);
      expect(result, isNotNull);
      expect(result!.visible, isNot(contains('words')));
      final ColumnConfig saved = (await tester.runAsync(store.load))!;
      expect(saved.visible, isNot(contains('words')));
    });

    testWidgets('reset to default brings every default column back', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(
        () => store.save(const ColumnConfig(
          order: <String>['title', 'author'],
          visible: <String>{'title'},
          custom: <String>[],
        )),
      );

      await tester.pumpWidget(host());
      await pumpWork(tester);
      await tester.tap(find.text('Choose'));
      await pumpWork(tester, rounds: 6);

      await tester.tap(find.byKey(const ValueKey<String>('reset-columns')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('save-columns')));
      // Saving writes to the database, so wait for the answer instead of a
      // fixed number of pumps: a busy machine only makes it later.
      for (int i = 0; i < 120 && result == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(result, isNotNull, reason: 'the chooser did not save an answer');
      expect(result!.order, ColumnConfig.defaults().order);
      expect(result!.visible, ColumnConfig.defaults().visible);
    });

    testWidgets('Escape closes it and saves nothing', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host());
      await pumpWork(tester);
      await tester.tap(find.text('Choose'));
      await pumpWork(tester, rounds: 6);

      tickFor(tester, 'Words').onChanged!(false);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await waitForClose(tester);

      expect(opened, isTrue);
      expect(result, isNull);
      final ColumnConfig saved = (await tester.runAsync(store.load))!;
      expect(saved.visible, contains('words'));
    });
  });

  group('Currently Reading', () {
    testWidgets('shows what I am reading, and the next chapter moves on', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() async {
        await workDao.insert(const Work(
          title: 'In the middle',
          readingStatus: ReadingStatus.reading,
          currentChapter: 3,
          chaptersPosted: 10,
        ));
        await workDao.insert(const Work(
          title: 'Finished long ago',
          readingStatus: ReadingStatus.read,
          currentChapter: 5,
          chaptersPosted: 5,
        ));
      });

      await tester.pumpWidget(app(const CurrentlyReadingScreen()));
      await pumpWork(tester);

      expect(find.text('In the middle'), findsOneWidget);
      expect(find.text('Finished long ago'), findsNothing);
      expect(find.text('3 of 10'), findsOneWidget);

      await tester.tap(find.text('Next chapter'));
      await pumpWork(tester);

      expect(find.text('4 of 10'), findsOneWidget);
    });

    testWidgets('the last chapter is not passed', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => workDao.insert(const Work(
            title: 'One to go',
            readingStatus: ReadingStatus.reading,
            currentChapter: 9,
            chaptersPosted: 10,
          )));

      await tester.pumpWidget(app(const CurrentlyReadingScreen()));
      await pumpWork(tester);

      await tester.tap(find.text('Next chapter'));
      await pumpWork(tester);
      expect(find.text('10 of 10'), findsOneWidget);

      await tester.tap(find.text('Next chapter'));
      await pumpWork(tester);
      expect(find.text('10 of 10'), findsOneWidget);
    });
  });

  group('tag actions', () {
    testWidgets('a tag opens the library filtered to it', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() async {
        await workDao.insert(const Work(
          title: 'Warm story',
          tags: <Tag>[Tag(name: 'Fluff', kind: TagKind.freeform)],
        ));
        await workDao.insert(const Work(
          title: 'Cold story',
          tags: <Tag>[Tag(name: 'Angst', kind: TagKind.freeform)],
        ));
      });

      await tester.pumpWidget(app(
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => openLibraryForTag(context, 'Fluff'),
                child: const Text('Open tag'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open tag'));
      await pumpWork(tester);

      expect(find.text('Warm story'), findsOneWidget);
      expect(find.text('Cold story'), findsNothing);
    });

    test('the suggestions count each tag', () async {
      await workDao.insert(const Work(
        title: 'One',
        tags: <Tag>[
          Tag(name: 'Fluff', kind: TagKind.freeform),
          Tag(name: 'Angst', kind: TagKind.freeform),
        ],
      ));
      await workDao.insert(const Work(
        title: 'Two',
        tags: <Tag>[Tag(name: 'Fluff', kind: TagKind.freeform)],
      ));

      final List<TagSuggestion> found = await tagSuggestions(database);

      // The count is the number of works with the tag, not the number of
      // times the name is stored.
      expect(found.first.name, 'Fluff');
      expect(found.first.count, 2);
      final TagSuggestion angst =
          found.firstWhere((TagSuggestion s) => s.name == 'Angst');
      expect(angst.count, 1);
      expect(found.length, 2);
    });

    testWidgets('hiding a tag only blocks it', (WidgetTester tester) async {
      await tester.runAsync(() => workDao.insert(const Work(
            title: 'Tagged',
            tags: <Tag>[Tag(name: 'Fluff', kind: TagKind.freeform)],
          )));

      await tester.pumpWidget(app(
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => hideTag(context, 'Fluff'),
                child: const Text('Hide the tag'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Hide the tag'));
      await pumpWork(tester, rounds: 10);

      final OrgStore org = OrgStore(database, workDao);
      final List<String> blocked =
          (await tester.runAsync(() => org.blocked('tag')))!;
      expect(blocked, contains('Fluff'));
      final int left = (await tester.runAsync(workDao.all))!.length;
      expect(left, 1);
    });
  });
}
