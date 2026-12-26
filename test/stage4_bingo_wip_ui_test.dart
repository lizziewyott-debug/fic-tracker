/// Stage 4 UI: Reading Bingo auto marks, override, cards, templates and
/// archive; WIP Tracker snooze, mute and the hiatus mark.
library;

import 'package:fic_tracker/core/main_screens/bingo.dart';
import 'package:fic_tracker/core/main_screens/wip_tracker.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/bingo/bingo_screen.dart';
import 'package:fic_tracker/ui/wip/wip_tracker_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 400}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder');
}

Future<void> _waitGone(WidgetTester tester, Finder finder,
    {int rounds = 400}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder to go');
}

Future<void> _tapSettled(WidgetTester tester, Finder finder) async {
  await _waitFor(tester, finder);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  Future<void> openLibrary() async {
    library = await TestLibrary.open();
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
  }

  tearDown(() async {
    revision.dispose();
    await library.dispose();
  });

  Widget harness(Widget home) => testApp(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        themes: themes,
        libraryRevision: revision,
        rootFolder: library.directory.path,
        appVersion: 'test',
        home: home,
      );

  testWidgets('Bingo auto-marks, overrides, cards, templates and archive',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      await library.workDao.insert(
        const Work(
          title: 'Short fic',
          ao3Id: 'ao3-short',
          wordCount: 3000,
          tags: <Tag>[
            Tag(name: 'Sea Tales', kind: TagKind.fandom),
          ],
        ),
      );
    });

    await tester.pumpWidget(harness(const BingoScreen()));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('bingo-square-1')));
    await settleAsync(tester, rounds: 50);

    // Under 5k (index 1), a new-to-you fandom and FREE SPACE mark themselves.
    expect(find.textContaining('3 of 25 squares marked'), findsOneWidget);

    // My tap overrides the auto mark.
    await tester.tap(find.byKey(const ValueKey<String>('bingo-square-1')));
    await _waitFor(tester, find.textContaining('2 of 25 squares marked'));

    // Long press opens the edit box; going back to automatic marks it again.
    await tester
        .longPress(find.byKey(const ValueKey<String>('bingo-square-1')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('bingo-square-auto')));
    await tester.tap(find.byKey(const ValueKey<String>('bingo-square-auto')));
    await settleAsync(tester, rounds: 40);
    await _waitFor(tester, find.textContaining('3 of 25 squares marked'));

    // New card, then archive it into the past years list.
    await tester.tap(find.byKey(const ValueKey<String>('bingo-new-card')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('bingo-new-name')));
    await tester.enterText(
        find.byKey(const ValueKey<String>('bingo-new-name')), 'Year card');
    await tester.enterText(
        find.byKey(const ValueKey<String>('bingo-new-year')), '2026');
    await tester.tap(find.byKey(const ValueKey<String>('bingo-new-create')));
    await settleAsync(tester, rounds: 50);
    await _waitFor(tester, find.textContaining('Year card (2026)'));

    await tester.tap(find.byKey(const ValueKey<String>('bingo-archive-card')));
    await settleAsync(tester, rounds: 50);
    await _waitFor(tester, find.textContaining('2026 · Year card'));

    final List<BingoCardData> cards = await tester
            .runAsync(() => BingoLibraryStore(library.settings).loadCards()) ??
        <BingoCardData>[];
    expect(cards.where((BingoCardData c) => c.archived).length, 1);
    expect(cards.where((BingoCardData c) => !c.archived).length, 1);

    // Edit the classic template name and one square, then find it again.
    await tester.tap(find.byKey(const ValueKey<String>('bingo-templates')));
    await _waitFor(tester,
        find.byKey(const ValueKey<String>('bingo-template-edit-classic')));
    await tester
        .tap(find.byKey(const ValueKey<String>('bingo-template-edit-classic')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('bingo-template-name')));
    await tester.enterText(
        find.byKey(const ValueKey<String>('bingo-template-name')),
        'My classic');
    await tester
        .tap(find.byKey(const ValueKey<String>('bingo-template-square-0')));
    await _waitFor(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField).last, 'My first square');
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
    await settleAsync(tester, rounds: 30);
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('bingo-template-save')));
    await tester.tap(find.byKey(const ValueKey<String>('bingo-template-save')));
    await settleAsync(tester, rounds: 30);
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('bingo-templates-close')));
    await tester
        .tap(find.byKey(const ValueKey<String>('bingo-templates-close')));
    await settleAsync(tester, rounds: 40);

    final List<BingoTemplate> templates = await tester.runAsync(
            () => BingoLibraryStore(library.settings).loadTemplates()) ??
        <BingoTemplate>[];
    expect(templates.first.name, 'My classic');
    expect(templates.first.squares.first.text, 'My first square');

    await tester.tap(find.byKey(const ValueKey<String>('bingo-templates')));
    await _waitFor(tester, find.text('My classic'));
    expect(find.text('My classic'), findsOneWidget);
  });

  testWidgets('WIP Tracker snoozes, mutes and marks possibly on hiatus',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late int workId;
    await tester.runAsync(() async {
      await openLibrary();
      workId = await library.workDao.insert(
        Work(
          title: 'Quiet fic',
          ao3Id: 'ao3-quiet',
          chaptersPosted: 2,
          workStatus: WorkStatus.wip,
          readingStatus: ReadingStatus.unread,
          lastUpdated: DateTime.now().subtract(const Duration(days: 100)),
        ),
      );
    });

    await tester.pumpWidget(harness(const WipTrackerScreen()));
    await _waitFor(tester, find.byKey(ValueKey<String>('wip-actions-$workId')));
    await settleAsync(tester, rounds: 50);
    expect(find.byKey(ValueKey<String>('wip-hiatus-label-$workId')),
        findsOneWidget);

    // Raise the limit above 100 days: the automatic mark goes away.
    await tester.tap(find.byKey(const ValueKey<String>('wip-hiatus-days')));
    await _tapSettled(tester, find.text('120'));
    await settleAsync(tester, rounds: 50);
    await _waitGone(
        tester, find.byKey(ValueKey<String>('wip-hiatus-label-$workId')));
    final int? limit = await tester
        .runAsync(() => WipMarkStore(library.settings).loadHiatusDays());
    expect(limit, 120);

    // Mark it myself, then clear the mark.
    await tester.tap(find.byKey(ValueKey<String>('wip-actions-$workId')));
    await _tapSettled(
        tester, find.byKey(const ValueKey<String>('wip-action-hiatus')));
    await settleAsync(tester, rounds: 50);
    await _waitFor(
        tester, find.byKey(ValueKey<String>('wip-hiatus-label-$workId')));
    final Map<int, WipMark> marks =
        await tester.runAsync(() => WipMarkStore(library.settings).loadAll()) ??
            <int, WipMark>{};
    expect(marks[workId]!.possibleHiatus, isTrue);

    await tester.tap(find.byKey(ValueKey<String>('wip-actions-$workId')));
    await _tapSettled(
        tester, find.byKey(const ValueKey<String>('wip-action-not-hiatus')));
    await settleAsync(tester, rounds: 50);
    await _waitGone(
        tester, find.byKey(ValueKey<String>('wip-hiatus-label-$workId')));

    // Snooze moves it out of the active list; wake brings it back.
    await tester.tap(find.byKey(ValueKey<String>('wip-actions-$workId')));
    await _tapSettled(
        tester, find.byKey(const ValueKey<String>('wip-action-snooze-7')));
    await settleAsync(tester, rounds: 50);
    await _waitFor(tester, find.byKey(ValueKey<String>('wip-wake-$workId')));
    expect(find.byKey(ValueKey<String>('wip-actions-$workId')), findsNothing);
    await tester.tap(find.byKey(ValueKey<String>('wip-wake-$workId')));
    await settleAsync(tester, rounds: 50);
    await _waitFor(tester, find.byKey(ValueKey<String>('wip-actions-$workId')));

    // Mute moves it to the muted group; unmute brings it back.
    await tester.tap(find.byKey(ValueKey<String>('wip-actions-$workId')));
    await _tapSettled(
        tester, find.byKey(const ValueKey<String>('wip-action-mute')));
    await settleAsync(tester, rounds: 50);
    await _waitFor(tester, find.byKey(ValueKey<String>('wip-unmute-$workId')));
    expect(find.byKey(ValueKey<String>('wip-actions-$workId')), findsNothing);
    await tester.tap(find.byKey(ValueKey<String>('wip-unmute-$workId')));
    await settleAsync(tester, rounds: 50);
    await _waitFor(tester, find.byKey(ValueKey<String>('wip-actions-$workId')));

    final Work? work =
        await tester.runAsync<Work?>(() => library.workDao.findById(workId));
    expect(work!.workStatus, WorkStatus.wip,
        reason: 'no AO3 status is changed by tracker marks');
  });
}
