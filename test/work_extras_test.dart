/// Stage "AO3 extras": AO3's own numbers, and facts I add by hand.
///
/// No test here touches the network. The reader is a made-up function.
library;

import 'package:fic_tracker/core/ao3/extras/work_extras.dart';
import 'package:fic_tracker/core/ao3/extras/work_extras_service.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/parse/parsed.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  late TestLibrary library;
  late WorkExtrasStore store;

  const Work work =
      Work(id: 7, ao3Id: '1234567', title: 'A Study in Sea Glass');

  setUp(() async {
    library = await TestLibrary.open();
    store = WorkExtrasStore(library.settings);
  });

  tearDown(() async {
    await library.dispose();
  });

  group('the store', () {
    test('numbers come back as they went in', () async {
      expect(await store.statsFor(7), isNull);

      await store.saveStats(
        7,
        WorkExtras(
          kudos: 321,
          hits: 98765,
          bookmarks: 1204,
          comments: 42,
          collections: 3,
          chaptersPosted: 3,
          chaptersTotal: 10,
          lastUpdated: DateTime(2026, 3, 4),
          fetchedAt: DateTime(2026, 3, 5, 9, 30),
        ),
      );

      final WorkExtras? back = await store.statsFor(7);
      expect(back, isNotNull);
      expect(back!.kudos, 321);
      expect(back.hits, 98765);
      expect(back.bookmarks, 1204);
      expect(back.comments, 42);
      expect(back.collections, 3);
      expect(back.chapterLabel, '3/10');
      expect(back.lastUpdated, DateTime(2026, 3, 4));
      expect(back.fetchedAt, DateTime(2026, 3, 5, 9, 30));
      expect(back.isEmpty, isFalse);
    });

    test('a work with no numbers is empty, not zero', () async {
      await store.saveStats(7, const WorkExtras());
      final WorkExtras? back = await store.statsFor(7);
      expect(back!.isEmpty, isTrue);
      expect(back.kudos, isNull);
      expect(back.chapterLabel, '');
    });

    test('another work keeps its own numbers', () async {
      await store.saveStats(7, const WorkExtras(kudos: 5));
      await store.saveStats(8, const WorkExtras(kudos: 500));
      expect((await store.statsFor(7))!.kudos, 5);
      expect((await store.statsFor(8))!.kudos, 500);
    });

    test('my facts are added, replaced and removed', () async {
      expect(await store.factsFor(7), isEmpty);

      await store.setFact(7, 'Mood', 'Slow and quiet');
      await store.setFact(7, 'Re-read?', 'Yes');

      List<MyFact> facts = await store.factsFor(7);
      expect(facts, hasLength(2));
      expect(facts.first.label, 'Mood');
      expect(facts.first.value, 'Slow and quiet');

      // The same name in another case replaces the old value.
      await store.setFact(7, 'mood', 'Bright');
      facts = await store.factsFor(7);
      expect(facts, hasLength(2));
      expect(facts.first.value, 'Bright');

      // An empty value removes the fact.
      await store.setFact(7, 'Mood', '');
      facts = await store.factsFor(7);
      expect(facts, hasLength(1));
      expect(facts.single.label, 'Re-read?');
    });
  });

  group('the one-page read', () {
    test('the numbers from the page are kept for this work', () async {
      final List<String> asked = <String>[];
      final WorkExtrasService service = WorkExtrasService(
        readPage: (String ao3Id) async {
          asked.add(ao3Id);
          return const ParsedWorkDetails(
            title: 'A Study in Sea Glass',
            kudos: 321,
            hits: 98765,
            bookmarks: 1204,
            comments: 42,
            collections: 3,
            chaptersPosted: 3,
            chaptersTotal: 10,
          );
        },
        store: store,
      );

      final WorkExtras extras = await service.refresh(work);

      expect(asked, <String>['1234567']);
      expect(extras.kudos, 321);
      expect(extras.fetchedAt, isNotNull);
      expect((await store.statsFor(7))!.hits, 98765);
    });

    test('a work with no AO3 link is refused before any request', () async {
      bool asked = false;
      final WorkExtrasService service = WorkExtrasService(
        readPage: (String ao3Id) async {
          asked = true;
          return const ParsedWorkDetails(title: 'x');
        },
        store: store,
      );

      await expectLater(
        service.refresh(const Work(id: 9, title: 'Hand made')),
        throwsA(
          isA<WorkExtrasError>().having(
            (WorkExtrasError e) => e.message,
            'message',
            contains('no AO3 link'),
          ),
        ),
      );
      expect(asked, isFalse);
    });

    test('a work AO3 no longer shows is kept and gets a plain message',
        () async {
      final WorkExtrasService service = WorkExtrasService(
        readPage: (String ao3Id) async =>
            const ParsedWorkDetails(title: '', isDeleted: true),
        store: store,
      );

      await expectLater(
        service.refresh(work),
        throwsA(
          isA<WorkExtrasError>().having(
            (WorkExtrasError e) => e.message,
            'message',
            contains('stays in your library'),
          ),
        ),
      );
      expect(await store.statsFor(7), isNull);
    });

    test('"retry later" becomes a wait time in plain words', () async {
      expect(
        WorkExtrasService.retryMessage(
          const Ao3RateLimited(retryAfter: Duration(seconds: 30)),
        ),
        contains('30 seconds'),
      );
      expect(
        WorkExtrasService.retryMessage(
          const Ao3RateLimited(retryAfter: Duration(minutes: 2)),
        ),
        contains('2 minutes'),
      );
      expect(
        WorkExtrasService.retryMessage(const Ao3RateLimited()),
        contains('Try again later'),
      );
    });

    test('a rate-limited page keeps the old numbers', () async {
      await store.saveStats(7, const WorkExtras(kudos: 5));
      final WorkExtrasService service = WorkExtrasService(
        readPage: (String ao3Id) async =>
            throw const Ao3RateLimited(retryAfter: Duration(seconds: 10)),
        store: store,
      );

      await expectLater(
        service.refresh(work),
        throwsA(isA<WorkExtrasError>()),
      );
      expect((await store.statsFor(7))!.kudos, 5);
    });
  });
}
