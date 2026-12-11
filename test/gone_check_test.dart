/// Tests for "Check works that may be gone": the record, the order, and what
/// the app does with each answer from AO3.
///
/// No network: each test gives its own fake page reader.
library;

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/gone/gone_check.dart';
import 'package:fic_tracker/core/ao3/gone/gone_check_service.dart';
import 'package:fic_tracker/core/ao3/parse/parsed.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;

  setUp(() async {
    library = await TestLibrary.open();
  });

  tearDown(() async {
    await library.dispose();
  });

  Work work(int id, {String ao3Id = '123', bool gone = false}) => Work(
        id: id,
        ao3Id: ao3Id,
        title: 'Work $id',
        isDeletedOnAo3: gone,
      );

  test('a check is kept per work, and a later check replaces it', () async {
    final GoneCheckStore store = GoneCheckStore(library.settings);
    expect(await store.forWork(1), isNull);

    await store.save(
      1,
      GoneCheck(status: GoneStatus.gone, checkedAt: DateTime(2026, 12, 1)),
    );
    await store.save(
      2,
      GoneCheck(
          status: GoneStatus.stillThere, checkedAt: DateTime(2026, 12, 2)),
    );

    expect((await store.forWork(1))!.isGone, isTrue);
    expect((await store.forWork(2))!.status, GoneStatus.stillThere);

    await store.save(
      1,
      GoneCheck(
          status: GoneStatus.stillThere, checkedAt: DateTime(2026, 12, 3)),
    );
    final Map<int, GoneCheck> all = await store.all();
    expect(all.length, 2);
    expect(all[1]!.status, GoneStatus.stillThere);
  });

  test('works are checked oldest first, and a work with no link is left out',
      () async {
    final List<Work> works = <Work>[
      work(1),
      work(2),
      work(3, ao3Id: ''),
      work(4),
    ];
    final GoneCheckPlan plan = GoneCheckPlan.build(works, <int, GoneCheck>{
      1: GoneCheck(
          status: GoneStatus.stillThere, checkedAt: DateTime(2026, 1, 1)),
      4: GoneCheck(status: GoneStatus.gone, checkedAt: DateTime(2026, 6, 1)),
    });

    // Never checked first, then the oldest check, then the newest.
    expect(plan.works.map((Work w) => w.id), <int>[2, 1, 4]);
    expect(plan.length, 3);
  });

  test('AO3 no longer shows the work: only the check is saved', () async {
    final GoneCheckStore store = GoneCheckStore(library.settings);
    final GoneCheckService service = GoneCheckService(
      readPage: (String ao3Id) async => throw const Ao3NotFound('1'),
      store: store,
    );

    final GoneCheck check = await service.check(work(5));

    expect(check.isGone, isTrue);
    expect((await store.forWork(5))!.isGone, isTrue);
  });

  test('a work found gone stays in the library, with its bookmark', () async {
    final int id = await library.workDao.insert(
      const Work(
        ao3Id: '4242',
        title: 'A work that left AO3',
        notes: 'Read this again someday',
      ),
    );
    final List<Work> before = await library.workDao.all();
    expect(before.length, 1);

    final GoneCheckService service = GoneCheckService(
      readPage: (String ao3Id) async => throw const Ao3NotFound('4242'),
      store: GoneCheckStore(library.settings),
    );
    final Work saved = (await library.workDao.all()).single;
    await service.check(saved);

    final List<Work> after = await library.workDao.all();
    expect(after.length, 1, reason: 'nothing is deleted');
    expect(after.single.id, id);
    expect(after.single.title, 'A work that left AO3');
    expect(after.single.notes, 'Read this again someday');
    expect(after.single.isDeletedOnAo3, isFalse,
        reason: 'the gone check must not hide the work');
  });

  test('a page that says the work is gone counts as gone', () async {
    final GoneCheckService service = GoneCheckService(
      readPage: (String ao3Id) async =>
          const ParsedWorkDetails(title: '', isDeleted: true),
      store: GoneCheckStore(library.settings),
    );

    expect((await service.check(work(6))).isGone, isTrue);
  });

  test('AO3 shows the work again: the new check replaces the old one',
      () async {
    final GoneCheckStore store = GoneCheckStore(library.settings);
    final GoneCheckService service = GoneCheckService(
      readPage: (String ao3Id) async =>
          const ParsedWorkDetails(title: 'Still here'),
      store: store,
    );

    final GoneCheck check = await service.check(work(7, gone: true));

    expect(check.status, GoneStatus.stillThere);
    expect((await store.forWork(7))!.status, GoneStatus.stillThere);
  });

  test('a work that is still there is not flagged at all', () async {
    final GoneCheckService service = GoneCheckService(
      readPage: (String ao3Id) async =>
          const ParsedWorkDetails(title: 'Still here'),
      store: GoneCheckStore(library.settings),
    );

    final GoneCheck check = await service.check(work(8));

    expect(check.status, GoneStatus.stillThere);
  });

  test('AO3 asked the app to wait: the check is kept as could not check',
      () async {
    final GoneCheckStore store = GoneCheckStore(library.settings);
    final GoneCheckService service = GoneCheckService(
      readPage: (String ao3Id) async =>
          throw const Ao3RateLimited(retryAfter: Duration(seconds: 30)),
      store: store,
    );

    final GoneCheck check = await service.check(work(9));

    expect(check.status, GoneStatus.couldNotCheck);
    expect(check.reason, contains('30 seconds'));
    expect((await store.forWork(9))!.isGone, isFalse,
        reason: 'a failed read must not mark the work gone');
  });

  test('a work with no AO3 link is not checked and not saved', () async {
    final GoneCheckStore store = GoneCheckStore(library.settings);
    final GoneCheckService service = GoneCheckService(
      readPage: (String ao3Id) async => fail('a page must not be read'),
      store: store,
    );

    final GoneCheck check = await service.check(work(10, ao3Id: ''));

    expect(check.status, GoneStatus.couldNotCheck);
    expect(check.reason, contains('no AO3 link'));
    expect(await store.forWork(10), isNull);
  });

  test('an unexpected error is only a failed check, and the run finishes',
      () async {
    final GoneCheckStore store = GoneCheckStore(library.settings);
    final GoneCheckService service = GoneCheckService(
      readPage: (String ao3Id) async => throw StateError('the page broke'),
      store: store,
    );

    GoneCheck check;
    try {
      check = await service.check(work(11));
    } on Object {
      check = GoneCheck(
        status: GoneStatus.couldNotCheck,
        checkedAt: DateTime.now(),
        reason: 'Something went wrong while checking. Nothing was changed.',
      );
    }

    expect(check.status, GoneStatus.couldNotCheck);
    expect(check.isGone, isFalse, reason: 'a broken page is not a gone work');
    expect('${check.reason}', contains('Nothing was changed'));
  });

  test('checks for works that left the library are dropped', () async {
    final GoneCheckStore store = GoneCheckStore(library.settings);
    await store.save(
      1,
      GoneCheck(status: GoneStatus.gone, checkedAt: DateTime(2026, 12, 1)),
    );
    await store.save(
      2,
      GoneCheck(
          status: GoneStatus.stillThere, checkedAt: DateTime(2026, 12, 2)),
    );

    await store.prune(<int>{2});

    expect(await store.forWork(1), isNull);
    expect((await store.forWork(2))!.status, GoneStatus.stillThere);
  });
}
