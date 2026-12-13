/// Tests for reading AO3 pages through the built-in browser.
///
/// No real browser and no network: a fake channel answers the scripts.
library;

import 'dart:convert';

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:fic_tracker/core/auth/secure_session_store.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:flutter_test/flutter_test.dart';

const String kBookmarksHtml = '<html><body><h2>My bookmarks</h2>'
    '<a href="/users/logout">Log Out</a></body></html>';

const String kSignInHtml = '<html><body>'
    '<form action="/users/login" method="post">'
    '<input name="user[username]"><input name="user[password]">'
    '</form></body></html>';

/// Answers the two scripts the reader sends.
class _FakeBrowser implements Ao3BrowserChannel {
  _FakeBrowser({this.ready = true});

  bool ready;
  final List<String> scripts = <String>[];

  /// The answer the browser would have after the fetch finishes.
  Map<String, Object?>? answer;

  @override
  Future<String?> runScript(String script) async {
    scripts.add(script);
    if (!ready) {
      return null;
    }
    if (script.contains('__ficTrackerResult')) {
      final Map<String, Object?>? current = answer;
      return current == null ? null : jsonEncode(current);
    }
    return 'started';
  }

  @override
  Future<bool> isReady() async => ready;

  @override
  Future<bool> ensureStarted() => isReady();

  @override
  Future<void> clearCookies() async {}
}

/// One finished AO3 answer, as the browser would give it.
Map<String, Object?> _answer({
  required String body,
  int status = 200,
  String url = 'https://archiveofourown.org/users/me/bookmarks',
  String? retryAfter,
}) {
  return <String, Object?>{
    'status': status,
    'url': url,
    'retryAfter': retryAfter,
    'body': base64.encode(utf8.encode(body)),
  };
}

WebViewPageSource _reader(
  _FakeBrowser browser, {
  Duration gap = Duration.zero,
  List<Duration>? waits,
}) {
  return WebViewPageSource(
    channel: browser,
    pollInterval: Duration.zero,
    timeout: const Duration(seconds: 5),
    gate: RequestGate(
      minimumGap: gap,
      sleep: (Duration d) async => waits?.add(d),
    ),
  );
}

void main() {
  test('a page comes back as readable text', () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = _answer(body: kBookmarksHtml);

    final String body = await _reader(browser)
        .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks'));

    expect(body, contains('My bookmarks'));
  });

  test('the script reads AO3 with the session and never posts', () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = _answer(body: kBookmarksHtml);

    await _reader(browser).page(
        Uri.parse('https://archiveofourown.org/users/me/bookmarks?page=3'));

    expect(browser.scripts, isNotEmpty);
    final String start = browser.scripts.first;
    expect(start,
        contains('https://archiveofourown.org/users/me/bookmarks?page=3'));
    expect(start, contains("credentials: 'include'"));
    expect(start.toUpperCase(), isNot(contains('POST')));
    expect(start, isNot(contains('method:')));
  });

  test('an address that is not AO3 is refused before any script runs',
      () async {
    final _FakeBrowser browser = _FakeBrowser();

    await expectLater(
      _reader(browser).page(Uri.parse('https://example.com/works/1')),
      throwsA(isA<Ao3NetworkError>()),
    );
    expect(browser.scripts, isEmpty);
  });

  test('the AO3 sign-in page means the session is gone', () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = _answer(body: kSignInHtml);

    await expectLater(
      _reader(browser)
          .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
      throwsA(isA<Ao3NeedsSignIn>()),
    );
  });

  test('a redirect to the login page also means sign in again', () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = _answer(
        body: '<html><body>Log in</body></html>',
        url: 'https://archiveofourown.org/users/login?return_to=%2F',
      );

    await expectLater(
      _reader(browser)
          .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
      throwsA(isA<Ao3NeedsSignIn>()),
    );
  });

  test('a 404 is Ao3NotFound, and null from maybeMissingPage', () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = _answer(body: 'Not found', status: 404);

    final WebViewPageSource reader = _reader(browser);
    await expectLater(
      reader.page(Uri.parse('https://archiveofourown.org/works/9')),
      throwsA(isA<Ao3NotFound>()),
    );

    browser.answer = _answer(body: 'Not found', status: 404);
    expect(
      await reader
          .maybeMissingPage(Uri.parse('https://archiveofourown.org/works/9')),
      isNull,
    );
  });

  test('retry later holds every later request for the time AO3 asked',
      () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = _answer(body: 'Retry later', status: 429, retryAfter: '90');
    final WebViewPageSource reader = _reader(browser);

    await expectLater(
      reader.page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
      throwsA(
        isA<Ao3RateLimited>().having(
          (Ao3RateLimited e) => e.retryAfter,
          'retryAfter',
          const Duration(seconds: 90),
        ),
      ),
    );
    expect(reader.gate.waitNeeded(), greaterThan(const Duration(seconds: 80)));
  });

  test('a browser that cannot reach AO3 is a network problem', () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = <String, Object?>{'error': 'Failed to fetch'};

    await expectLater(
      _reader(browser).page(Uri.parse('https://archiveofourown.org/works/1')),
      throwsA(isA<Ao3NetworkError>()),
    );
  });

  test('a browser that is not ready gives a plain network problem', () async {
    final _FakeBrowser browser = _FakeBrowser(ready: false);

    await expectLater(
      _reader(browser).page(Uri.parse('https://archiveofourown.org/works/1')),
      throwsA(isA<Ao3NetworkError>()),
    );
  });

  test('cancel stops the read before a script runs', () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = _answer(body: kBookmarksHtml);
    final WebViewPageSource reader = _reader(browser)..cancel();

    await expectLater(
      reader.page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
      throwsA(isA<Ao3RequestCancelled>()),
    );
    expect(browser.scripts, isEmpty);
  });

  test('two reads keep the 5 second gap', () async {
    final _FakeBrowser browser = _FakeBrowser()
      ..answer = _answer(body: kBookmarksHtml);
    final List<Duration> waits = <Duration>[];
    final WebViewPageSource reader =
        _reader(browser, gap: const Duration(seconds: 5), waits: waits);

    await reader.pageOfPath('/users/me/bookmarks?page=1');
    await reader.pageOfPath('/users/me/bookmarks?page=2');

    expect(waits, hasLength(1));
    expect(waits.single.inMilliseconds, greaterThan(4800));
    expect(waits.single.inMilliseconds, lessThanOrEqualTo(5000));
  });

  test('the Windows session keeps the name and no cookie', () async {
    final _MemoryStore storage = _MemoryStore();
    final _FakeBrowser browser = _FakeBrowser();
    final Ao3BrowserSessionStore store =
        Ao3BrowserSessionStore(storage: storage, browser: browser);

    expect(await store.load(), isNull);

    await store.save(
      Ao3Session(
        cookie: 'unused',
        username: 'tester',
        savedAt: DateTime.utc(2026, 3, 1),
      ),
    );
    final Ao3Session? loaded = await store.load();

    expect(loaded, isNotNull);
    expect(loaded!.username, 'tester');
    expect(loaded.isSignedIn, isTrue);
    expect(loaded.cookie, Ao3BrowserSessionStore.marker);
    expect(storage.values.values, isNot(contains('unused')));

    await store.clear();
    expect(await store.load(), isNull);
    expect(storage.values, isEmpty);
  });
}

/// A storage that keeps values in memory, so no Keystore or DPAPI is touched.
class _MemoryStore implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
