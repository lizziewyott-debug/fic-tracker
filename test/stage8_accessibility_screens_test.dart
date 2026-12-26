/// Stage 8 accessibility checks for the remaining screens and dialogs:
/// every shell page at large text on a phone, plus screen reader names,
/// roles and actions for the main list and dialog controls.
library;

import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/core/shell/shell_state.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/library/work_card.dart';
import 'package:fic_tracker/ui/library/work_cover_card.dart';
import 'package:fic_tracker/ui/library/work_row.dart';
import 'package:fic_tracker/ui/settings/theme_picker_screen.dart';
import 'package:fic_tracker/ui/shell/shell_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<void> _settle(WidgetTester tester, {int rounds = 40}) async {
  await settleAsync(tester, rounds: rounds);
}

Work _madeUpWork(int n, {bool favorite = false}) => Work(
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
      personalRating: 4,
      isFavorite: favorite,
      lastUpdated: DateTime(2026, 3, 2),
      dateStarted: DateTime(2026, 2, 1),
    );

MediaQuery _largePhone(Widget child) => MediaQuery(
      data: const MediaQueryData(
        size: Size(390, 844),
        textScaler: TextScaler.linear(2.0),
      ),
      child: child,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every shell page fits a phone at 2x text without overflow',
      (WidgetTester tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    late ThemeController themes;
    late ValueNotifier<int> revision;
    await tester.runAsync(() async {
      themes = ThemeController(library.settings);
      await themes.load();
      revision = ValueNotifier<int>(0);
      await library.workDao.insertMany(<Work>[
        _madeUpWork(1, favorite: true),
        _madeUpWork(2),
        _madeUpWork(3),
      ]);
      final List<Work> works = await library.workDao.all();
      await ReviewStore(library.settings).save(
        works.first.id!,
        const WorkReview(verdict: ReviewVerdict.liked, liked: 'Warm.'),
      );
      await ShellStateStore(library.settings)
          .save(ShellState().copyWith(tourDone: true));
    });
    addTearDown(revision.dispose);
    addTearDown(themes.dispose);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final ShellPageId page in ShellPageId.values) {
      final Widget body = shellPageFor(page);
      final Widget home = kBodyOnlyPages.contains(page)
          ? Scaffold(
              appBar: AppBar(title: Text(page.titleKey)),
              body: body,
            )
          : body;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(testApp(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        themes: themes,
        libraryRevision: revision,
        rootFolder: library.directory.path,
        appVersion: '1.5.0-test',
        home: _largePhone(home),
      ));
      await _settle(tester);
      final List<Object> problems = <Object>[];
      Object? problem;
      while ((problem = tester.takeException()) != null) {
        problems.add(problem!);
      }
      expect(problems, isEmpty,
          reason: 'shell page ${page.key} overflows at 2x text: '
              '${problems.join(' | ')}');
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  });

  testWidgets('library cards, rows and cover cards expose a tap action',
      (tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    late ThemeController themes;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    late Work work;
    await tester.runAsync(() async {
      themes = ThemeController(library.settings);
      await themes.load();
      final int id = await library.workDao.insert(_madeUpWork(1));
      work = (await library.workDao.findById(id))!;
    });
    addTearDown(revision.dispose);
    addTearDown(themes.dispose);

    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    int taps = 0;
    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: Scaffold(
        body: ListView(
          children: <Widget>[
            WorkCard(
              key: const ValueKey<String>('card'),
              work: work,
              onTap: () => taps++,
              onLongPress: () {},
            ),
            WorkRow(
              key: const ValueKey<String>('row'),
              work: work,
              onTap: () => taps++,
              onLongPress: () {},
            ),
            SizedBox(
              height: 240,
              child: WorkCoverCard(
                key: const ValueKey<String>('cover'),
                work: work,
                onTap: () => taps++,
                onLongPress: () {},
              ),
            ),
          ],
        ),
      ),
    ));
    await _settle(tester, rounds: 20);

    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      for (final String key in <String>['card', 'row', 'cover']) {
        final SemanticsNode node =
            tester.getSemantics(find.byKey(ValueKey<String>(key)));
        final SemanticsData data = node.getSemanticsData();
        expect(data.label, contains('Long Made-up Title'),
            reason: '$key has a screen reader name');
        expect(data.hasAction(SemanticsAction.tap), isTrue,
            reason: '$key lets a screen reader open the fic');
      }
      final SemanticsNode card =
          tester.getSemantics(find.byKey(const ValueKey<String>('card')));
      tester.binding.pipelineOwner.semanticsOwner!
          .performAction(card.id, SemanticsAction.tap);
      await tester.pump();
      expect(taps, greaterThan(0), reason: 'a screen reader tap opens the fic');
    } finally {
      handle.dispose();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the theme picker fits at 2x text and can be used by a reader',
      (tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    late ThemeController themes;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    await tester.runAsync(() async {
      themes = ThemeController(library.settings);
      await themes.load();
    });
    addTearDown(revision.dispose);
    addTearDown(themes.dispose);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: _largePhone(const ThemePickerScreen()),
    ));
    await _settle(tester, rounds: 40);
    final List<Object> problems = <Object>[];
    Object? problem;
    while ((problem = tester.takeException()) != null) {
      problems.add(problem!);
    }
    expect(problems, isEmpty,
        reason: 'the theme picker overflows at 2x text: $problems');

    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      final Finder sage = find.byKey(const ValueKey<String>('theme-sage'));
      expect(sage, findsWidgets);
      await tester.ensureVisible(sage.first);
      await tester.pump();
      final SemanticsNode node = tester.getSemantics(sage.first);
      final SemanticsData data = node.getSemanticsData();
      expect(data.label, contains('Sage'));
      expect(data.hasAction(SemanticsAction.tap), isTrue,
          reason: 'a screen reader can choose a theme');
    } finally {
      handle.dispose();
    }
  });
}
