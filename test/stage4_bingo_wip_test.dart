/// Stage 4 core: Reading Bingo cards, auto marks, templates and archive, plus
/// WIP snooze, mute and the adjustable possibly-on-hiatus mark.
library;

import 'package:fic_tracker/core/main_screens/bingo.dart';
import 'package:fic_tracker/core/main_screens/wip_tracker.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work _work({
  int? id,
  String title = 'Test fic',
  int? words,
  int? posted,
  int? total,
  int? current,
  List<String> tags = const <String>[],
  List<String> fandoms = const <String>[],
  String? language,
  String? recommendedBy,
  DateTime? started,
  DateTime? finished,
  DateTime? lastUpdated,
  WorkStatus workStatus = WorkStatus.wip,
  ReadingStatus reading = ReadingStatus.unread,
}) =>
    Work(
      title: title,
      id: id,
      ao3Id: 'ao3-${id ?? title.hashCode}',
      wordCount: words,
      chaptersPosted: posted,
      chaptersTotal: total,
      currentChapter: current,
      language: language,
      recommendedBy: recommendedBy,
      dateStarted: started,
      dateFinished: finished,
      lastUpdated: lastUpdated,
      workStatus: workStatus,
      readingStatus: reading,
      tags: <Tag>[
        for (int i = 0; i < fandoms.length; i++)
          Tag(name: fandoms[i], kind: TagKind.fandom, position: i),
        for (int i = 0; i < tags.length; i++)
          Tag(name: tags[i], kind: TagKind.freeform, position: 10 + i),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Reading Bingo auto marks', () {
    test('built-in squares mark from tags and reading data', () {
      final DateTime day = DateTime(2026, 3, 4);
      final List<Work> works = <Work>[
        _work(
          title: 'Short and cosy',
          words: 3000,
          posted: 25,
          current: 25,
          tags: <String>[
            'Enemies to Lovers',
            'Fake Dating',
            '5+1',
            'Canon Divergence',
            'Found Family',
            'Epistolary',
            'Time Travel',
            'Hurt/Comfort',
            'Modern AU',
            'Soulmate AU',
            'Slow Burn',
            'Fanart',
            'Podfic',
            'Translated',
          ],
          fandoms: <String>['Sea Tales'],
          language: 'English',
          recommendedBy: 'Sam',
          started: day,
          finished: day,
          lastUpdated: day,
        ),
      ];
      final BingoCard card = BingoCard.fresh().withAutoMarks(works);
      bool done(String text) =>
          card.squares.firstWhere((BingoSquare s) => s.text == text).done;
      expect(done('FREE SPACE'), isTrue);
      expect(done('Under 5k'), isTrue);
      expect(done('Over 100k'), isFalse);
      expect(done('Enemies to lovers'), isTrue);
      expect(done('Fake dating'), isTrue);
      expect(done('Canon divergence AU'), isTrue);
      expect(done('Found family'), isTrue);
      expect(done('Five+1'), isTrue);
      expect(done('Epistolary'), isTrue);
      expect(done('Time travel/fix-it'), isTrue);
      expect(done('Hurt/comfort'), isTrue);
      expect(done('Recced by a friend'), isTrue);
      expect(done('Modern AU'), isTrue);
      expect(done('Soulmate AU'), isTrue);
      expect(done('Finished in one sitting'), isTrue);
      expect(done('Slow burn (20+ chapters)'), isTrue);
      expect(done('Has fanart'), isTrue);
      expect(done('Podfic or fanart-inspired'), isTrue);
      expect(done('Historical AU'), isFalse);
      expect(done('New-to-you fandom'), isTrue);
      expect(done('Non-English or translated'), isTrue);
    });

    test('big words, crossovers, other language and WIP caught up', () {
      final List<Work> works = <Work>[
        _work(
          title: 'Long crossover',
          words: 150000,
          posted: 3,
          current: 3,
          fandoms: <String>['Sea Tales', 'Sky Tales'],
          language: 'Spanish',
        ),
      ];
      final BingoCard card = BingoCard.fresh().withAutoMarks(works);
      bool done(String text) =>
          card.squares.firstWhere((BingoSquare s) => s.text == text).done;
      expect(done('Over 100k'), isTrue);
      expect(done('Crossover'), isTrue);
      expect(done('WIP caught up on'), isTrue);
      expect(done('Non-English or translated'), isTrue);
    });

    test('a custom tag word rule marks a square', () {
      final BingoCard custom = BingoCard(<BingoSquare>[
        for (int i = 0; i < 25; i++)
          i == 0
              ? const BingoSquare('My square', rule: 'time loop')
              : BingoSquare(i == 12 ? 'FREE SPACE' : 'Square $i',
                  done: i == 12),
      ]);
      final List<Work> works = <Work>[
        _work(title: 'Loop', tags: <String>['Time Loop']),
      ];
      expect(custom.withAutoMarks(works).squares.first.done, isTrue);
      expect(bingoSquareAutoMatches(custom.squares.first, <Work>[]), isFalse);
    });

    test('my own tap overrides the rule and can go back to automatic', () {
      final List<Work> works = <Work>[_work(title: 'Short', words: 1000)];
      BingoCard card = BingoCard.fresh().withAutoMarks(works);
      final int index =
          card.squares.indexWhere((BingoSquare s) => s.text == 'Under 5k');
      expect(card.squares[index].done, isTrue);
      expect(card.squares[index].manual, isNull);

      card = card.toggle(index);
      expect(card.squares[index].done, isFalse);
      expect(card.squares[index].manual, isFalse);
      expect(card.withAutoMarks(works).squares[index].done, isFalse,
          reason: 'my override must win over the rule');

      card = card.clearManual(index);
      expect(card.squares[index].manual, isNull);
      expect(card.withAutoMarks(works).squares[index].done, isTrue);
    });

    test('a mark from the old single card is kept as my own choice', () {
      final BingoCard old = BingoCard.fresh().toggle(0);
      // Simulate the old format: no manual key on any square.
      final List<Object?> oldJson = <Object?>[
        for (final BingoSquare s in old.squares)
          <String, Object?>{'text': s.text, 'done': s.done},
      ];
      final BingoCard loaded = BingoCard.fromJson(oldJson);
      expect(loaded.squares.first.done, isTrue);
      expect(loaded.squares.first.manual, isTrue);
      final BingoCard marked = loaded.withAutoMarks(<Work>[]);
      expect(marked.squares.first.done, isTrue,
          reason: 'old marks must survive the update');
    });

    test('free space stays marked and square JSON keeps new fields', () {
      BingoCard card = BingoCard.fresh();
      card = card.toggle(12);
      expect(card.squares[12].done, isTrue);
      card = card.setRule(0, 'slow burn').copyWithManualForTest(0, true);
      final BingoCard again = BingoCard.fromJson(card.toJson());
      expect(again.squares.first.rule, 'slow burn');
      expect(again.squares.first.manual, isTrue);
      expect(again.squares.first.text, 'Rarepair');
    });
  });

  group('Reading Bingo cards, templates and archive', () {
    late TestLibrary library;

    setUp(() async {
      library = await TestLibrary.open();
    });

    tearDown(() async {
      await library.dispose();
    });

    test('old single card becomes the first card when cards are empty',
        () async {
      final BingoCard old = BingoCard.fresh().setText(0, 'Old square');
      await BingoStore(library.settings).save(old);
      final BingoLibraryStore store = BingoLibraryStore(library.settings);
      final List<BingoCardData> cards = await store.loadCards();
      expect(cards, hasLength(1));
      expect(cards.single.card.squares.first.text, 'Old square');
      expect(cards.single.archived, isFalse);
    });

    test('several cards, archive and restore save correctly', () async {
      final BingoLibraryStore store = BingoLibraryStore(library.settings);
      final BingoCardData one = BingoLibraryStore.newCard(
        name: '2025 card',
        year: 2025,
        card: BingoCard.fresh(),
      );
      final BingoCardData two = BingoLibraryStore.newCard(
        name: '2026 card',
        year: 2026,
        card: BingoCard.fresh(),
      );
      await store.saveCards(<BingoCardData>[
        one.copyWith(archived: true, archivedAt: DateTime(2025, 12, 31)),
        two,
      ]);
      final List<BingoCardData> loaded = await store.loadCards();
      expect(loaded, hasLength(2));
      expect(loaded.first.archived, isTrue);
      expect(loaded.first.year, 2025);
      expect(loaded.last.name, '2026 card');
      expect(loaded.last.archived, isFalse);
    });

    test('templates start classic, keep edits and make cards', () async {
      final BingoLibraryStore store = BingoLibraryStore(library.settings);
      final List<BingoTemplate> start = await store.loadTemplates();
      expect(start.single.id, 'classic');
      expect(start.single.toCard().squares.length, 25);

      final BingoTemplate custom = BingoTemplate(
        id: BingoLibraryStore.newTemplateId(),
        name: 'Cosy card',
        squares: <BingoSquare>[
          for (int i = 0; i < 25; i++)
            BingoSquare(
              i == 0 ? 'Tea and a blanket' : (i == 12 ? 'FREE SPACE' : 'S$i'),
              rule: i == 0 ? 'fluff' : '',
            ),
        ],
      );
      await store.saveTemplates(<BingoTemplate>[start.single, custom]);
      final List<BingoTemplate> loaded = await store.loadTemplates();
      expect(loaded, hasLength(2));
      expect(loaded.last.name, 'Cosy card');
      expect(loaded.last.squares.first.rule, 'fluff');

      final BingoCard card = loaded.last.toCard();
      expect(card.squares.first.text, 'Tea and a blanket');
      expect(card.squares[12].text, 'FREE SPACE');
      expect(card.squares[12].done, isTrue);
    });

    test('damaged card and template values fall back safely', () async {
      await library.settings.write(kBingoCardsKey, 'not json');
      await library.settings.write(kBingoTemplatesKey, '42');
      final BingoLibraryStore store = BingoLibraryStore(library.settings);
      expect((await store.loadCards()).single.card.squares.length, 25);
      expect((await store.loadTemplates()).single.id, 'classic');
    });
  });

  group('WIP Tracker marks', () {
    late TestLibrary library;

    setUp(() async {
      library = await TestLibrary.open();
    });

    tearDown(() async {
      await library.dispose();
    });

    test('snooze hides a WIP until its date and wake brings it back', () async {
      final DateTime today = DateTime(2026, 6, 20);
      final WipInfo info = WipInfo.of(
        _work(id: 1, title: 'Slow fic', lastUpdated: DateTime(2026, 6, 10)),
        today: today,
      );
      final WipArrangement snoozed = arrangeWips(
        <WipInfo>[info],
        <int, WipMark>{
          1: WipMark(snoozedUntil: DateTime(2026, 6, 25)),
        },
        today: today,
        hiatusDays: 60,
      );
      expect(snoozed.active, isEmpty);
      expect(snoozed.snoozed, hasLength(1));

      final WipArrangement awake = arrangeWips(
        <WipInfo>[info],
        <int, WipMark>{
          1: WipMark(snoozedUntil: DateTime(2026, 6, 19)),
        },
        today: today,
        hiatusDays: 60,
      );
      expect(awake.snoozed, isEmpty);
      expect(awake.active, hasLength(1));
    });

    test('mute moves a WIP to the muted group', () {
      final DateTime today = DateTime(2026, 6, 20);
      final WipInfo info = WipInfo.of(
        _work(id: 2, title: 'Muted fic', lastUpdated: DateTime(2026, 6, 18)),
        today: today,
      );
      final WipArrangement result = arrangeWips(
        <WipInfo>[info],
        <int, WipMark>{2: const WipMark(muted: true)},
        today: today,
        hiatusDays: 60,
      );
      expect(result.active, isEmpty);
      expect(result.muted, hasLength(1));
    });

    test('possibly on hiatus follows the adjustable limit and my override', () {
      final DateTime today = DateTime(2026, 6, 20);
      final Work work = _work(
        id: 3,
        title: 'Quiet fic',
        lastUpdated: DateTime(2026, 3, 1),
        posted: 2,
      );
      final WipInfo info = WipInfo.of(work, today: today);
      final WipArrangement strict = arrangeWips(
        <WipInfo>[info],
        <int, WipMark>{},
        today: today,
        hiatusDays: 60,
      );
      expect(strict.active.single.possiblyOnHiatus, isTrue);
      expect(strict.active.single.daysSinceUpdate, 111);

      final WipArrangement loose = arrangeWips(
        <WipInfo>[info],
        <int, WipMark>{},
        today: today,
        hiatusDays: 120,
      );
      expect(loose.active.single.possiblyOnHiatus, isFalse);

      final WipArrangement notYet = arrangeWips(
        <WipInfo>[info],
        <int, WipMark>{3: const WipMark(possibleHiatus: false)},
        today: today,
        hiatusDays: 60,
      );
      expect(notYet.active.single.possiblyOnHiatus, isFalse);

      final WipArrangement marked = arrangeWips(
        <WipInfo>[info],
        <int, WipMark>{3: const WipMark(possibleHiatus: true)},
        today: today,
        hiatusDays: 365,
      );
      expect(marked.active.single.possiblyOnHiatus, isTrue);
      expect(marked.active.single.info.work.workStatus, WorkStatus.wip,
          reason: 'the AO3 status never changes');
    });

    test('marks and the day limit save, load and clamp', () async {
      final WipMarkStore store = WipMarkStore(library.settings);
      expect(await store.loadHiatusDays(), kDefaultWipHiatusDays);
      await store.saveHiatusDays(30);
      expect(await store.loadHiatusDays(), 30);
      await store.saveHiatusDays(1);
      expect(await store.loadHiatusDays(), kMinWipHiatusDays);
      await store.saveHiatusDays(9999);
      expect(await store.loadHiatusDays(), kMaxWipHiatusDays);

      await store.setMark(
        7,
        WipMark(
          snoozedUntil: DateTime(2026, 7, 1),
          muted: true,
          possibleHiatus: true,
        ),
      );
      final Map<int, WipMark> loaded = await store.loadAll();
      expect(loaded[7]!.muted, isTrue);
      expect(loaded[7]!.possibleHiatus, isTrue);
      expect(loaded[7]!.snoozedUntil, DateTime(2026, 7, 1));

      await store.setMark(7, const WipMark());
      expect(await store.loadAll(), isEmpty);
    });

    test('damaged WIP values fall back safely', () async {
      await library.settings.write(kWipFlagsKey, 'broken');
      await library.settings.write(kWipHiatusDaysKey, 'abc');
      final WipMarkStore store = WipMarkStore(library.settings);
      expect(await store.loadAll(), isEmpty);
      expect(await store.loadHiatusDays(), kDefaultWipHiatusDays);
    });
  });
}

extension on BingoCard {
  BingoCard copyWithManualForTest(int index, bool manual) {
    final List<BingoSquare> next = <BingoSquare>[...squares];
    next[index] = next[index].copyWith(manual: manual);
    return BingoCard(next);
  }
}
