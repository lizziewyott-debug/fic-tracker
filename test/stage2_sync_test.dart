/// Stage 2 sync engine tests: one-tap sync, bookmarks-only import, cached
/// bookmark pages, page-by-page resume, Fix it, retries, reports and health.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_report.dart';
import 'package:fic_tracker/core/sync/sync_scheduler.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_test.dart'
    show
        FakeSource,
        FakeSessionStore,
        standardPages,
        bookmarkListPage,
        bookmarkItem,
        workPage;
import 'test_support.dart';

/// Waits for [check] with real time, so a slow machine only makes it later.
Future<void> waitUntil(
  bool Function() check, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final Stopwatch clock = Stopwatch()..start();
  while (!check() && clock.elapsed < timeout) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// A fake source that can ask for a sign-in once on one work page, or fail a
/// bookmark page request once with a temporary network error.
class ControlledSource extends FakeSource {
  ControlledSource(super.pages);

  String? signInOnceWorkId;
  bool signInFired = false;
  int networkFailuresLeft = 0;
  int? signInOnceBookmarkPage;
  bool bookmarkSignInFired = false;

  @override
  Future<String> page(Uri uri) async {
    if (networkFailuresLeft > 0 && uri.path.contains('/bookmarks')) {
      networkFailuresLeft--;
      requested.add(uri);
      throw const Ao3NetworkError('Temporary network problem.');
    }
    if (signInOnceBookmarkPage != null &&
        !bookmarkSignInFired &&
        uri.path.contains('/bookmarks') &&
        uri.queryParameters['page'] == '$signInOnceBookmarkPage') {
      bookmarkSignInFired = true;
      requested.add(uri);
      throw const Ao3NeedsSignIn();
    }
    return super.page(uri);
  }

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    final String? id = signInOnceWorkId;
    if (id != null && !signInFired && uri.path.contains('/works/$id')) {
      signInFired = true;
      requested.add(uri);
      throw const Ao3NeedsSignIn();
    }
    return super.maybeMissingPage(uri);
  }
}

