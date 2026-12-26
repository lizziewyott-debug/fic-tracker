/// Stage 8 accessibility checks for the main dialogs and sheets, and for the
/// controls on the detail, review, taste and reader screens.
library;

import 'dart:async';
import 'dart:io';

import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/ficsync/sync_service.dart';
import 'package:fic_tracker/core/home/home_layout.dart';
import 'package:fic_tracker/core/home/tag_curation.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/library/library_display.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reader/reader_settings.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/core/shell/shell_state.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/common/quick_add_dialog.dart';
import 'package:fic_tracker/ui/home/favorite_tags_sheet.dart';
import 'package:fic_tracker/ui/home/home_customize_sheet.dart';
import 'package:fic_tracker/ui/library/column_chooser_dialog.dart';
import 'package:fic_tracker/ui/library/library_display_dialog.dart';
import 'package:fic_tracker/ui/library/saved_search_store.dart';
import 'package:fic_tracker/ui/library/saved_searches_sheet.dart';
import 'package:fic_tracker/ui/reader/dictionary_sheet.dart';
import 'package:fic_tracker/ui/reader/reader_details_panel.dart';
import 'package:fic_tracker/ui/reader/reader_settings_sheet.dart';
import 'package:fic_tracker/ui/sync/sync_preview_dialog.dart';
import 'package:fic_tracker/ui/tags/bookmark_tag_dialogs.dart';
import 'package:fic_tracker/ui/taste/taste_screen.dart';
import 'package:fic_tracker/ui/work/work_detail_screen.dart';
import 'package:fic_tracker/ui/work/work_review_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

Future<void> _settle(WidgetTester tester, {int rounds = 30}) async {
  await settleAsync(tester, rounds: rounds);
}

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 800}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 15));
  }
  fail('Timed out waiting for $finder');
}

List<Object> _takeExceptions(WidgetTester tester) {
  final List<Object> problems = <Object>[];
  Object? problem;
  while ((problem = tester.takeException()) != null) {
    problems.add(problem!);
  }
  return problems;
}

Work _madeUpWork(int n, {int rating = 4}) => Work(
      title: 'The Long Made-up Title About Lanterns and Harbors, Part $n',
      ao3Id: 'access-$n',
      bookmarkId: 'access-$n',
      summary: 'A made-up summary with enough words to wrap on a small phone '
          'screen at large text.',
      notes: 'My own note about this made-up fic.',
      authors: <Author>[const Author(name: 'A Made-up Writer')],
      tags: <Tag>[
        const Tag(name: 'Lantern Fandom', kind: TagKind.fandom, position: 0),
        const Tag(
            name: 'Lantern Keeper/Sailor',
            kind: TagKind.relationship,
            position: 1),
        const Tag(name: 'Slow Burn', kind: TagKind.freeform, position: 2),
        const Tag(name: 'Comfort Read', kind: TagKind.bookmark, position: 3),
      ],
      readingStatus: n == 1 ? ReadingStatus.reading : ReadingStatus.toBeRead,
      workStatus: WorkStatus.wip,
      wordCount: 42000,
      chaptersPosted: 4,
      chaptersTotal: 12,
      currentChapter: 4,
      personalRating: rating,
      isFavorite: n == 1,
      lastUpdated: DateTime(2026, 3, 2),
      dateStarted: DateTime(2026, 2, 1),
    );

class _DialogLauncher extends StatelessWidget {
  const _DialogLauncher({required this.open});

  final void Function(BuildContext context) open;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Builder(
        builder: (BuildContext context) => Center(
          child: FilledButton(
            key: const ValueKey<String>('open-dialog'),
            onPressed: () => open(context),
            child: const Text('Open'),
          ),
        ),
      ),
    );
  }
}

Future<TestLibrary> _openLibrary(WidgetTester tester) async {
  final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
  addTearDown(library.dispose);
  await tester.runAsync(() async {
    final ThemeController themes = ThemeController(library.settings);
    await themes.load();
    themes.dispose();
    await ShellStateStore(library.settings)
        .save(ShellState().copyWith(tourDone: true));
  });
  return library;
}

Future<ThemeController> _themes(
    WidgetTester tester, TestLibrary library) async {
  late ThemeController themes;
  await tester.runAsync(() async {
    themes = ThemeController(library.settings);
    await themes.load();
  });
  addTearDown(themes.dispose);
  return themes;
}

