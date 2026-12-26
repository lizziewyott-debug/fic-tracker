/// Page-limited bookmark imports: stopping, resuming by bookmark ID, page
/// shifts, challenge pages, and separate positions for each source.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/saved_pages/saved_pages_import.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/page_import_position.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_report.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_test.dart'
    show FakeSessionStore, FakeSource, bookmarkListPage, workPage;
import 'test_support.dart';

const String _user = 'made_up_reader';

String _item({
  required String id,
  String? bookmarkId,
  String title = 'A Made-up Work',
  String date = '2026-03-04',
  String? note,
  List<String> bookmarkTags = const <String>[],
  bool isPrivate = false,
  bool isRec = false,
}) {
  final String bid = bookmarkId ?? id;
  final String tags = bookmarkTags
      .map((String tag) => '<li><a class="tag">$tag</a></li>')
      .join();
  return '''
<li class="bookmark blurb group${isPrivate ? ' private' : ''}" id="bookmark_$bid">
  <div class="header">
    <h4 class="heading"><a href="/works/$id">$title</a> by
      <a rel="author" href="/users/tester">tester</a></h4>
    <h5 class="fandoms"><a class="tag">Some Fandom</a></h5>
    <ul class="tags commas"><li class="freeform"><a class="tag">Fluff</a></li></ul>
    <dl class="stats">
      <dd class="words">1,234</dd>
      <dd class="chapters">1/1</dd>
      <dd class="status">Complete Work</dd>
    </dl>
  </div>
  <div class="user module">
    <p class="status">${isPrivate ? 'Private Bookmark' : ''}${isRec ? ' Rec' : ''}</p>
    <p class="datetime">$date</p>
    <ul class="tags commas">$tags</ul>
    ${note == null ? '' : '<blockquote class="userstuff"><p>$note</p></blockquote>'}
  </div>
</li>''';
}

/// Pages of two made-up bookmarks each, newest first, plus work pages.
Map<String, String> _pages(
  List<List<String>> ids, {
  String user = _user,
}) {
  final Map<String, String> pages = <String, String>{};
  final int total = ids.length;
  for (int page = 1; page <= total; page++) {
    final List<String> items = <String>[
      for (final String id in ids[page - 1]) _item(id: id),
    ];
    pages[Ao3Urls.bookmarkPage(user, page).toString()] =
        bookmarkListPage(items, page: page, totalPages: total);
  }
  for (final List<String> page in ids) {
    for (final String id in page) {
      pages[Ao3Urls.workPage(id).toString()] = workPage(id: id);
    }
  }
  return pages;
}

