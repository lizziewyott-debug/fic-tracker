/// Stage 4 data tests: the Dashboard figures, the WIP estimate, the goal pace,
/// the fandom tag counts, the bingo card and the settings round trips.
/// No network, no widgets.
library;

import 'package:fic_tracker/core/main_screens/bingo.dart';
import 'package:fic_tracker/core/main_screens/dashboard_stats.dart';
import 'package:fic_tracker/core/main_screens/fandom_stats.dart';
import 'package:fic_tracker/core/main_screens/goals.dart';
import 'package:fic_tracker/core/main_screens/wip_tracker.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work makeWork({
  String title = 'A Work',
  ReadingStatus status = ReadingStatus.unread,
  WorkStatus workStatus = WorkStatus.unknown,
  int? words,
  int? posted,
  int? total,
  int? chapter,
  DateTime? started,
  DateTime? finished,
  DateTime? updated,
  DateTime? lastUpdated,
  DateTime? createdAt,
  Priority priority = Priority.none,
  String? recommendedBy,
  List<String> fandoms = const <String>[],
  List<String> relationships = const <String>[],
  List<String> characters = const <String>[],
  List<String> freeform = const <String>[],
}) {
  return Work(
    title: title,
    readingStatus: status,
    workStatus: workStatus,
    wordCount: words,
    chaptersPosted: posted,
    chaptersTotal: total,
    currentChapter: chapter,
    dateStarted: started,
    dateFinished: finished,
    updatedAt: updated,
    lastUpdated: lastUpdated,
    createdAt: createdAt,
    priority: priority,
    recommendedBy: recommendedBy,
    tags: <Tag>[
      for (int i = 0; i < fandoms.length; i++)
        Tag(name: fandoms[i], kind: TagKind.fandom, position: i),
      for (int i = 0; i < relationships.length; i++)
        Tag(name: relationships[i], kind: TagKind.relationship, position: i),
      for (int i = 0; i < characters.length; i++)
        Tag(name: characters[i], kind: TagKind.character, position: i),
      for (int i = 0; i < freeform.length; i++)
        Tag(name: freeform[i], kind: TagKind.freeform, position: i),
    ],
  );
}

