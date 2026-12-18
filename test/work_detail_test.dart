/// Tests for the work detail and edit screens against a real (temporary) SQLite
/// library. The database runs in this isolate, so the tests also show that the
/// screens cope with slow reads.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/status_choice_store.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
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
    tempDir = await Directory.systemTemp.createTemp('fic_work_test_');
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

  Work makeWork() {
    return Work(
      ao3Id: '1234567',
      title: 'The Lantern Keeper',
      summary: 'A keeper of lanterns meets someone who never sleeps.',
      workUrl: 'https://archiveofourown.org/works/1234567',
      rating: 'Teen And Up Audiences',
      language: 'English',
      wordCount: 4200,
      chaptersPosted: 2,
      chaptersTotal: 5,
      workStatus: WorkStatus.wip,
      lastUpdated: DateTime(2026, 5, 1),
      readingStatus: ReadingStatus.reading,
      currentChapter: 2,
      notes: 'Read this on the train.',
      authors: const <Author>[
        Author(
            name: 'penny_dreadful', ao3Url: 'https://example.invalid/users/x'),
      ],
      tags: const <Tag>[
        Tag(name: 'Made Up Fandom', kind: TagKind.fandom, position: 0),
        Tag(name: 'Ari & Bo', kind: TagKind.relationship, position: 1),
        Tag(name: 'Ari', kind: TagKind.character, position: 2),
        Tag(name: 'Slow Burn', kind: TagKind.freeform, position: 3),
        Tag(
            name: 'no archive warnings apply',
            kind: TagKind.warning,
            position: 4),
        Tag(name: 'comfort read', kind: TagKind.bookmark, position: 5),
        Tag(name: 'train book', kind: TagKind.customLabel, position: 6),
      ],
    );
  }

  Widget harness(int workId) {
    // Fresh services for each build: the library is reopened between tests, so
    // a cached service would point at a closed database.
    // Same shape as the app: the scope sits above MaterialApp.
    return testApp(
      database: database,
      workDao: workDao,
      settings: settingsDao,
      themes: themes,
      libraryRevision: revision,
      rootFolder: tempDir.path,
      appVersion: '0.1.0-test',
      theme: buildAppTheme(AppPalette.blush),
      home: WorkDetailScreen(workId: workId),
    );
  }

  /// A tall, wide window so whole sections are built and hit-testable.
  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// Gives real time to the database, then lets the widgets settle.
  Future<void> breathe(WidgetTester tester, {int rounds = 12}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 15));
    }
  }

  /// Pumps until [finder] is on screen, so real database reads can finish.
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (int attempt = 0; attempt < 80; attempt++) {
      if (finder.evaluate().isNotEmpty) {
        return;
      }
      await breathe(tester, rounds: 1);
    }
    fail('Did not find $finder on the work detail screen.');
  }

  testWidgets('shows the title, notes and reading status',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(makeWork());

    await tester.pumpWidget(harness(id));
    await pumpUntil(tester, find.text('Read this on the train.'));

    expect(find.text('The Lantern Keeper'), findsWidgets);
    expect(find.text('Read this on the train.'), findsOneWidget);
    expect(find.text('Reading'), findsWidgets);
    expect(find.textContaining('A keeper of lanterns'), findsOneWidget);
    expect(find.text('penny_dreadful'), findsWidgets);
    expect(find.text('Chapter 2 of 2/5 posted'), findsOneWidget);
    expect(find.text('Slow Burn'), findsOneWidget);
    expect(find.text('comfort read'), findsOneWidget);
    expect(find.text('Ari & Bo (main pairing)'), findsOneWidget);
  });

  testWidgets('the favourite button changes the library',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(makeWork());

    await tester.pumpWidget(harness(id));
    await pumpUntil(tester, find.byTooltip('Add to favourites'));

    await tester.tap(find.byTooltip('Add to favourites'));
    await breathe(tester);

    final Work? afterAdd = await workDao.findById(id);
    expect(afterAdd?.isFavorite, isTrue);
    await pumpUntil(tester, find.byTooltip('Remove from favourites'));

    await tester.tap(find.byTooltip('Remove from favourites'));
    await breathe(tester);
    final Work? afterRemove = await workDao.findById(id);
    expect(afterRemove?.isFavorite, isFalse);
  });

  testWidgets('changing status to Read stores the status and a finish date',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(makeWork());

    await tester.pumpWidget(harness(id));
    await pumpUntil(tester, find.byTooltip('Change reading status'));

    await tester.tap(find.byTooltip('Change reading status'));
    await pumpUntil(tester, find.text('Read'));
    await tester.pumpAndSettle();

    // The menu is still animating, so its first paint is offset; the tap lands
    // on the menu item's ink area and the selection goes through.
    await tester.tap(
      find.descendant(
        of: find.byType(CheckedPopupMenuItem<ReadingStatus>),
        matching: find.text('Read'),
      ),
      warnIfMissed: false,
    );
    await breathe(tester, rounds: 30);
    await tester.pumpAndSettle();

    final Work? updated = await workDao.findById(id);
    expect(updated?.readingStatus, ReadingStatus.read);
    expect(updated?.dateFinished, isNotNull);
    expect(find.text('Read'), findsWidgets);
  });

  testWidgets('setting Pending by hand counts as a status choice',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(makeWork());

    await tester.pumpWidget(harness(id));
    await pumpUntil(tester, find.byTooltip('Change reading status'));

    await tester.tap(find.byTooltip('Change reading status'));
    await pumpUntil(tester, find.text('Pending'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(CheckedPopupMenuItem<ReadingStatus>),
        matching: find.text('Pending'),
      ),
      warnIfMissed: false,
    );
    await breathe(tester, rounds: 30);
    await tester.pumpAndSettle();

    final Work? updated = await workDao.findById(id);
    expect(updated?.readingStatus, ReadingStatus.pending);
    expect(await StatusChoiceStore(settingsDao).answered(), contains(id));
  });

  testWidgets('has no delete or remove-bookmark control',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(makeWork());

    await tester.pumpWidget(harness(id));
    await pumpUntil(tester, find.text('The Lantern Keeper'));

    expect(find.byIcon(Icons.delete), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.byIcon(Icons.delete_forever), findsNothing);
    expect(find.textContaining('Delete'), findsNothing);
    expect(find.textContaining('Remove bookmark'), findsNothing);
    expect(find.byTooltip('Delete'), findsNothing);
  });

  testWidgets(
      'the edit screen keeps AO3 tags in place and saves my bookmark tags',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(makeWork());
    final Work stored = (await workDao.findById(id))!;

    await tester.pumpWidget(harness(id));
    await pumpUntil(tester, find.byTooltip('Edit this fic'));
    await tester.tap(find.byTooltip('Edit this fic'));
    await pumpUntil(tester, find.text('Edit fic'));
    await tester.pumpAndSettle();

    expect(find.text('The fic'), findsWidgets);
    expect(find.text('AO3 tags (read only)'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Title'),
      'The Lantern Keeper (edit)',
    );
    await breathe(tester, rounds: 3);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await breathe(tester, rounds: 30);
    await tester.pumpAndSettle();

    final Work? saved = await workDao.findById(id);
    expect(saved?.title, 'The Lantern Keeper (edit)');
    // Fields I did not touch keep their values.
    expect(saved?.notes, 'Read this on the train.');
    expect(saved?.readingStatus, ReadingStatus.reading);
    expect(saved?.chaptersTotal, 5);

    final List<Tag> ao3Before =
        stored.tags.where((Tag t) => t.kind.isWorkTag).toList();
    final List<Tag> ao3After =
        saved!.tags.where((Tag t) => t.kind.isWorkTag).toList();
    expect(ao3After.length, ao3Before.length);
    for (int i = 0; i < ao3Before.length; i++) {
      expect(ao3After[i].name, ao3Before[i].name);
      expect(ao3After[i].kind, ao3Before[i].kind);
      expect(ao3After[i].position, ao3Before[i].position);
    }
    expect(saved.bookmarkTags.map((Tag t) => t.name), contains('comfort read'));
    expect(saved.customLabels.map((Tag t) => t.name), contains('train book'));
  });

  testWidgets('a corrected title keeps the bookmark facts I did not edit',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(makeWork().copyWith(
      bookmarkId: 'bookmark-77',
      bookmarkPrivate: true,
      bookmarkRec: true,
      bookmarkCollections: 'Cozy Reads',
      isMarkedForLater: true,
      ao3SeriesId: 'series-5',
      hiddenAt: DateTime(2026, 4, 4),
      ao3FetchedAt: DateTime(2026, 5, 2),
    ));

    await tester.pumpWidget(harness(id));
    await pumpUntil(tester, find.byTooltip('Edit this fic'));
    await tester.tap(find.byTooltip('Edit this fic'));
    await pumpUntil(tester, find.text('Edit fic'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Title'),
      'The Lantern Keeper (fixed)',
    );
    await breathe(tester, rounds: 3);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await breathe(tester, rounds: 30);
    await tester.pumpAndSettle();

    final Work? saved = await workDao.findById(id);
    expect(saved?.title, 'The Lantern Keeper (fixed)');
    // None of these can be edited on the screen, so all of them must survive.
    expect(saved?.isMarkedForLater, isTrue);
    expect(saved?.bookmarkId, 'bookmark-77');
    expect(saved?.bookmarkPrivate, isTrue);
    expect(saved?.bookmarkRec, isTrue);
    expect(saved?.bookmarkCollections, 'Cozy Reads');
    expect(saved?.ao3SeriesId, 'series-5');
    expect(saved?.hiddenAt, isNotNull);
    expect(saved?.ao3FetchedAt, isNotNull,
        reason: 'a lost read stamp would put this work at the head of the '
            'next sync queue');
  });
}