List<List<String>> _list(int from, int count) {
  final List<List<String>> pages = <List<String>>[];
  int next = from;
  while (next < from + count) {
    pages.add(<String>['$next', '${next + 1}']);
    next += 2;
  }
  return pages;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late FakeSource source;
  late FakeSessionStore session;
  late SyncService service;

  Future<void> open(Map<String, String> pages, {int amount = 2}) async {
    library = await TestLibrary.open();
    source = FakeSource(pages);
    session = FakeSessionStore(
      session: const Ao3Session(cookie: 'session=abc', username: _user),
    );
    service = SyncService(
      source: source,
      sessionStore: session,
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      retryDelays: const <Duration>[Duration.zero, Duration.zero],
    );
    await service.saveSettings(SyncSettings(pagesPerImport: amount));
  }

  tearDown(() async {
    await library.dispose();
  });

  test(
      'stops after the amount, saves the bookmark position and resumes with '
      'no duplicates or gaps', () async {
    await open(_pages(_list(100, 12)), amount: 3);

    final SyncOutcome first = await service.importNextPages();
    expect(first.error, isNull, reason: first.error);
    expect(await library.workDao.all(), hasLength(6));
    expect(first.message, contains('Pages 1 to 3 of 6 imported.'));
    expect(first.message, contains('3 pages left.'));
    expect(first.message, contains('6 bookmarks in your library.'));

    final ImportPosition saved =
        (await ImportPositionStore(library.settings).load('own'))!;
    expect(saved.lastPage, 3);
    expect(saved.lastBookmarkId, '105');
    expect(saved.lastBookmarkDate, DateTime(2026, 3, 4));
    expect(saved.totalPages, 6);
    final Map<String, dynamic> stored = jsonDecode(
      (await library.settings.read(ImportPositionStore.keyFor('own')))!,
    ) as Map<String, dynamic>;
    expect(stored['sortOrder'], kImportSortOrder);
    expect(saved.runDate, isNotNull);
    expect(saved.finished, isFalse);

    // The request uses the one fixed sort order.
    final Uri asked = source.requested.firstWhere(
      (Uri uri) => uri.path.contains('/bookmarks'),
    );
    expect(asked.queryParameters['sort_column'], isNull);
    expect(
      asked.queryParameters['bookmark_search[sort_column]'],
      kImportSortColumn,
    );
    expect(
      asked.queryParameters['bookmark_search[sort_direction]'],
      kImportSortDirection,
    );

    // Resume: overlap page 2, skip known bookmark IDs, import pages 4 to 6.
    await service.saveSettings(const SyncSettings(pagesPerImport: 5));
    final SyncOutcome second = await service.importAllRemaining();
    expect(second.error, isNull, reason: second.error);
    expect(second.message, contains('Import finished.'));
    final List<Work> all = await library.workDao.all();
    expect(all, hasLength(12));
    expect(all.map((Work w) => w.ao3Id).toSet(), hasLength(12));
    expect(all.every((Work w) => !w.isDeletedOnAo3), isTrue);
    expect(all.every((Work w) => !w.isHidden), isTrue);
  });

  test('a closed app keeps the position and a new service carries on',
      () async {
    await open(_pages(_list(200, 8)), amount: 2);
    await service.importNextPages();
    expect(await library.workDao.all(), hasLength(4));

    // Simulate a reopen with fresh in-memory state over the same database.
    final SyncService reopened = SyncService(
      source: source,
      sessionStore: session,
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      retryDelays: const <Duration>[Duration.zero, Duration.zero],
    );
    await reopened.loadSettings();
    expect(reopened.hasPendingImport, isTrue);
    expect(reopened.importPosition!.lastPage, 2);
    final SyncOutcome rest = await reopened.importNextPages();
    expect(rest.error, isNull, reason: rest.error);
    final SyncOutcome rest2 = await reopened.importNextPages();
    expect(rest2.error, isNull, reason: rest2.error);
    expect(await library.workDao.all(), hasLength(8));
  });

  test(
      'a challenge page in the middle stops early, saves the position and '
      'never flags a fic', () async {
    final Map<String, String> pages = _pages(_list(300, 12));
    final String challenge =
        File('test/samples/ao3/challenge.html').readAsStringSync();
    pages[Ao3Urls.bookmarkPage(_user, 3).toString()] = challenge;
    await open(pages, amount: 5);

    final SyncOutcome first = await service.importNextPages();
    expect(first.error, contains('browser check'));
    expect(await library.workDao.all(), hasLength(4));
    final ImportPosition saved =
        (await ImportPositionStore(library.settings).load('own'))!;
    expect(saved.lastPage, 2);
    expect(saved.lastBookmarkId, '303');
    expect((await library.workDao.all()).every((Work w) => !w.isDeletedOnAo3),
        isTrue);

    // The check is gone: the next run picks up at page 2 (page 3 again).
    pages[Ao3Urls.bookmarkPage(_user, 3).toString()] = bookmarkListPage(
        <String>[_item(id: '304'), _item(id: '305')],
        page: 3, totalPages: 6);
    final SyncOutcome second = await service.importNextPages();
    expect(second.error, isNull, reason: second.error);
    final List<Work> all = await library.workDao.all();
    expect(all, hasLength(12));
    expect(all.map((Work w) => w.ao3Id).toSet(), hasLength(12));
    expect(second.message, contains('Import finished.'));
  });

  test(
      'new bookmarks added between runs shift pages, and the top check '
      'counts toward the amount', () async {
    await open(_pages(_list(400, 8)), amount: 2);
    await service.importNextPages();
    expect(await library.workDao.all(), hasLength(4));

    // Two new bookmarks at the top push every older page down by one.
    final List<List<String>> shifted = <List<String>>[
      <String>['490', '491'],
      ..._list(400, 8),
    ];
    final Map<String, String> pages = _pages(shifted);
    pages[Ao3Urls.workPage('490').toString()] = workPage(id: '490');
    pages[Ao3Urls.workPage('491').toString()] = workPage(id: '491');
    source.pages
      ..clear()
      ..addAll(pages);

    final SyncOutcome second = await service.importNextPages();
    expect(second.error, isNull, reason: second.error);
    final ImportPosition afterSecond =
        (await ImportPositionStore(library.settings).load('own'))!;
    // One page went to the new top bookmarks, one page to the next list page.
    expect(afterSecond.lastPage, 4);
    expect(afterSecond.topPending, isFalse);
    expect(await library.workDao.all(), hasLength(8));

    final SyncOutcome third = await service.importAllRemaining();
    expect(third.error, isNull, reason: third.error);
    expect(third.message, contains('Import finished.'));
    final List<Work> all = await library.workDao.all();
    expect(all, hasLength(10));
    expect(all.map((Work w) => w.ao3Id).toSet(), hasLength(10));
  });

  test('a top check that runs out of pages is remembered and finished first',
      () async {
    await open(_pages(_list(500, 4)), amount: 1);
    await service.importNextPages();
    expect(await library.workDao.all(), hasLength(2));

    // Four new bookmarks take two full pages at two bookmarks per page.
    final List<List<String>> shifted = <List<String>>[
      <String>['590', '591'],
      <String>['592', '593'],
      ..._list(500, 4),
    ];
    source.pages
      ..clear()
      ..addAll(_pages(shifted));

    final SyncOutcome second = await service.importNextPages();
    expect(second.error, isNull, reason: second.error);
    final ImportPosition pending =
        (await ImportPositionStore(library.settings).load('own'))!;
    expect(pending.topPending, isTrue);
    expect(pending.topSeenIds, containsAll(<String>['590', '591']));
    expect(pending.lastBookmarkId, '501');

    final SyncOutcome third = await service.importNextPages();
    expect(third.error, isNull, reason: third.error);
    final ImportPosition stillTop =
        (await ImportPositionStore(library.settings).load('own'))!;
    expect(stillTop.topPending, isTrue);
    expect(
        stillTop.topSeenIds, containsAll(<String>['590', '591', '592', '593']));
    expect(stillTop.lastBookmarkId, '501');
    expect(await library.workDao.all(), hasLength(6));

    // The top check finishes first, then the remaining page is imported.
    final SyncOutcome fourth = await service.importAllRemaining();
    expect(fourth.error, isNull, reason: fourth.error);
    final ImportPosition afterTop =
        (await ImportPositionStore(library.settings).load('own'))!;
    expect(afterTop.topPending, isFalse);
    expect(afterTop.finished, isTrue);
    expect(await library.workDao.all(), hasLength(8));
  });

  test('removed bookmarks are told, the app steps back and keeps everything',
      () async {
    await open(_pages(_list(600, 10)), amount: 2);
    await service.importNextPages();
    expect(await library.workDao.all(), hasLength(4));

    // Remove the two newest bookmarks: pages shift up and the list shrinks.
    final List<List<String>> shifted = _list(600, 10).skip(1).toList();
    source.pages
      ..clear()
      ..addAll(_pages(shifted));

    final SyncOutcome next = await service.importNextPages();
    expect(next.error, isNull, reason: next.error);
    expect(next.message, contains('stepped back'));
    final List<Work> all = await library.workDao.all();
    expect(all.map((Work w) => w.ao3Id).toSet(), hasLength(8));
    expect(all.every((Work w) => !w.isDeletedOnAo3), isTrue);

    final SyncOutcome rest = await service.importAllRemaining();
    expect(rest.error, isNull, reason: rest.error);
    final List<Work> done = await library.workDao.all();
    expect(done.map((Work w) => w.ao3Id).toSet(), hasLength(10));
    // The removed bookmarks still exist in the library after the full pass.
    expect(done.any((Work w) => w.ao3Id == '600'), isTrue);
    expect(done.any((Work w) => w.ao3Id == '601'), isTrue);
  });

  test('amount larger than what remains imports the rest and finishes',
      () async {
    await open(_pages(_list(700, 6)), amount: 10);
    final SyncOutcome outcome = await service.importNextPages();
    expect(outcome.error, isNull, reason: outcome.error);
    expect(outcome.message, contains('Import finished.'));
    final ImportPosition pos =
        (await ImportPositionStore(library.settings).load('own'))!;
    expect(pos.finished, isTrue);
    expect(pos.pagesLeft, 0);
    expect(await library.workDao.all(), hasLength(6));
  });

  test('changing the amount between runs keeps the place', () async {
    await open(_pages(_list(800, 8)), amount: 1);
    await service.importNextPages();
    expect(await library.workDao.all(), hasLength(2));

    await service.saveSettings(const SyncSettings(pagesPerImport: 3));
    final SyncOutcome second = await service.importNextPages();
    expect(second.error, isNull, reason: second.error);
    final ImportPosition pos =
        (await ImportPositionStore(library.settings).load('own'))!;
    expect(pos.lastPage, 4);
    expect(await library.workDao.all(), hasLength(8));
    expect(pos.lastBookmarkId, '807');
  });

  test(
      'jump to a page skips earlier pages, and start over fills them in '
      'without deleting anything', () async {
    await open(_pages(_list(900, 8)), amount: 1);
    final SyncOutcome jumped = await service.jumpImportToPage(3);
    expect(jumped.error, isNull, reason: jumped.error);
    expect(await library.workDao.all(), hasLength(2));
    final ImportPosition pos =
        (await ImportPositionStore(library.settings).load('own'))!;
    expect(pos.completePass, isFalse);
    expect(pos.lastPage, 3);

    final SyncOutcome finish = await service.importAllRemaining();
    expect(finish.error, isNull, reason: finish.error);
    expect(finish.message, contains('Import finished'));
    expect(finish.message, contains('skipped'));

    final int before = (await library.workDao.all()).length;
    final SyncOutcome over = await service.startImportOver();
    expect(over.error, isNull, reason: over.error);
    final List<Work> all = await library.workDao.all();
    expect(all, hasLength(8));
    expect(all.length, greaterThanOrEqualTo(before));
    expect(all.map((Work w) => w.ao3Id).toSet(), hasLength(8));
    expect(all.every((Work w) => !w.isDeletedOnAo3), isTrue);
  });

  test('duplicates are skipped and private bookmarks, tags and notes are kept',
      () async {
    final Map<String, String> pages = <String, String>{
      Ao3Urls.bookmarkPage(_user, 1).toString(): bookmarkListPage(<String>[
        _item(
          id: '1001',
          bookmarkId: '501',
          isPrivate: true,
          isRec: true,
          bookmarkTags: <String>['comfort read'],
          note: 'My private note',
        ),
        _item(id: '1002', bookmarkId: '502', title: 'Second'),
      ], page: 1, totalPages: 2),
      Ao3Urls.bookmarkPage(_user, 2).toString(): bookmarkListPage(<String>[
        // Same AO3 bookmark again, as a repeated item.
        _item(
          id: '1001',
          bookmarkId: '501',
          isPrivate: true,
          bookmarkTags: <String>['comfort read'],
          note: 'My private note',
        ),
        _item(id: '1003', bookmarkId: '503', title: 'Third'),
      ], page: 2, totalPages: 2),
      Ao3Urls.workPage('1001').toString(): workPage(id: '1001'),
      Ao3Urls.workPage('1002').toString(): workPage(id: '1002'),
      Ao3Urls.workPage('1003').toString(): workPage(id: '1003'),
    };
    await open(pages, amount: 2);
    final SyncOutcome outcome = await service.importAllRemaining();
    expect(outcome.error, isNull, reason: outcome.error);
    final List<Work> all = await library.workDao.all();
    expect(all, hasLength(3));
    final Work first = all.firstWhere((Work w) => w.ao3Id == '1001');
    expect(first.bookmarkPrivate, isTrue);
    expect(first.bookmarkRec, isTrue);
    expect(first.bookmarkNotes, 'My private note');
    expect(first.bookmarkTags.map((dynamic t) => t.name),
        contains('comfort read'));
    expect(outcome.worksSkipped, greaterThan(0));
  });

  test('each source keeps its own saved position', () async {
    final Map<String, String> pages = _pages(_list(1100, 4))
      ..addAll(_pages(_list(1200, 4), user: 'other_reader'))
      ..addAll(_pages(_list(1300, 4), user: 'pseud_reader'));
    await open(pages, amount: 1);
    await service.importNextPages();
    final SyncOutcome other =
        await service.importPublicBookmarks('other_reader');
    expect(other.error, isNull, reason: other.error);
    // The pseud list is addressed under the pseud path.
    final Map<String, String> pseudPages = <String, String>{
      for (int p = 1; p <= 2; p++)
        Ao3Urls.bookmarkPage('pseud_reader', p, pseud: 'pseud_reader')
            .toString(): bookmarkListPage(
          <String>[
            _item(id: '${1300 + (p - 1) * 2}'),
            _item(id: '${1301 + (p - 1) * 2}'),
          ],
          page: p,
          totalPages: 2,
        ),
      for (final String id in <String>['1300', '1301', '1302', '1303'])
        Ao3Urls.workPage(id).toString(): workPage(id: id),
    };
    source.pages.addAll(pseudPages);
    final SyncOutcome savedPseud = await service
        .importPublicBookmarks('pseud_reader', pseud: 'pseud_reader');
    expect(savedPseud.error, isNull, reason: savedPseud.error);

    final Map<String, ImportPosition> positions = <String, ImportPosition>{
      for (final ImportPosition p
          in await ImportPositionStore(library.settings).loadAll())
        p.sourceKey: p,
    };
    expect(positions.keys, contains('own'));
    expect(positions.keys, contains('user:other_reader'));
    expect(positions.keys, contains('pseud:pseud_reader/pseud_reader'));
    expect(positions['own']!.lastPage, 1);
    expect(positions['user:other_reader']!.lastPage, 1);
    expect(positions['pseud:pseud_reader/pseud_reader']!.lastPage, 1);
    expect(positions['own']!.lastBookmarkId, '1101');
    expect(positions['user:other_reader']!.lastBookmarkId, '1201');
  });

  test(
      'a position that cannot be checked against the library starts safely '
      'from page 1', () async {
    await open(_pages(_list(1400, 4)), amount: 2);
    // A position restored from another backup may name a bookmark this library
    // does not hold.
    await library.settings.write(
      ImportPositionStore.keyFor('own'),
      '{"sourceKey":"own","lastBookmarkId":"999999","lastPage":2,'
      '"totalPages":4,"sortOrder":"$kImportSortOrder",'
      '"runDate":"2026-03-04T00:00:00.000Z"}',
    );
    expect(
      (await ImportPositionStore(library.settings).load('own'))!.lastBookmarkId,
      '999999',
    );

    final SyncOutcome outcome = await service.importNextPages();
    expect(outcome.error, isNull, reason: outcome.error);
    expect(outcome.message, contains('started again from page 1'));
    expect(await library.workDao.all(), hasLength(4));
  });

  test('the sync report and import health keep the position and skipped count',
      () async {
    await open(_pages(_list(1500, 8)), amount: 1);
    await service.importNextPages();
    await service.importNextPages();
    final SyncReport? report = await SyncReportStore(library.settings).latest();
    expect(report, isNotNull);
    expect(report!.worksSkipped, greaterThan(0));
    expect(report.health.positionText, contains('Pages'));
    expect(report.health.positionText, contains('bookmarks in your library'));
    expect(report.health.toDiagnosticText(), contains('Import position:'));
    expect(report.health.toDiagnosticText(), isNot(contains(_user)));

    final List<SyncRunRecord> runs =
        await SyncDao(library.database).recentRuns();
    expect(runs.first.worksSkipped, greaterThan(0));
    expect(runs.first.finishedAt, isNotNull);
    expect(runs.first.pagesRead, greaterThan(0));
  });

  test('saved pages honor Pages per import and keep their own position',
      () async {
    await open(<String, String>{}, amount: 2);
    final List<List<String>> list = _list(1700, 6);
    final SavedPagesPlan plan =
        const SavedPagesImporter().inspect(<SavedPageInput>[
      for (int p = 1; p <= list.length; p++)
        SavedPageInput(
          name: 'bookmarks page $p.html',
          html: bookmarkListPage(
            <String>[for (final String id in list[p - 1]) _item(id: id)],
            page: p,
            totalPages: list.length,
          ),
          sourceUrl: Ao3Urls.bookmarkPage(_user, p).toString(),
        ),
    ]);
    expect(plan.accepted, hasLength(3));
    final SyncOutcome first = await service.importSavedPages(plan);
    expect(first.error, isNull, reason: first.error);
    expect(await library.workDao.all(), hasLength(4));
    final List<ImportPosition> positions =
        await ImportPositionStore(library.settings).loadAll();
    final ImportPosition saved = positions
        .firstWhere((ImportPosition p) => p.sourceKey.startsWith('saved:'));
    expect(saved.lastPage, 2);
    expect(saved.finished, isFalse);
    expect(positions.any((ImportPosition p) => p.sourceKey == 'own'), isFalse);

    final SyncOutcome second = await service.importSavedPages(plan);
    expect(second.error, isNull, reason: second.error);
    expect(second.message, contains('Import finished.'));
    expect(await library.workDao.all(), hasLength(6));
    final ImportPosition done =
        (await ImportPositionStore(library.settings).loadAll())
            .firstWhere((ImportPosition p) => p.sourceKey.startsWith('saved:'));
    expect(done.finished, isTrue);
  });

  test('positions are local: sync files leave them out, backups keep settings',
      () async {
    expect(
        SyncFile.isSharedSetting(ImportPositionStore.keyFor('own')), isFalse);
    expect(SyncFile.isSharedSetting('import.position.user:someone'), isFalse);
    await open(_pages(_list(1600, 4)), amount: 1);
    await service.importNextPages();
    expect(
      await library.settings.read(ImportPositionStore.keyFor('own')),
      isNotNull,
    );
  });
}
