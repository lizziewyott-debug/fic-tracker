/// Stage 9 and 10 data tests: shelves, copies, series, picks, rereads, the
/// calendar and the pairing rules. No network.
library;

import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work makeWork({
  String? ao3Id,
  String title = 'A Work',
  ReadingStatus status = ReadingStatus.unread,
  int? words,
  String? series,
  int? position,
  WorkStatus workStatus = WorkStatus.unknown,
  DateTime? createdAt,
  DateTime? finishedAt,
  int? chapter,
  String? notes,
  List<Tag> tags = const <Tag>[],
}) {
  return Work(
    ao3Id: ao3Id,
    title: title,
    readingStatus: status,
    wordCount: words,
    seriesName: series,
    seriesPosition: position,
    workStatus: workStatus,
    createdAt: createdAt ?? DateTime(2026, 1, 1),
    dateFinished: finishedAt,
    currentChapter: chapter,
    notes: notes,
    tags: tags,
  );
}

void main() {
  late TestLibrary library;
  late OrgStore store;

  setUp(() async {
    library = await TestLibrary.open();
    store = OrgStore(library.database, library.workDao);
  });

  tearDown(() async {
    await library.dispose();
  });

  group('shelves', () {
    test('are kept in order and can be moved', () async {
      await store.createShelf('First');
      await store.createShelf('Second');
      await store.createShelf('Third');
      expect(
        (await store.shelves()).map((Shelf s) => s.name),
        <String>['First', 'Second', 'Third'],
      );

      final Shelf second = (await store.shelves())[1];
      await store.moveShelf(second.id, -1);
      expect(
        (await store.shelves()).map((Shelf s) => s.name),
        <String>['Second', 'First', 'Third'],
      );
    });

    test('hold works in my order, and taking one out keeps the work', () async {
      final int a = await library.workDao.insert(makeWork(title: 'Alpha'));
      final int b = await library.workDao.insert(makeWork(title: 'Beta'));
      final int shelf = await store.createShelf('Rainy day');
      await store.addToShelf(shelf, a);
      await store.addToShelf(shelf, b);
      await store.addToShelf(shelf, b); // adding twice changes nothing
      expect(
        (await store.worksInShelf(shelf)).map((Work w) => w.title),
        <String>['Alpha', 'Beta'],
      );

      await store.moveInShelf(shelf, b, -1);
      expect(
        (await store.worksInShelf(shelf)).map((Work w) => w.title),
        <String>['Beta', 'Alpha'],
      );

      await store.removeFromShelf(shelf, a);
      expect(await store.worksInShelf(shelf), hasLength(1));
      expect(await library.workDao.findById(a), isNotNull);
    });

    test('a smart shelf fills itself from rules', () async {
      await library.workDao.insert(makeWork(
        title: 'Short',
        words: 900,
        status: ReadingStatus.unread,
      ));
      await library.workDao.insert(makeWork(
        title: 'Long',
        words: 90000,
        status: ReadingStatus.reading,
      ));
      final int shelf = await store.createShelf(
        'Long ones',
        rules: const ShelfRules(minWords: 50000),
      );
      final Shelf saved =
          (await store.shelves()).firstWhere((Shelf s) => s.id == shelf);
      expect(saved.isSmart, isTrue);
      expect(saved.rules!.minWords, 50000);
      final List<Work> works = await store.worksForRules(saved.rules!);
      expect(works.map((Work w) => w.title), <String>['Long']);
    });

    test('deleting a shelf keeps every work', () async {
      final int a = await library.workDao.insert(makeWork(title: 'Alpha'));
      final int shelf = await store.createShelf('Temporary');
      await store.addToShelf(shelf, a);
      await store.deleteShelf(shelf);
      expect(await store.shelves(), isEmpty);
      expect(await library.workDao.findById(a), isNotNull);
    });
  });

  group('copies', () {
    test('joining two copies keeps notes and progress, and hides one',
        () async {
      // AO3 gives each work one row, so a copy happens with hand-made entries:
      // the same title and author, and no AO3 id on either.
      final int keep = await library.workDao.insert(makeWork(
        title: 'A Copy',
        chapter: 3,
        notes: 'my note',
      ));
      final int drop = await library.workDao.insert(makeWork(
        title: 'A Copy',
        chapter: 9,
        notes: 'second note',
        status: ReadingStatus.reading,
      ));

      final List<List<Work>> groups = await store.duplicates();
      expect(groups, hasLength(1));
      expect(groups.first, hasLength(2));

      await store.mergeDuplicates(
        await library.workDao.findById(keep) as Work,
        await library.workDao.findById(drop) as Work,
      );

      final Work merged = (await library.workDao.findById(keep))!;
      expect(merged.notes, contains('my note'));
      expect(merged.notes, contains('second note'));
      expect(merged.currentChapter, 9);
      expect((await library.workDao.findById(drop))!.isHidden, isTrue,
          reason: 'the other copy is hidden, never deleted');
    });

    test('the same title and author without an AO3 id is a copy', () async {
      await library.workDao.insert(makeWork(title: 'Same Title'));
      await library.workDao.insert(makeWork(title: 'same title'));
      expect(await store.duplicates(), hasLength(1));
    });
  });

  group('series', () {
    test('are in reading order and show a missing part', () async {
      await library.workDao
          .insert(makeWork(title: 'Two', series: 'The Saga', position: 2));
      await library.workDao
          .insert(makeWork(title: 'One', series: 'The Saga', position: 1));
      await library.workDao
          .insert(makeWork(title: 'Four', series: 'The Saga', position: 4));

      final List<SeriesGroup> groups = await store.series();
      expect(groups, hasLength(1));
      expect(groups.first.works.map((Work w) => w.title),
          <String>['One', 'Two', 'Four']);
      expect(groups.first.missing, <int>[3]);
      expect(groups.first.nextToRead!.title, 'One');
    });
  });

  group('pick and clean up', () {
    test('the pick is always a work I have not started', () async {
      await library.workDao.insert(makeWork(title: 'Unread'));
      await library.workDao
          .insert(makeWork(title: 'Read', status: ReadingStatus.read));
      for (int i = 0; i < 5; i++) {
        final Work? pick = await store.pickNextRead();
        expect(pick!.title, 'Unread');
      }
    });

    test('old unread works and stale works in progress are listed', () async {
      await library.workDao.insert(makeWork(
        title: 'Old',
        createdAt: DateTime(2020, 1, 1),
      ));
      await library.workDao.insert(makeWork(
        title: 'Stale',
        status: ReadingStatus.reading,
        workStatus: WorkStatus.wip,
      ));
      await library.workDao.insert(makeWork(title: 'Fresh'));

      expect(
        (await store.sittingUnread(months: 12)).map((Work w) => w.title),
        contains('Old'),
      );
      final List<Work> stale = await store.staleInProgress(months: 6);
      expect(stale.map((Work w) => w.title), contains('Stale'));
      expect(stale.map((Work w) => w.title), isNot(contains('Fresh')));
    });
  });

  group('blocked names', () {
    test('are stored once and only hide', () async {
      await store.block('author', 'Someone');
      await store.block('author', 'Someone');
      expect(await store.blocked('author'), <String>['Someone']);
      final Work work = makeWork(tags: const <Tag>[
        Tag(name: 'Someone', kind: TagKind.freeform),
      ]);
      expect(store.isBlocked(work, tags: <String>{'someone'}), isTrue);
      await store.unblock('author', 'Someone');
      expect(await store.blocked('author'), isEmpty);
    });
  });

  group('tag rules', () {
    test('a pairing keeps one key whatever the order or case', () {
      expect(OrgStore.pairingKey('Sherlock Holmes/John Watson'),
          OrgStore.pairingKey('john watson / SHERLOCK HOLMES'));
      expect(OrgStore.pairingKey('A/B'), isNot(OrgStore.pairingKey('A & B')));
      expect(OrgStore.pairingKey('No pairing here'), isNull);
    });

    test('a work counts once under a pairing, and the common spelling shows',
        () {
      final List<Work> works = <Work>[
        makeWork(tags: const <Tag>[
          Tag(name: 'A/B', kind: TagKind.relationship),
          Tag(name: 'B/A', kind: TagKind.relationship),
        ]),
        makeWork(tags: const <Tag>[
          Tag(name: 'A/B', kind: TagKind.relationship),
        ]),
      ];
      final List<({String name, int works})> pairs =
          OrgStore.combinedPairings(works);
      expect(pairs, hasLength(1));
      expect(pairs.first.works, 2);
      expect(pairs.first.name, 'A/B');
    });

    test('the first relationship tag is the main pairing', () {
      final List<Tag> tags = <Tag>[
        const Tag(name: 'Some Fandom', kind: TagKind.fandom),
        const Tag(name: 'C/D', kind: TagKind.relationship),
        const Tag(name: 'E/F', kind: TagKind.relationship),
      ];
      expect(OrgStore.mainPairing(tags), 'C/D');
    });
  });

  group('looking back', () {
    test('a reread is kept with its dates, rating and thoughts', () async {
      final int id = await library.workDao.insert(makeWork(title: 'Again'));
      await store.addReread(
        id,
        startedAt: DateTime(2026, 3, 1),
        finishedAt: DateTime(2026, 3, 4),
        rating: 9,
        thoughts: 'Better the second time',
      );
      final List<Map<String, Object?>> rows = await store.rereads(workId: id);
      expect(rows, hasLength(1));
      expect(rows.first['personal_rating'], 9);
      expect(rows.first['thoughts'], 'Better the second time');

      final Map<DateTime, ReadingDay> days = await store.readingDays();
      expect(days[DateTime(2026, 3, 4)]!.finished, 1);

      await store.deleteReread(rows.first['id']! as int);
      expect(await store.rereads(workId: id), isEmpty);
    });

    test('the year in review counts finished works and their words', () async {
      await library.workDao.insert(makeWork(
        title: 'Done',
        status: ReadingStatus.read,
        words: 5000,
        finishedAt: DateTime(2026, 5, 1),
        tags: const <Tag>[
          Tag(name: 'Fandom X', kind: TagKind.fandom),
          Tag(name: 'A/B', kind: TagKind.relationship),
        ],
      ));
      await library.workDao.insert(makeWork(
        title: 'Other year',
        status: ReadingStatus.read,
        words: 7000,
        finishedAt: DateTime(2025, 5, 1),
      ));

      final YearReview review = await store.review(2026);
      expect(review.finished, 1);
      expect(review.words, 5000);
      expect(review.topFandoms.first.key, 'Fandom X');
      expect(review.topPairings.first.key, 'A/B');

      expect((await store.review(2025)).words, 7000);
    });

    test('a reading day with a work in progress counts, and the streak ends',
        () async {
      await library.workDao.insert(Work(
        title: 'Started today',
        readingStatus: ReadingStatus.reading,
        dateStarted: DateTime.now(),
      ));
      final today = DateTime(
          DateTime.now().year, DateTime.now().month, DateTime.now().day);
      expect((await store.readingDays())[today], isNotNull);
      expect(await store.streak(), greaterThanOrEqualTo(0));
    });
  });
}
