/// Stage 5: custom reading challenges, their store, and their progress.
library;

import 'package:fic_tracker/core/main_screens/challenges.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work finished(
  String title, {
  int? words,
  DateTime? when,
  List<String> fandoms = const <String>[],
  ReadingStatus status = ReadingStatus.read,
}) =>
    Work(
      title: title,
      wordCount: words,
      readingStatus: status,
      dateFinished: when,
      updatedAt: when ?? DateTime(2026, 1, 1),
      tags: <Tag>[
        for (final String fandom in fandoms)
          Tag(name: fandom, kind: TagKind.fandom),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;

  setUp(() async {
    library = await TestLibrary.open();
  });

  tearDown(() async {
    await library.dispose();
  });

  group('challenge store', () {
    test('a challenge is saved, edited and removed', () async {
      final ChallengesStore store = ChallengesStore(library.settings);
      expect(await store.all(), isEmpty);

      final ReadingChallenge? added = await store.add(
        name: '  Ten new fandom fics ',
        kind: ChallengeKind.fandom,
        target: 10,
        fandom: '  New Fandom ',
        year: 2026,
      );
      expect(added, isNotNull);
      expect(added!.name, 'Ten new fandom fics');
      expect(added.fandom, 'New Fandom');

      final List<ReadingChallenge> all = await store.all();
      expect(all.length, 1);
      expect(all.single.kind, ChallengeKind.fandom);
      expect(all.single.target, 10);
      expect(all.single.year, 2026);

      expect(await store.update(all.single.copyWith(target: 12)), isTrue);
      expect((await store.all()).single.target, 12);

      expect(await store.remove(added.id), isTrue);
      expect(await store.all(), isEmpty);
      expect(await store.remove(added.id), isFalse);
    });

    test('blank names and targets below one are refused', () async {
      final ChallengesStore store = ChallengesStore(library.settings);
      expect(
          await store.add(name: '  ', kind: ChallengeKind.stories, target: 3),
          isNull);
      expect(
          await store.add(name: 'Zero', kind: ChallengeKind.stories, target: 0),
          isNull);
      expect(await store.all(), isEmpty);
    });

    test('a damaged line gives an empty list and bad entries are skipped',
        () async {
      await library.settings.write(ChallengesStore.key, 'not json');
      final ChallengesStore store = ChallengesStore(library.settings);
      expect(await store.all(), isEmpty);
      await library.settings.write(
        ChallengesStore.key,
        '[{"id":"a","name":"Good","kind":"words","target":0,"year":2026},'
        '{"id":"","name":"No id"},{"id":"b","name":""}]',
      );
      final List<ReadingChallenge> all = await store.all();
      expect(all.length, 1);
      expect(all.single.id, 'a');
      expect(all.single.target, 1);
      expect(all.single.kind, ChallengeKind.words);
    });

    test('the year defaults to this year, and a bad year is repaired', () {
      final ReadingChallenge? parsed = ReadingChallenge.fromJson(
          <String, Object?>{'id': 'x', 'name': 'Bad year', 'year': 99});
      expect(parsed, isNotNull);
      expect(parsed!.year, DateTime.now().year);
    });
  });

  group('challenge progress', () {
    test('story count counts finished fics in the chosen year only', () {
      final List<Work> works = <Work>[
        finished('One', when: DateTime(2026, 2, 1)),
        finished('Two', when: DateTime(2026, 7, 4)),
        finished('Last year', when: DateTime(2025, 12, 31)),
        finished('Still reading', status: ReadingStatus.reading),
        Work(
          title: 'Unread',
          readingStatus: ReadingStatus.unread,
          updatedAt: DateTime(2026, 3, 3),
        ),
      ];
      const ReadingChallenge challenge = ReadingChallenge(
        id: 'c1',
        name: 'Read 10 fics',
        kind: ChallengeKind.stories,
        target: 10,
        year: 2026,
      );
      final ChallengeProgress progress = ChallengeProgress.of(challenge, works);
      expect(progress.current, 2);
      expect(progress.remaining, 8);
      expect(progress.done, isFalse);
      expect(progress.fraction, closeTo(0.2, 0.0001));
    });

    test('a fic with no date finished uses updatedAt when marked read', () {
      final List<Work> works = <Work>[
        Work(
          title: 'Marked read today',
          readingStatus: ReadingStatus.read,
          updatedAt: DateTime(2026, 5, 5),
        ),
      ];
      const ReadingChallenge challenge = ReadingChallenge(
        id: 'c1',
        name: 'Three fics',
        kind: ChallengeKind.stories,
        target: 3,
        year: 2026,
      );
      expect(ChallengeProgress.of(challenge, works).current, 1);
    });

    test('word count adds the words of finished fics', () {
      final List<Work> works = <Work>[
        finished('Short', words: 30000, when: DateTime(2026, 1, 10)),
        finished('Long', words: 120000, when: DateTime(2026, 4, 10)),
        finished('No count', when: DateTime(2026, 4, 11)),
        finished('Old', words: 90000, when: DateTime(2024, 1, 1)),
      ];
      const ReadingChallenge challenge = ReadingChallenge(
        id: 'c2',
        name: '500k words',
        kind: ChallengeKind.words,
        target: 500000,
        year: 2026,
      );
      final ChallengeProgress progress = ChallengeProgress.of(challenge, works);
      expect(progress.current, 150000);
      expect(progress.fraction, closeTo(0.3, 0.0001));
    });

    test('a fandom challenge matches the fandom name without caring about case',
        () {
      final List<Work> works = <Work>[
        finished('One',
            when: DateTime(2026, 2, 1), fandoms: <String>['New Fandom']),
        finished('Two',
            when: DateTime(2026, 3, 1), fandoms: <String>['new fandom']),
        finished('Three',
            when: DateTime(2026, 4, 1), fandoms: <String>['Other']),
        finished('Cross',
            when: DateTime(2026, 5, 1),
            fandoms: <String>['Other', 'New Fandom']),
      ];
      const ReadingChallenge challenge = ReadingChallenge(
        id: 'c3',
        name: '10 from a new fandom',
        kind: ChallengeKind.fandom,
        target: 10,
        fandom: 'New Fandom',
        year: 2026,
      );
      final ChallengeProgress progress = ChallengeProgress.of(challenge, works);
      expect(progress.current, 3);
      expect(progress.remaining, 7);
      expect(progress.done, isFalse);
    });

    test('a challenge is done at the target and never over 100 percent', () {
      final List<Work> works = <Work>[
        finished('One', when: DateTime(2026, 1, 1)),
        finished('Two', when: DateTime(2026, 1, 2)),
        finished('Three', when: DateTime(2026, 1, 3)),
      ];
      const ReadingChallenge challenge = ReadingChallenge(
        id: 'c4',
        name: 'Two fics',
        kind: ChallengeKind.stories,
        target: 2,
        year: 2026,
      );
      final ChallengeProgress progress = ChallengeProgress.of(challenge, works);
      expect(progress.current, 3);
      expect(progress.done, isTrue);
      expect(progress.remaining, 0);
      expect(progress.fraction, 1.0);
    });

    test('several challenges each get their own progress', () async {
      final ChallengesStore store = ChallengesStore(library.settings);
      await store.add(
          name: 'Count', kind: ChallengeKind.stories, target: 5, year: 2026);
      await store.add(
          name: 'Words', kind: ChallengeKind.words, target: 100000, year: 2026);
      final List<ChallengeProgress> list = challengeProgress(
        await store.all(),
        <Work>[
          finished('One', words: 60000, when: DateTime(2026, 2, 1)),
        ],
      );
      expect(list.length, 2);
      expect(list[0].current, 1);
      expect(list[1].current, 60000);
    });

    test('challenges export is a CSV table with progress and done', () {
      const ReadingChallenge fandom = ReadingChallenge(
        id: 'c5',
        name: 'Ten new fandom fics',
        kind: ChallengeKind.fandom,
        target: 10,
        fandom: 'New Fandom',
        year: 2026,
      );
      const ReadingChallenge stories = ReadingChallenge(
        id: 'c6',
        name: 'One, with a comma',
        kind: ChallengeKind.stories,
        target: 1,
        year: 2026,
      );
      final List<ChallengeProgress> items = challengeProgress(
        <ReadingChallenge>[fandom, stories],
        <Work>[
          finished('One',
              when: DateTime(2026, 2, 1), fandoms: <String>['New Fandom']),
        ],
      );
      final String csv = challengesCsv(items);
      expect(csv.startsWith('\uFEFF'), isTrue);
      final List<String> lines =
          csv.split('\r\n').where((String line) => line.isNotEmpty).toList();
      expect(lines.length, 3);
      expect(lines.first, contains('Name,What to count,Target'));
      expect(lines[1], contains('Ten new fandom fics'));
      expect(lines[1], contains('New Fandom'));
      expect(lines[1], contains('10'));
      expect(lines[1], endsWith('No'));
      expect(lines[2], contains('"One, with a comma"'));
      expect(lines[2], contains('100'));
      expect(lines[2], endsWith('Yes'));
    });
  });
}