void main() {
  group('dashboard', () {
    test('counts only this year, and fills every month', () {
      final DashboardFigures figures = DashboardFigures.of(
        <Work>[
          makeWork(
            title: 'This year',
            status: ReadingStatus.read,
            words: 1000,
            posted: 5,
            finished: DateTime(2026, 3, 4),
            fandoms: <String>['Fandom A'],
          ),
          makeWork(
            title: 'Last year',
            status: ReadingStatus.read,
            words: 9000,
            finished: DateTime(2025, 12, 31),
            fandoms: <String>['Fandom B'],
          ),
          makeWork(
            title: 'In progress',
            status: ReadingStatus.reading,
            words: 4000,
            chapter: 3,
            updated: DateTime(2026, 5, 1),
            fandoms: <String>['Fandom A'],
          ),
        ],
        year: 2026,
        goalWords: 4000,
        today: DateTime(2026, 6, 1),
      );

      expect(figures.finished, 1);
      expect(figures.wordsRead, 1000);
      expect(figures.chaptersRead, 8); // 5 posted plus 3 read chapters
      expect(figures.currentlyReading, 1);
      expect(figures.months.length, 12);
      expect(figures.months[2].words, 1000);
      expect(figures.months[1].words, 0);
      expect(figures.fandoms, <String>['Fandom A']);
      expect(figures.goalFraction, 0.25);
    });

    test('a work with no finish date in a read status uses the update date',
        () {
      final DashboardFigures figures = DashboardFigures.of(
        <Work>[
          makeWork(
            status: ReadingStatus.read,
            words: 500,
            updated: DateTime(2026, 2, 2),
          ),
        ],
        year: 2026,
        goalWords: 1000,
        today: DateTime(2026, 2, 2),
      );
      expect(figures.finished, 1);
      expect(figures.wordsRead, 500);
    });

    test('due this week uses the chapter gap and skips works not followed', () {
      final DashboardFigures figures = DashboardFigures.of(
        <Work>[
          makeWork(
            title: 'Due',
            status: ReadingStatus.reading,
            workStatus: WorkStatus.wip,
            posted: 3,
            total: 5,
            started: DateTime(2026, 1, 1),
            lastUpdated: DateTime(2026, 1, 21),
          ),
          makeWork(
            title: 'Not started',
            status: ReadingStatus.unread,
            workStatus: WorkStatus.wip,
            posted: 2,
            total: 4,
            lastUpdated: DateTime(2026, 1, 21),
          ),
        ],
        year: 2026,
        goalWords: 1000,
        today: DateTime(2026, 1, 24),
      );
      expect(figures.dueThisWeek.length, 1);
      expect(figures.dueThisWeek.first.work.title, 'Due');
    });
  });

  group('wip tracker', () {
    test('estimate, weekday and late days come from the dates', () {
      final WipInfo info = WipInfo.of(
        makeWork(
          status: ReadingStatus.reading,
          workStatus: WorkStatus.wip,
          posted: 4,
          total: 9,
          started: DateTime(2026, 1, 1),
          lastUpdated: DateTime(2026, 1, 31),
        ),
        today: DateTime(2026, 2, 20),
      );
      expect(info.gapDays, 10);
      expect(info.estimated, isFalse);
      expect(info.usualWeekday, DateTime(2026, 1, 31).weekday);
      expect(info.nextExpected, DateTime(2026, 2, 10));
      expect(info.daysLate, 10);
      expect(info.overdue, isTrue);
    });

    test('a work with one chapter uses the simple week and is an estimate', () {
      final WipInfo info = WipInfo.of(
        makeWork(
          status: ReadingStatus.reading,
          workStatus: WorkStatus.wip,
          posted: 1,
          lastUpdated: DateTime(2026, 3, 1),
        ),
        today: DateTime(2026, 3, 3),
      );
      expect(info.gapDays, 7);
      expect(info.estimated, isTrue);
      expect(info.overdue, isFalse);
    });

    test('only works I follow and that are unfinished are tracked', () {
      final List<WipInfo> wips = trackedWips(
        <Work>[
          makeWork(status: ReadingStatus.read, workStatus: WorkStatus.wip),
          makeWork(status: ReadingStatus.dropped, workStatus: WorkStatus.wip),
          makeWork(status: ReadingStatus.reading, workStatus: WorkStatus.wip),
        ],
        today: DateTime(2026, 3, 3),
      );
      expect(wips.length, 1);
    });

    test('update days land in the right month', () {
      final Set<int> days = updateDaysInMonth(
        <Work>[
          makeWork(lastUpdated: DateTime(2026, 4, 2)),
          makeWork(lastUpdated: DateTime(2026, 4, 9)),
          makeWork(lastUpdated: DateTime(2026, 5, 1)),
        ],
        2026,
        4,
      );
      expect(days, <int>{2, 9});
    });
  });

  group('goals', () {
    test('pace compares read words with the share of the year gone', () {
      final GoalProgress progress = GoalProgress.of(
        <Work>[
          makeWork(
            status: ReadingStatus.read,
            words: 600000,
            finished: DateTime(2026, 3, 1),
          ),
        ],
        year: 2026,
        goalWords: 1200000,
        today: DateTime(2026, 7, 2),
      );
      expect(progress.wordsRead, 600000);
      expect(progress.expectedByNow, greaterThan(500000));
      expect(progress.ahead, isFalse);
      expect(progress.months[2].words, 600000);
      expect(progress.daysLeft, greaterThan(0));
    });

    test('the goal is kept and read back with a sensible default', () async {
      final TestLibrary library = await TestLibrary.open();
      addTearDown(library.dispose);
      final GoalsStore store = GoalsStore(library.settings);
      expect(await store.yearWords(), GoalsStore.defaultYearWords);
      await store.setYearWords(500000);
      expect(await store.yearWords(), 500000);
      await store.setYearWords(10); // below the floor
      expect(await store.yearWords(), 1000);
    });
  });

  group('fandom stats', () {
    test('a crossover is counted under each fandom, tags need two works', () {
      final List<FandomStat> stats = fandomStats(
        <Work>[
          makeWork(
            title: 'One',
            fandoms: <String>['A', 'B'],
            relationships: <String>['X/Y'],
            freeform: <String>['Fluff'],
          ),
          makeWork(
            title: 'Two',
            fandoms: <String>['A'],
            relationships: <String>['x/y'],
            freeform: <String>['Fluff'],
          ),
          makeWork(
            title: 'Three',
            fandoms: <String>['B'],
            characters: <String>['X'],
          ),
        ],
      );
      expect(stats.length, 2);
      final FandomStat a = stats.firstWhere((FandomStat s) => s.fandom == 'A');
      final FandomStat b = stats.firstWhere((FandomStat s) => s.fandom == 'B');
      expect(a.works, 2);
      expect(b.works, 2);
      // "X/Y" and "x/y" are one tag with two works, shown in the spelling
      // AO3 used most often (here once each, so the first one seen).
      final TagCount pair =
          a.tags.firstWhere((TagCount t) => t.name.toLowerCase() == 'x/y');
      expect(pair.works, 2);
      // A tag on a single work is hidden.
      expect(a.tags.any((TagCount t) => t.name.toLowerCase() == 'x'), isFalse);
    });

    test('a blocked tag is left out', () {
      final List<FandomStat> stats = fandomStats(
        <Work>[
          makeWork(fandoms: <String>['A'], freeform: <String>['Fluff']),
          makeWork(fandoms: <String>['A'], freeform: <String>['Fluff']),
        ],
        blockedTags: <String>{'fluff'},
      );
      expect(stats.single.tags, isEmpty);
    });
  });

  group('reading bingo', () {
    test('the default card has the 25 squares from the master prompt', () {
      final BingoCard card = BingoCard.fresh();
      expect(card.squares.length, 25);
      expect(card.squares.first.text, 'Rarepair');
      expect(card.squares[12].text, 'FREE SPACE');
      expect(card.squares[12].done, isTrue);
      expect(card.squares.last.text, "Rival fandom's big ship");
      expect(card.toggle(12).squares[12].done, isTrue,
          reason: 'the free space never clears');
    });

    test('mark, edit and reset work, and the card survives a round trip', () {
      BingoCard card = BingoCard.fresh();
      card = card.toggle(0);
      expect(card.squares.first.done, isTrue);
      expect(card.doneCount, 2);
      card = card.setText(1, 'My own square');
      expect(card.squares[1].text, 'My own square');
      final BingoCard back = BingoCard.fromJson(card.toJson());
      expect(back.squares[1].text, 'My own square');
      expect(back.squares.first.done, isTrue);
      expect(back.reset().squares[1].text, 'Under 5k');
    });

    test('the card is saved in settings, and an empty value gives the default',
        () async {
      final TestLibrary library = await TestLibrary.open();
      addTearDown(library.dispose);
      final BingoStore store = BingoStore.fromSettings(library.settings);
      expect((await store.load()).squares.first.text, 'Rarepair');
      await store.save(BingoCard.fresh().toggle(3));
      final BingoCard loaded = await store.load();
      expect(loaded.squares[3].done, isTrue);
      await library.settings.write(BingoStore.cardKey, 'not json');
      expect((await store.load()).squares.length, 25);
    });
  });
}