void _phone(WidgetTester tester, {double height = 844}) {
  tester.view.physicalSize = Size(390, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the main dialogs and sheets fit a phone at 2x text',
      (WidgetTester tester) async {
    final TestLibrary library = await _openLibrary(tester);
    final ThemeController themes = await _themes(tester, library);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      await library.workDao.insert(_madeUpWork(1));
    });
    _phone(tester);

    final SavedSearchStore searches = SavedSearchStore(library.database.db);
    final LibraryColumnStore columns = LibraryColumnStore(library.settings);
    final LibraryDisplayStore displays = LibraryDisplayStore(library.settings);
    const CuratedTag tag = CuratedTag(
      key: 'freeform|slow burn',
      name: 'Slow Burn',
      originalName: 'Slow Burn',
      kind: TagKind.freeform,
      filterNames: <String>['Slow Burn'],
      ficCount: 3,
      ratedCount: 3,
      averageRating: 4.8,
      favourites: 1,
      finished: 1,
      dropped: 0,
      recentCount: 1,
      score: 10,
      pinned: false,
      hidden: false,
      manual: false,
    );

    final List<(String, void Function(BuildContext))> cases =
        <(String, void Function(BuildContext))>[
      ('quick add', (BuildContext c) => unawaited(showQuickAddDialog(c, null))),
      (
        'reader settings',
        (BuildContext c) =>
            unawaited(showReaderSettingsSheet(c, const ReaderSettings())),
      ),
      (
        'dictionary',
        (BuildContext c) => unawaited(showDictionarySheet(c, 'lantern')),
      ),
      (
        'saved searches',
        (BuildContext c) => unawaited(showSavedSearches(c, store: searches)),
      ),
      (
        'home customize',
        (BuildContext c) => unawaited(showHomeCustomizeSheet(
              c,
              layout: HomeLayout.defaults(),
              prefs: const HomePreferences(),
            )),
      ),
      (
        'favorite tags manage',
        (BuildContext c) => unawaited(showFavoriteTagsManageSheet(
              c,
              curation: const HomeTagCuration(),
              tags: const <CuratedTag>[tag],
              prefs: const HomePreferences(),
            )),
      ),
      (
        'column chooser',
        (BuildContext c) => unawaited(showColumnChooser(c, store: columns)),
      ),
      (
        'library display',
        (BuildContext c) => unawaited(showLibraryDisplayDialog(
              c,
              displayStore: displays,
              columnStore: columns,
              display: const LibraryDisplay(),
              columns: ColumnConfig.defaults(),
            )),
      ),
      (
        'bookmark tag preview',
        (BuildContext c) => unawaited(showDialog<void>(
              context: c,
              builder: (BuildContext _) => BookmarkTagPreviewDialog(
                rows: const <BookmarkTagPreviewRow>[
                  BookmarkTagPreviewRow(
                    title: 'The Long Made-up Title About Lanterns',
                    before: 'Old tag, Slow Burn',
                    after: 'Old tag, Slow Burn, Comfort Read',
                  ),
                ],
                title: 'Change the bookmark tags?',
                intro: 'This will change the bookmark on AO3.',
                beforeLabel: (String tags) => 'Before: $tags',
                afterLabel: (String tags) => 'After: $tags',
                moreLabel: (int count) => '+$count more',
                note: 'Only this bookmark changes.',
                cancelLabel: 'Cancel',
                saveLabel: 'Save the tags',
              ),
            )),
      ),
      (
        'sync preview',
        (BuildContext c) => unawaited(showSyncPreviewDialog(
              c,
              SyncPlan(
                file: File(p.join(library.directory.path, 'empty.ficsync')),
                works: const <WorkChange>[],
                settings: const <String, String>{},
                positions: const <SyncPosition>[],
                missingWorks: const <WorkChange>[],
                files: const <String, List<int>>{},
              ),
            )),
      ),
    ];

    for (final (String name, void Function(BuildContext) open) in cases) {
      await tester.pumpWidget(testApp(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        themes: themes,
        libraryRevision: revision,
        rootFolder: library.directory.path,
        textScale: 2.0,
        home: _DialogLauncher(open: open),
      ));
      await _settle(tester, rounds: 15);
      await tester.tap(find.byKey(const ValueKey<String>('open-dialog')));
      await _settle(tester, rounds: 30);
      expect(
        find.byType(BottomSheet).evaluate().isNotEmpty ||
            find.byType(Dialog).evaluate().isNotEmpty,
        isTrue,
        reason: '$name did not open',
      );
      final List<Object> problems = _takeExceptions(tester);
      expect(problems, isEmpty,
          reason: '$name overflows at 2x text: ${problems.join(' | ')}');
      await tester.pumpWidget(const SizedBox());
      await _settle(tester, rounds: 6);
    }
  });

  testWidgets('the review card stars work for a screen reader at 2x text',
      (WidgetTester tester) async {
    final TestLibrary library = await _openLibrary(tester);
    final ThemeController themes = await _themes(tester, library);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    late Work work;
    await tester.runAsync(() async {
      final int id = await library.workDao.insert(_madeUpWork(1));
      work = (await library.workDao.findById(id))!;
      await ReviewStore(library.settings)
          .save(id, const WorkReview(verdict: ReviewVerdict.liked));
    });
    _phone(tester, height: 1200);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      textScale: 2.0,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: WorkReviewCard(work: work),
        ),
      ),
    ));
    await _waitFor(tester, find.byKey(const ValueKey<String>('review-star-3')));
    await _settle(tester, rounds: 25);

    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      final Finder star3 = find.byKey(const ValueKey<String>('review-star-3'));
      await tester.ensureVisible(star3);
      await tester.pump();
      final Finder starLabel = find.bySemanticsLabel('Rate 3 of 5');
      expect(starLabel, findsWidgets);
      final SemanticsNode starNode = tester.getSemantics(starLabel.first);
      expect(starNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue,
          reason: 'a screen reader can give a star rating');
      tester.binding.pipelineOwner.semanticsOwner!
          .performAction(starNode.id, SemanticsAction.tap);
      await _settle(tester, rounds: 25);
      final Finder clear = find.bySemanticsLabel('Clear my rating');
      expect(clear, findsWidgets);
      final SemanticsNode clearNode = tester.getSemantics(clear.first);
      expect(
          clearNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

      await tester
          .tap(find.byKey(const ValueKey<String>('review-categories-toggle')));
      await tester.pump(const Duration(milliseconds: 300));
      final Finder plotStar =
          find.byKey(const ValueKey<String>('review-category-plot-star-3'));
      await _waitFor(tester, plotStar);
      await tester.ensureVisible(plotStar);
      await tester.pump();
      final Finder plotLabel =
          find.bySemanticsLabel(RegExp(r'^Rate .*: 3 of 5$'));
      expect(plotLabel, findsWidgets);
      final SemanticsNode plotNode = tester.getSemantics(plotLabel.first);
      expect(plotNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue,
          reason: 'a screen reader can rate a category');
    } finally {
      handle.dispose();
    }
    final List<Object> problems = _takeExceptions(tester);
    expect(problems, isEmpty,
        reason:
            'the review card overflows at 2x text: ${problems.join(' | ')}');
  });

  testWidgets('tag chips on work details and in the reader expose tap and hold',
      (WidgetTester tester) async {
    final TestLibrary library = await _openLibrary(tester);
    final ThemeController themes = await _themes(tester, library);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    late Work work;
    await tester.runAsync(() async {
      final int id = await library.workDao.insert(_madeUpWork(1));
      work = (await library.workDao.findById(id))!;
    });
    _phone(tester, height: 900);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      textScale: 2.0,
      home: WorkDetailScreen(workId: work.id!),
    ));
    await _waitFor(tester, find.textContaining('Long Made-up Title'));
    await _settle(tester, rounds: 40);
    expect(_takeExceptions(tester), isEmpty,
        reason: 'the work detail screen overflows at 2x text');

    await tester.scrollUntilVisible(
      find.text('Slow Burn'),
      200,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 60,
    );
    await _settle(tester, rounds: 15);
    expect(_takeExceptions(tester), isEmpty,
        reason: 'the work detail screen overflows at 2x text after scrolling');

    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      final Finder chip = find.bySemanticsLabel('Show fics tagged Slow Burn');
      expect(chip, findsWidgets);
      final SemanticsNode chipNode = tester.getSemantics(chip.first);
      expect(chipNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue,
          reason: 'a screen reader can open the tag list');
      expect(chipNode.getSemanticsData().hasAction(SemanticsAction.longPress),
          isTrue,
          reason: 'a screen reader can open the tag menu');

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(testApp(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        themes: themes,
        libraryRevision: revision,
        rootFolder: library.directory.path,
        textScale: 2.0,
        home: Scaffold(body: ReaderDetailsPanel(work: work)),
      ));
      await _settle(tester, rounds: 30);
      expect(_takeExceptions(tester), isEmpty,
          reason: 'the reader details panel overflows at 2x text');
      await tester.scrollUntilVisible(
        find.text('Slow Burn'),
        200,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pump();
      final Finder readerChip = find
          .bySemanticsLabel('Slow Burn. Tap to show every fic with this tag.');
      expect(readerChip, findsWidgets);
      final SemanticsNode readerNode = tester.getSemantics(readerChip.first);
      expect(
          readerNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue,
          reason: 'a screen reader can filter the library from the reader');
      expect(readerNode.getSemanticsData().hasAction(SemanticsAction.longPress),
          isTrue);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('taste chips fit at 2x text and can be used by a screen reader',
      (WidgetTester tester) async {
    final TestLibrary library = await _openLibrary(tester);
    final ThemeController themes = await _themes(tester, library);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      await library.workDao.insertMany(<Work>[
        _madeUpWork(1, rating: 5),
        _madeUpWork(2, rating: 5),
        _madeUpWork(3, rating: 5),
      ]);
    });
    _phone(tester, height: 1200);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      textScale: 2.0,
      home: const TasteScreen(),
    ));
    await _waitFor(tester, find.byKey(const ValueKey<String>('taste-loves')));
    await _settle(tester, rounds: 40);
    expect(_takeExceptions(tester), isEmpty,
        reason: 'the taste screen overflows at 2x text');

    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      final Finder chips = find.bySemanticsLabel(RegExp('Slow Burn, average'));
      expect(chips, findsWidgets);
      final SemanticsNode node = tester.getSemantics(chips.first);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue,
          reason: 'a screen reader can open the tag list from a taste chip');
      expect(
          node.getSemanticsData().hasAction(SemanticsAction.longPress), isTrue);
    } finally {
      handle.dispose();
    }
  });
}