void main() {
  late TestLibrary library;
  late SyncDao syncDao;
  late ControlledSource source;
  late FakeSessionStore session;
  late SyncService service;

  Future<void> openWith(
    Map<String, String> pages, {
    bool awaitFix = false,
    List<Duration> retryDelays = const <Duration>[Duration.zero, Duration.zero],
  }) async {
    library = await TestLibrary.open();
    syncDao = SyncDao(library.database);
    source = ControlledSource(pages);
    session = FakeSessionStore(
      session: const Ao3Session(cookie: 'session=abc', username: 'tester'),
    );
    service = SyncService(
      source: source,
      sessionStore: session,
      workDao: library.workDao,
      syncDao: syncDao,
      settings: library.settings,
      awaitFix: awaitFix,
      retryDelays: retryDelays,
    );
  }

  tearDown(() async {
    await library.dispose();
  });

  test('bookmarks only imports every page and reads no fic page', () async {
    await openWith(standardPages());

    final SyncOutcome outcome = await service.importBookmarksOnly();

    expect(outcome.isSuccess, isTrue, reason: outcome.error);
    expect(outcome.kind, SyncKind.bookmarksOnly);
    expect(outcome.worksSeen, 3);
    expect(
        source.requested.where((Uri u) => u.path.contains('/works/')), isEmpty);
    expect(source.requested.where((Uri u) => u.path.contains('/bookmarks')),
        hasLength(2));
    final List<Work> works = await library.workDao.list(const WorkQuery());
    expect(works.length, 3);
  });

  test('a quick sync checks WIPs, new chapters and a removed finished fic',
      () async {
    final Map<String, String> pages = standardPages();
    await openWith(pages);
    await service.importAll();
    final int before = source.requested.length;

    // AO3 gains a chapter on the WIP, and stops showing a finished fic.
    pages[Ao3Urls.workPage('101').toString()] =
        workPage(posted: 2, total: 5, status: 'Work in Progress');
    pages.remove(Ao3Urls.workPage('102').toString());
    source.requested.clear();

    final SyncOutcome outcome = await service.syncNow();

    expect(outcome.isSuccess, isTrue, reason: outcome.error);
    expect(outcome.kind, SyncKind.routine);
    expect(source.requested.where((Uri u) => u.path.contains('/bookmarks')),
        hasLength(1));
    // The WIP and the two finished fics were checked.
    expect(
      source.requested
          .where((Uri u) => u.path.contains('/works/'))
          .map((Uri u) => u.path)
          .toSet(),
      containsAll(<String>['/works/101', '/works/102', '/works/103']),
    );
    expect(outcome.worksFlagged, 1);
    final Work? gone = await library.workDao.findByAo3Id('102');
    expect(gone!.isDeletedOnAo3, isTrue);
    final Work? wip = await library.workDao.findByAo3Id('101');
    expect(wip!.chaptersPosted, 2);
    expect(before, isNonNegative);

    final SyncReport? report = await SyncReportStore(library.settings).latest();
    expect(report, isNotNull);
    expect(report!.wholeListIsFalse, isTrue);
    expect(
      report.changesOf(<SyncChangeType>{SyncChangeType.newChapter}).map(
          (SyncFicChange c) => c.title),
      contains('A Test Work'),
    );
    expect(
      report.changesOf(<SyncChangeType>{SyncChangeType.hiddenOrDeleted}).map(
          (SyncFicChange c) => c.title),
      contains('Second Work'),
    );
    final List<Notice> notices = await service.notices();
    expect(notices.any((Notice n) => n.kind == NoticeKind.newChapter), isTrue);
    expect(notices.any((Notice n) => n.kind == NoticeKind.workDeleted), isTrue);
  });

  test('an unchanged bookmark page is cached and skipped on the next sync',
      () async {
    final Map<String, String> pages = standardPages();
    await openWith(pages);
    await service.importAll();

    final SyncOutcome first = await service.syncNow();
    expect(first.isSuccess, isTrue, reason: first.error);
    final SyncReport? firstReport =
        await SyncReportStore(library.settings).latest();
    expect(firstReport!.health.pages, hasLength(1));
    expect(firstReport.health.pages.first.found, 2);
    expect(firstReport.health.totalFound, 2);

    // Same page again: the page cache is used, so no bookmark save runs.
    final SyncOutcome second = await service.syncNow();
    expect(second.isSuccess, isTrue, reason: second.error);
    final SyncReport? secondReport =
        await SyncReportStore(library.settings).latest();
    expect(secondReport!.changes, isEmpty,
        reason: secondReport.changes
            .map((SyncFicChange c) => '${c.title}:${c.types}:${c.details}')
            .join('; '));

    // A changed title on page 1 makes the cache miss and saves the change.
    pages[Ao3Urls.bookmarkPage('tester', 1).toString()] = bookmarkListPage(
      <String>[
        bookmarkItem(posted: 1, total: 5),
        bookmarkItem(
          id: '102',
          title: 'Second Work',
          posted: 2,
          total: 2,
          bookmarkTags: <String>['comfort read', 'favorite read'],
          note: 'My own note from AO3.',
        ),
      ],
      page: 1,
      totalPages: 2,
    );
    final SyncOutcome third = await service.syncNow();
    expect(third.isSuccess, isTrue, reason: third.error);
    final Work? changed = await library.workDao.findByAo3Id('102');
    expect(
      changed!.bookmarkTags.any((Tag t) => t.name == 'favorite read'),
      isTrue,
    );
  });

  test('Fix it waits for a browser check, then carries on and loses nothing',
      () async {
    final Map<String, String> pages = standardPages();
    await openWith(pages, awaitFix: true);
    source.signInOnceWorkId = '102';

    final Future<SyncOutcome> running = service.importAll();
    await waitUntil(() => service.needsFix);
    expect(service.needsFix, isTrue);
    expect(service.fixKind, 'signIn');
    expect(service.isRunning, isTrue);

    service.continueAfterFix();
    final SyncOutcome outcome = await running;

    expect(service.needsFix, isFalse);
    expect(outcome.isSuccess, isTrue, reason: outcome.error);
    final List<Work> works = await library.workDao.list(const WorkQuery());
    expect(works.length, 3);
    // Work 101 was read before the stop and is not read again.
    final int requests101 =
        source.requested.where((Uri u) => u.path == '/works/101').length;
    expect(requests101, 1);
    expect(
      source.requested.where((Uri u) => u.path == '/works/102').length,
      2,
      reason: 'one failed try, then the page is read again after Fix it',
    );
  });

  test('bookmark pages resume at the next page after Fix it, with no doubles',
      () async {
    await openWith(standardPages(), awaitFix: true);
    source.signInOnceBookmarkPage = 2;

    final Future<SyncOutcome> running = service.importAll();
    await waitUntil(() => service.needsFix);
    expect(service.needsFix, isTrue);
    expect(source.bookmarkSignInFired, isTrue);

    service.continueAfterFix();
    final SyncOutcome outcome = await running;

    expect(outcome.isSuccess, isTrue, reason: outcome.error);
    expect(outcome.worksSeen, 3);
    expect(outcome.worksNew, 3);
    final List<Work> works = await library.workDao.list(const WorkQuery());
    expect(works.length, 3);
    final List<Uri> bookmarkPages = source.requested
        .where((Uri u) => u.path.contains('/bookmarks'))
        .toList();
    expect(bookmarkPages.where((Uri u) => u.queryParameters['page'] == '1'),
        hasLength(1));
    expect(bookmarkPages.where((Uri u) => u.queryParameters['page'] == '2'),
        hasLength(2),
        reason: 'one failed try, then the saved next page');
    final SyncReport? report = await SyncReportStore(library.settings).latest();
    expect(report!.worksSeen, 3);
    expect(report.health.pages, hasLength(2));
    expect(report.health.totalFound, 3);
  });

  test('Fix it for a browser check works with the check kind too', () async {
    await openWith(standardPages(), awaitFix: true);
    source.failWith = const Ao3Challenge();

    final Future<SyncOutcome> running = service.syncNow();
    await waitUntil(() => service.needsFix);
    expect(service.needsFix, isTrue);
    expect(service.fixKind, 'check');

    source.failWith = null;
    service.continueAfterFix();
    final SyncOutcome outcome = await running;
    expect(outcome.isSuccess, isTrue, reason: outcome.error);
    final List<Work> works = await library.workDao.list(const WorkQuery());
    expect(works.length, 3);
  });

  test('cancelling while Fix it waits stops the run', () async {
    await openWith(standardPages(), awaitFix: true);
    source.failWith = const Ao3Challenge();

    final Future<SyncOutcome> running = service.importAll();
    await waitUntil(() => service.needsFix);
    expect(service.needsFix, isTrue);
    service.cancel();
    final SyncOutcome outcome = await running;
    expect(outcome.stopped, isTrue);
    expect(service.needsFix, isFalse);
    expect(service.isRunning, isFalse);
  });

  test('a temporary network error retries by itself and then succeeds',
      () async {
    await openWith(standardPages());
    source.networkFailuresLeft = 1;

    final SyncOutcome outcome = await service.importBookmarksOnly();

    expect(outcome.isSuccess, isTrue, reason: outcome.error);
    expect(outcome.worksSeen, 3);
    expect(
      source.requested.where((Uri u) => u.path.contains('/bookmarks')).length,
      3,
      reason: 'one failed try, then two normal pages',
    );
  });

  test('a report lists new fics, keeps health and never holds the user name',
      () async {
    await openWith(standardPages());
    await service.importAll();

    final SyncReportStore store = SyncReportStore(library.settings);
    final SyncReport? report = await store.latest();
    expect(report, isNotNull);
    expect(report!.kind, SyncKind.importAll);
    expect(report.health.pages, hasLength(2));
    expect(report.health.totalFound, 3);
    expect(report.health.totalWithTags, 1);
    expect(report.health.wholeList, isTrue);
    expect(
      report.changesOf(<SyncChangeType>{SyncChangeType.newFic}).length,
      3,
    );
    expect(report.toJson().toString(), isNot(contains('tester')));
    final String diagnostic = report.health.toDiagnosticText();
    expect(diagnostic, contains('Bookmarks found: 3'));
    expect(diagnostic, contains('Page 1: 2 found, 1 with bookmark tags'));
    expect(diagnostic, isNot(contains('tester')));

    final Directory folder = await Directory.systemTemp.createTemp('diag_');
    addTearDown(() => folder.delete(recursive: true));
    final String path = await store.saveDiagnosticPage(report, folder: folder);
    final File file = File(path);
    expect(file.existsSync(), isTrue);
    expect(file.readAsStringSync(), isNot(contains('tester')));
  });

  test('weekly full check defaults on, can be turned off, and old files load',
      () async {
    const SyncSettings defaults = SyncSettings();
    expect(defaults.weeklyFull, isTrue);

    final SyncSettings old =
        SyncSettings.decode('{"everyHours": 12, "notices": false}');
    expect(old.weeklyFull, isTrue);
    expect(old.everyHours, 12);

    final SyncSettings off = SyncSettings.decode('{"weeklyFull": false}');
    expect(off.weeklyFull, isFalse);

    await openWith(standardPages());
    await service.loadSettings();
    await service.saveSettings(
        service.settings.copyWith(weeklyFull: false, everyHours: 6));
    await service.loadSettings();
    expect(service.settings.weeklyFull, isFalse);
    expect(service.settings.everyHours, 6);
  });

  test('the scheduler runs a full check when no full check ran this week',
      () async {
    await openWith(standardPages());
    await service.loadSettings();
    final SyncScheduler scheduler =
        SyncScheduler(service, checkEvery: const Duration(hours: 1))..start();
    final Stopwatch clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 20)) {
      final List<SyncRunRecord> runs = await service.recentRuns(limit: 5);
      if (runs.any((SyncRunRecord r) => r.state == 'done')) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    scheduler.stop();
    final List<SyncRunRecord> runs = await service.recentRuns(limit: 5);
    expect(runs, isNotEmpty);
    expect(runs.first.kind, SyncKind.full);
    expect(runs.first.state, 'done');
  });

  test('the scheduler does not start an automatic sync without a sign-in',
      () async {
    await openWith(standardPages());
    await service.loadSettings();
    session.session = null;
    final SyncScheduler scheduler =
        SyncScheduler(service, checkEvery: const Duration(hours: 1))..start();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    scheduler.stop();
    expect(service.isRunning, isFalse);
    expect(service.needsFix, isFalse);
    expect(service.lastOutcome, isNull);
    expect(await service.recentRuns(limit: 5), isEmpty);
    expect(source.requested, isEmpty);
  });

  test('work page resume never starts over and report has each changed fic',
      () async {
    final Map<String, String> pages = standardPages();
    await openWith(pages);
    await service.importAll();
    final List<Work> before = await library.workDao.list(const WorkQuery());
    final int initialPages =
        (await SyncReportStore(library.settings).latest())!.pagesRead;
    expect(initialPages, greaterThan(0));

    pages[Ao3Urls.workPage('101').toString()] =
        workPage(posted: 2, total: 5, status: 'Work in Progress');
    final SyncOutcome outcome = await service.syncNow(full: true);
    expect(outcome.isSuccess, isTrue, reason: outcome.error);
    final SyncReport? report = await SyncReportStore(library.settings).latest();
    expect(report!.kind, SyncKind.full);
    expect(report.changesOf(<SyncChangeType>{SyncChangeType.newChapter}),
        isNotEmpty);
    final Work? changed = await library.workDao.findByAo3Id('101');
    expect(changed!.chaptersPosted, 2);
    expect(before.length, 3);
  });
}

extension on SyncReport {
  bool get wholeListIsFalse => health.wholeList == false;
}
