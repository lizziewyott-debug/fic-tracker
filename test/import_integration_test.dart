/// Automatic import uses the signed-in browser and the name it shows, stops
/// safely on a challenge page, and saved pages use the same reader and record
/// their source and import batch.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:fic_tracker/core/ao3/saved_pages/saved_pages_import.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/bookmark_conflict_dao.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/library/sample_removal.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/safety/activity_log.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

String _fixture(String name) =>
    File(p.join('test', 'fixtures', 'ao3', name)).readAsStringSync();

String _onePage(String html) {
  return html.replaceAll(
    RegExp(r'<div class="pagination[\s\S]*?</div>'),
    '',
  );
}

class _Session implements SessionStore {
  _Session(this.session);
  Ao3Session? session;

  @override
  Future<Ao3Session?> load() async => session;

  @override
  Future<void> save(Ao3Session value) async => session = value;

  @override
  Future<void> clear() async => session = null;
}

/// A fake signed-in browser. It shows the pages in [pages] and reports the
/// header name [name]. No network is used.
class _FakeBrowser implements Ao3ShownPageChannel, Ao3BrowserIdentity {
  _FakeBrowser(this.pages, {this.name});

  final Map<String, String> pages;
  final String? name;
  final List<Uri> opened = <Uri>[];
  String _url = '';
  String _html = '';
  bool presented = false;

  @override
  Future<bool> isReady() async => true;

  @override
  Future<bool> ensureStarted() async => true;

  @override
  Future<void> clearCookies() async {}

  @override
  Future<void> present() async => presented = true;

  @override
  Future<String?> signedInName() async => name;

  @override
  Future<bool> openPage(Uri uri) async {
    opened.add(uri);
    final String? html = pages[uri.toString()];
    if (html == null) {
      return false;
    }
    _url = uri.toString();
    _html = html;
    return true;
  }

  @override
  Future<String?> runScript(String script) async {
    if (script.contains('ready')) {
      return jsonEncode(<String, Object?>{
        'url': _url,
        'ready': true,
        'html': _html,
      });
    }
    if (script.contains('__ficTrackerResult')) {
      const String work = '<html><body><h2 class="title">Work page</h2>'
          '<dl class="work meta group"><dt>Additional Tags:</dt>'
          '<dd class="freeform"><a class="tag" href="/tags/Fluff">Fluff</a>'
          '</dd></dl></body></html>';
      return jsonEncode(<String, Object?>{
        'status': 200,
        'url': 'https://archiveofourown.org/works/1',
        'body': base64.encode(utf8.encode(work)),
      });
    }
    return 'started';
  }
}

class _NoNetworkSource implements Ao3PageSource {
  int calls = 0;

  @override
  Future<String> page(Uri uri) async {
    calls++;
    throw Ao3NetworkError('A test must not ask AO3: $uri');
  }

