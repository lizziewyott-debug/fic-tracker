/// Stage 10 tests: the reading calendar, the year figures, streaks, badges and
/// the two small stores. No screen is built here and nothing touches AO3.
library;

import 'package:fic_tracker/core/looking/reading_calendar.dart';
import 'package:fic_tracker/core/looking/reread_store.dart';
import 'package:fic_tracker/core/looking/streaks.dart';
import 'package:fic_tracker/core/looking/word_replacement_store.dart';
import 'package:fic_tracker/core/looking/year_in_review.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work work(
  int id, {
  String? title,
  int? words,
  DateTime? started,
  DateTime? finished,
  List<Tag> tags = const <Tag>[],
  List<Author> authors = const <Author>[],
}) {
  return Work(
    id: id,
    title: title ?? 'Work $id',
    wordCount: words,
    dateStarted: started,
    dateFinished: finished,
    tags: tags,
    authors: authors,
  );
}

void main() {
  group('the reading calendar', () {
    test('a started and finished day counts the work once', () {
      final Work one = work(
        1,
        title: 'One',
        started: DateTime(2026, 3, 2),
        finished: DateTime(2026, 3, 9),
      );
      final ReadingCalendar calendar =
          ReadingCalendar.build(works: <Work>[one]);
      expect(calendar.countOn(DateTime(2026, 3, 2)), 1);
      expect(calendar.countOn(DateTime(2026, 3, 9)), 1);
      expect(calendar.dayCount(2026, 3), 2);
      expect(calendar.dayCount(2026, 4), 0);
      expect(calendar.on(DateTime(2026, 3, 2)).first.source, 'started');
      expect(calendar.on(DateTime(2026, 3, 9)).first.source, 'finished');
    });

    test('a reread adds its own day, and a reading event adds another', () {
      final Work one = work(1, finished: DateTime(2026, 1, 5));
      final ReadingCalendar calendar = ReadingCalendar.build(
        works: <Work>[one],
        rereads: <Reread>[
          Reread(
            workId: 1,
            workTitle: 'One',
            finishedAt: DateTime(2026, 2, 3),
          ),
        ],
        events: <ReadingEvent>[
          ReadingEvent(
            workId: 1,
            day: '2026-02-04',
            at: DateTime(2026, 2, 4),
          ),
        ],
      );
      expect(calendar.dayCount(2026, 2), 2);
      expect(calendar.allDayKeys, contains('2026-02-04'));
      expect(calendar.on(DateTime(2026, 2, 3)).first.source, 'reread');
    });
  });

  group('the year in review', () {
    final List<Work> works = <Work>[
      work(
        1,
        title: 'Long',
        words: 20000,
        finished: DateTime(2026, 1, 10),
        tags: <Tag>[
          const Tag(name: 'Fandom A', kind: TagKind.fandom),
          const Tag(name: 'Ship A/B', kind: TagKind.relationship),
        ],
        authors: const <Author>[Author(name: 'Ann')],
      ),
      work(
        2,
        title: 'Short',
        words: 5000,
        finished: DateTime(2026, 1, 20),
        tags: <Tag>[
          const Tag(name: 'Fandom A', kind: TagKind.fandom),
          const Tag(name: 'Ship C/D', kind: TagKind.relationship),
        ],
        authors: const <Author>[Author(name: 'Bea')],
      ),
      work(
        3,
        title: 'Last year',
        words: 99999,
        finished: DateTime(2025, 6, 1),
      ),
    ];

    test('figures count only the chosen year', () {
      final YearReview review = YearReview.compute(year: 2026, works: works);
      expect(review.worksFinished, 2);
      expect(review.wordsRead, 25000);
      expect(review.longestTitle, 'Long');
      expect(review.fandoms.single.name, 'Fandom A');
      expect(review.fandoms.single.count, 2);
      expect(review.ships.length, 2);
      expect(review.authors.length, 2);
      expect(review.bestMonth, 'January');
    });

    test('a hidden block is left out of the figures', () {
      final YearReview review = YearReview.compute(
        year: 2026,
        works: works,
        hidden: <String>{ReviewBlocks.fandoms, ReviewBlocks.longest},
      );
      expect(review.shows(ReviewBlocks.fandoms), isFalse);
      expect(review.fandoms, isEmpty);
      expect(review.longestTitle, isNull);
      expect(review.worksFinished, 2);
    });

    test('an empty year says so', () {
      final YearReview review = YearReview.compute(year: 2024, works: works);
      expect(review.isEmpty, isTrue);
    });
  });

  group('streaks and badges', () {
    final DateTime today = DateTime(2026, 12, 11);

    test('a run that ends today counts from today', () {
      final StreakInfo info = StreakInfo.fromDays(
        <String>['2026-12-09', '2026-12-10', '2026-12-11'],
        today: today,
      );
      expect(info.current, 3);
      expect(info.longest, 3);
    });

    test('a run that ends yesterday still counts', () {
      final StreakInfo info = StreakInfo.fromDays(
        <String>['2026-12-09', '2026-12-10'],
        today: today,
      );
      expect(info.current, 2);
    });

    test('a gap breaks the run, and the longest is kept', () {
      final StreakInfo info = StreakInfo.fromDays(
        <String>[
          '2026-11-01',
          '2026-11-02',
          '2026-11-03',
          '2026-12-11',
        ],
        today: today,
      );
      expect(info.current, 1);
      expect(info.longest, 3);
    });

    test('no days means no streak', () {
      expect(StreakInfo.fromDays(const <String>[], today: today).current, 0);
    });

    test('badges come back with a plain list', () {
      final List<BadgeInfo> badges = Badges.compute(
        worksFinished: 10,
        wordsInBestMonth: 9000,
        rereads: 1,
        longestStreak: 3,
      );
      expect(badges.length, 6);
      expect(
        badges.firstWhere((BadgeInfo b) => b.name == 'Ten finished').earned,
        isTrue,
      );
      expect(
        badges
            .firstWhere((BadgeInfo b) => b.name == '10,000 words in a month')
            .earned,
        isFalse,
      );
    });
  });

  group('the stores', () {
    test('a reread is saved, read back and removed', () async {
      final TestLibrary library = await TestLibrary.open();
      addTearDown(library.dispose);
      final int workId = await library.workDao.insert(work(1, title: 'Saved'));
      final RereadStore store = RereadStore.fromAppDatabase(library.database);

      final int id = await store.add(
        Reread(
          workId: workId,
          startedAt: DateTime(2026, 5, 1),
          finishedAt: DateTime(2026, 5, 4),
          rating: 5,
          thoughts: 'Still good',
        ),
      );
      final List<Reread> read = await store.all();
      expect(read.length, 1);
      expect(read.single.workTitle, 'Saved');
      expect(read.single.rating, 5);
      expect(read.single.thoughts, 'Still good');
      expect((await store.inYear(2026)).length, 1);
      expect(await store.inYear(2025), isEmpty,
          reason: 'a year is read by the finish date only');

      await store.remove(id);
      expect(await store.all(), isEmpty);
    });

    test('a word replacement is saved, kept for one work and applied',
        () async {
      final TestLibrary library = await TestLibrary.open();
      addTearDown(library.dispose);
      final int workId = await library.workDao.insert(work(1));
      final WordReplacementStore store =
          WordReplacementStore.fromAppDatabase(library.database);

      await store.add(const WordReplacement(from: 'Sam', to: 'Sammy'));
      await store.add(
        WordReplacement(from: 'Sam', to: 'Samuel', workId: workId),
      );
      final List<WordReplacement> mine = await store.forWork(workId);
      expect(mine.length, 1);
      expect(mine.single.to, 'Samuel');
      final List<WordReplacement> other = await store.forWork(999);
      expect(other.single.to, 'Sammy');

      expect(
        WordReplacementStore.apply('Sam met Sam.', mine),
        'Samuel met Samuel.',
      );
      expect(
        WordReplacementStore.apply(
          'a longer word',
          <WordReplacement>[
            const WordReplacement(from: 'long', to: 'short'),
            const WordReplacement(from: 'longer', to: 'tiny'),
          ],
        ),
        'a tiny word',
        reason: 'the longest word is replaced first',
      );

      final int? refused = await store.add(
        const WordReplacement(from: '   ', to: 'x'),
      );
      expect(refused, isNull);
    });
  });
}