  @override
  Future<String> pageOfPath(String path) =>
      page(Uri.parse('${Ao3Urls.site}$path'));

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    calls++;
    return null;
  }

  @override
  Future<Ao3File> file(Uri uri) async {
    calls++;
    throw const Ao3NetworkError('A test does not download.');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late Directory root;

  setUp(() async {
    library = await TestLibrary.open();
    root = Directory.systemTemp.createTempSync('fic_tracker_import_');
  });

  tearDown(() async {
    await library.dispose();
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  });

  SampleRemovalService removal() => SampleRemovalService(
        database: library.database.db,
        workDao: library.workDao,
        backup: (String note) async => true,
        activityLog: ActivityLog(rootFolder: root.path),
      );

  Future<void> waitForNeedsFix(SyncService service) async {
    final Stopwatch clock = Stopwatch()..start();
    while (!service.needsFix && clock.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test('automatic import uses the signed-in browser name and records a batch',
      () async {
    final String html = _onePage(_fixture('bookmarks_skin_default.html'));
    final _FakeBrowser browser = _FakeBrowser(<String, String>{
      Ao3Urls.bookmarkPage('test_reader.7', 1).toString(): html,
    }, name: 'test_reader.7');
    final WebViewPageSource source = WebViewPageSource(
      channel: browser,
      gate: RequestGate(minimumGap: Duration.zero),
      pollInterval: Duration.zero,
    );
    final SampleRemovalService removalService = removal();
    final SyncService service = SyncService(
      source: source,
      sessionStore: _Session(const Ao3Session(
        cookie: 'session=old',
        username: 'old_wrong_name',
      )),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      conflictDao: BookmarkConflictDao(library.database),
      removalService: removalService,
    );

    final SyncOutcome outcome = await service.importAll();

    expect(outcome.error, isNull);
    expect(outcome.worksSeen, 2);
    expect(outcome.bookmarksWithTags, greaterThan(0));
    expect(
      browser.opened.single.toString(),
      Ao3Urls.bookmarkPage('test_reader.7', 1).toString(),
      reason: 'the name came from the signed-in page, not the old session',
    );
    final List<Work> works = await library.workDao.all();
    expect(works, hasLength(2));
    expect(works.every((Work w) => w.importSource == WorkSources.ao3Import),
        isTrue);
    final List<ImportBatch> batches = await removalService.listBatches();
    expect(batches, hasLength(1));
    expect(
        works.every((Work w) => w.importBatchId == batches.single.id), isTrue);
  });

  test('a challenge page stops import, changes nothing and shows the browser',
      () async {
    const String challenge = '<html><body><div class="cf-chl">Just a moment...'
        '</div><a href="/users/logout">Log Out</a></body></html>';
    final _FakeBrowser browser = _FakeBrowser(<String, String>{
      Ao3Urls.bookmarkPage('test_reader.7', 1).toString(): challenge,
    }, name: 'test_reader.7');
    final WebViewPageSource source = WebViewPageSource(
      channel: browser,
      gate: RequestGate(minimumGap: Duration.zero),
      pollInterval: Duration.zero,
    );
    final SampleRemovalService removalService = removal();
    final SyncService service = SyncService(
      source: source,
      sessionStore: _Session(null),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      removalService: removalService,
    );

    final SyncOutcome outcome = await service.importAll();

    expect(outcome.error, isNotNull);
    expect(outcome.error, contains('browser check'));
    expect(browser.presented, isTrue);
    expect(await library.workDao.all(), isEmpty);
    final List<ImportBatch> batches = await removalService.listBatches();
    expect(batches, hasLength(1));
    expect(batches.single.finishedAt, isNotNull,
        reason: 'a failed run still closes its import batch');
    expect(batches.single.total, 0);
  });

  test('Fix it waiting for sign-in keeps the browser hidden until asked',
      () async {
    final _FakeBrowser browser = _FakeBrowser(<String, String>{});
    final WebViewPageSource source = WebViewPageSource(
      channel: browser,
      gate: RequestGate(minimumGap: Duration.zero),
      pollInterval: Duration.zero,
    );
    final SyncService service = SyncService(
      source: source,
      sessionStore: _Session(null),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      removalService: removal(),
      awaitFix: true,
    );

    final Future<SyncOutcome> running = service.syncNow();
    await waitForNeedsFix(service);
    expect(service.needsFix, isTrue);
    expect(service.fixKind, 'signIn');
    expect(browser.presented, isFalse,
        reason: 'the Fix it button opens the browser when the person asks');

    service.cancel();
    final SyncOutcome outcome = await running;
    expect(outcome.stopped, isTrue);
    expect(browser.presented, isFalse);
  });

  test(
      'Fix it waiting for a browser check keeps the browser hidden until asked',
      () async {
    const String challenge = '<html><body><div class="cf-chl">Just a moment...'
        '</div><a href="/users/logout">Log Out</a></body></html>';
    final _FakeBrowser browser = _FakeBrowser(
      <String, String>{
        Ao3Urls.bookmarkPage('test_reader.7', 1).toString(): challenge,
      },
      name: 'test_reader.7',
    );
    final WebViewPageSource source = WebViewPageSource(
      channel: browser,
      gate: RequestGate(minimumGap: Duration.zero),
      pollInterval: Duration.zero,
    );
    final SyncService service = SyncService(
      source: source,
      sessionStore: _Session(null),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      removalService: removal(),
      awaitFix: true,
    );

    final Future<SyncOutcome> running = service.importAll();
    await waitForNeedsFix(service);
    expect(service.needsFix, isTrue);
    expect(service.fixKind, 'check');
    expect(browser.presented, isFalse,
        reason: 'the Fix it button opens the browser when the person asks');

    service.cancel();
    final SyncOutcome outcome = await running;
    expect(outcome.stopped, isTrue);
    expect(browser.presented, isFalse);
  });

  test('a blocked AO3 page stops import and keeps the browser hidden',
      () async {
    const String blocked = '<html><body><h1>Access Denied</h1>'
        '<p>You have been blocked from this site.</p></body></html>';
    final _FakeBrowser browser = _FakeBrowser(
      <String, String>{
        Ao3Urls.bookmarkPage('test_reader.7', 1).toString(): blocked,
      },
      name: 'test_reader.7',
    );
    final WebViewPageSource source = WebViewPageSource(
      channel: browser,
      gate: RequestGate(minimumGap: Duration.zero),
      pollInterval: Duration.zero,
    );
    final SyncService service = SyncService(
      source: source,
      sessionStore: _Session(null),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      removalService: removal(),
      awaitFix: true,
    );

    final SyncOutcome outcome = await service.importAll();

    expect(outcome.error, contains('AO3 refused'));
    expect(browser.presented, isFalse,
        reason: 'a full-screen browser without a close button must not open');
    expect(service.needsFix, isFalse);
    expect(await library.workDao.all(), isEmpty);
  });

  test('a rate-limited AO3 page stops import and keeps the browser hidden',
      () async {
    const String limited = '<html><body><h1>Please try again later</h1>'
        '<p>AO3 asked the app to slow down.</p></body></html>';
    final _FakeBrowser browser = _FakeBrowser(
      <String, String>{
        Ao3Urls.bookmarkPage('test_reader.7', 1).toString(): limited,
      },
      name: 'test_reader.7',
    );
    final WebViewPageSource source = WebViewPageSource(
      channel: browser,
      gate: RequestGate(minimumGap: Duration.zero),
      pollInterval: Duration.zero,
    );
    final SyncService service = SyncService(
      source: source,
      sessionStore: _Session(null),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      removalService: removal(),
      awaitFix: true,
    );

    final SyncOutcome outcome = await service.importAll();

    expect(outcome.error, contains('slow down'));
    expect(browser.presented, isFalse,
        reason: 'a full-screen browser without a close button must not open');
    expect(service.needsFix, isFalse);
    expect(await library.workDao.all(), isEmpty);
  });

  test('saved pages use the same reader and mark their source and batch',
      () async {
    final _NoNetworkSource source = _NoNetworkSource();
    final SyncService service = SyncService(
      source: source,
      sessionStore: _Session(null),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      removalService: removal(),
    );
    final SavedPageInput input = SavedPageInput(
      name: 'bookmarks.html',
      html: _onePage(_fixture('bookmarks_skin_reversi.html')),
      sourceUrl:
          'https://archiveofourown.org/users/test_reader.7/bookmarks?page=1',
    );
    final SavedPagesPlan plan =
        const SavedPagesImporter().inspect(<SavedPageInput>[input]);

    expect(plan.accepted, hasLength(1));
    final SyncOutcome outcome = await service.importSavedPages(plan);

    expect(outcome.error, isNull);
    expect(outcome.worksSeen, 2);
    expect(source.calls, 0, reason: 'saved pages must not ask AO3');
    final List<Work> works = await library.workDao.all();
    expect(works, hasLength(2));
    expect(works.every((Work w) => w.importSource == WorkSources.savedPage),
        isTrue);
    expect(outcome.bookmarksWithTags, greaterThan(0));
    expect(
      works.any((Work w) => w.bookmarkTags.isNotEmpty),
      isTrue,
      reason: 'bookmark tags are read from the saved page too',
    );
    final List<ImportBatch> batches = await removal().listBatches();
    expect(batches.single.source, WorkSources.savedPage);
    expect(
        works.every((Work w) => w.importBatchId == batches.single.id), isTrue);
  });

  test('saved pages import works while AO3 asks the app to wait', () async {
    final _FakeBrowser browser =
        _FakeBrowser(const <String, String>{}, name: 'test_reader.7');
    final RequestGate gate = RequestGate(minimumGap: Duration.zero);
    gate.recordBlock(
      reason: 'AO3 asked the app to try again later',
      askedWait: const Duration(hours: 1),
    );
    final WebViewPageSource source = WebViewPageSource(
      channel: browser,
      gate: gate,
      pollInterval: Duration.zero,
    );
    final SyncService service = SyncService(
      source: source,
      sessionStore: _Session(null),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      removalService: removal(),
    );
    final SavedPagesPlan plan = const SavedPagesImporter().inspect(
      <SavedPageInput>[
        SavedPageInput(
          name: 'bookmarks.html',
          html: _onePage(_fixture('bookmarks_skin_default.html')),
          sourceUrl:
              'https://archiveofourown.org/users/test_reader.7/bookmarks?page=1',
        ),
      ],
    );

    final SyncOutcome outcome = await service.importSavedPages(plan);

    expect(outcome.error, isNull);
    expect(outcome.worksSeen, 2);
    expect(browser.opened, isEmpty, reason: 'saved pages use no network');
  });
}
