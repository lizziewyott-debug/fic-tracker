/// Tests for reading the page shown in the signed-in browser.
///
/// No real browser and no network: a fake channel answers the scripts and
/// records which page the app loaded.
library;

import 'dart:convert';

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeShownChannel implements Ao3ShownPageChannel {
  _FakeShownChannel(this.url, this.html);

  String url;
  String html;
  final List<Uri> opened = <Uri>[];

  /// One answer for a normal browser fetch, when a test checks that path.
  Map<String, Object?>? answer;

  @override
  Future<bool> openPage(Uri uri) async {
    opened.add(uri);
    return true;
  }

  @override
  Future<void> present() async {}

  @override
  Future<String?> runScript(String script) async {
    if (script.contains('__ficTrackerResult')) {
      final Map<String, Object?>? current = answer;
      return current == null ? null : jsonEncode(current);
    }
    if (script.contains('ready')) {
      return jsonEncode(<String, Object?>{
        'url': url,
        'ready': true,
        'html': html,
      });
    }
    return 'started';
  }

  @override
  Future<bool> isReady() async => true;

  @override
  Future<bool> ensureStarted() async => true;

  @override
  Future<void> clearCookies() async {}
}

const String _bookmarksHtml = '<html><body>'
    '<div class="bookmarks-index"><h3>1 - 1 of 1 Bookmarks</h3></div>'
    '</body></html>';

const String _challengeHtml = '<html><body>'
    '<div class="cf-chl">Just a moment...</div>'
    '<a href="/users/logout">Log Out</a></body></html>';

const String _signInHtml = '<html><body>'
    '<form action="/users/login" method="post">'
    '<input name="user[username]"><input name="user[password]">'
    '</form></body></html>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads the shown bookmarks page and loads it in the browser', () async {
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/users/made_up_reader/bookmarks?page=2',
      _bookmarksHtml,
    );
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: RequestGate(minimumGap: Duration.zero),
    );
    final Uri uri = Uri.parse(
        'https://archiveofourown.org/users/made_up_reader/bookmarks?page=2');

    final String html = await reader.shownPage(uri);

    expect(html, _bookmarksHtml);
    expect(channel.opened, <Uri>[uri]);
  });

  test('a check shown in the browser blocks and stops', () async {
    final RequestGate gate = RequestGate(minimumGap: Duration.zero);
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/users/made_up_reader/bookmarks?page=1',
      _challengeHtml,
    );
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: gate,
    );

    await expectLater(
      reader.shownPage(Uri.parse(
          'https://archiveofourown.org/users/made_up_reader/bookmarks?page=1')),
      throwsA(isA<Ao3Challenge>()),
    );
    expect(gate.isBlocked, isTrue);
    expect(gate.strikes, 1);
  });

  test('a normal work page with "try again later" text is not a rate limit',
      () async {
    const String storyText = '<html><body>'
        '<h2 class="title">A Story</h2>'
        '<p>She said she would try again later.</p>'
        '</body></html>';
    final RequestGate gate = RequestGate(minimumGap: Duration.zero);
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/works/123?view_adult=true',
      '',
    );
    channel.answer = <String, Object?>{
      'status': 200,
      'url': 'https://archiveofourown.org/works/123?view_adult=true',
      'retryAfter': null,
      'body': base64.encode(utf8.encode(storyText)),
    };
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: gate,
    );

    final String html = await reader.page(
      Uri.parse('https://archiveofourown.org/works/123?view_adult=true'),
    );

    expect(html, storyText);
    expect(gate.isBlocked, isFalse);
    expect(gate.strikes, 0);
  });

  test('a shown bookmarks page with "retry later" text is a rate limit',
      () async {
    final RequestGate gate = RequestGate(minimumGap: Duration.zero);
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/users/made_up_reader/bookmarks?page=1',
      '<html><body><p>AO3 says: try again later.</p></body></html>',
    );
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: gate,
    );
    final Uri uri = Uri.parse(
        'https://archiveofourown.org/users/made_up_reader/bookmarks?page=1');

    await expectLater(
      reader.shownPage(uri),
      throwsA(isA<Ao3RateLimited>()),
    );
    expect(gate.isBlocked, isTrue);
    expect(gate.strikes, 1);
  });

  test('a shown work page with "retry later" text is not a rate limit',
      () async {
    const String storyText =
        '<html><body><p>Try again later.</p></body></html>';
    final RequestGate gate = RequestGate(minimumGap: Duration.zero);
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/works/123?view_adult=true',
      storyText,
    );
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: gate,
    );

    final String html = await reader.shownPage(
      Uri.parse('https://archiveofourown.org/works/123?view_adult=true'),
    );

    expect(html, storyText);
    expect(gate.isBlocked, isFalse);
  });

  test('a real retry-later error answer still stops the request', () async {
    final RequestGate gate = RequestGate(minimumGap: Duration.zero);
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/works/123?view_adult=true',
      '',
    );
    channel.answer = <String, Object?>{
      'status': 429,
      'url': 'https://archiveofourown.org/works/123?view_adult=true',
      'retryAfter': '120',
      'body': base64
          .encode(utf8.encode('<html><body>Try again later.</body></html>')),
    };
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: gate,
    );

    await expectLater(
      reader.page(
          Uri.parse('https://archiveofourown.org/works/123?view_adult=true')),
      throwsA(isA<Ao3RateLimited>()),
    );
    expect(gate.isBlocked, isTrue);
    expect(gate.strikes, 1);
  });

  test('a stale bookmarks page is rejected as the next page', () async {
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/users/made_up_reader/bookmarks?page=1',
      _bookmarksHtml,
    );
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: RequestGate(minimumGap: Duration.zero),
    );

    await expectLater(
      reader.shownPage(Uri.parse(
          'https://archiveofourown.org/users/made_up_reader/bookmarks?page=2')),
      throwsA(
        isA<Ao3NetworkError>().having(
          (Ao3NetworkError e) => e.message,
          'message',
          contains('different page'),
        ),
      ),
    );
  });

  test('a bookmarks page for another user is rejected', () async {
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/users/someone_else/bookmarks?page=1',
      _bookmarksHtml,
    );
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: RequestGate(minimumGap: Duration.zero),
    );

    await expectLater(
      reader.shownPage(Uri.parse(
          'https://archiveofourown.org/users/made_up_reader/bookmarks?page=1')),
      throwsA(isA<Ao3NetworkError>()),
    );
  });

  test('a sign-in page shown in the browser asks for a sign-in', () async {
    final _FakeShownChannel channel = _FakeShownChannel(
      'https://archiveofourown.org/users/login',
      _signInHtml,
    );
    final WebViewPageSource reader = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
      gate: RequestGate(minimumGap: Duration.zero),
    );

    await expectLater(
      reader.shownPage(Uri.parse(
          'https://archiveofourown.org/users/made_up_reader/bookmarks?page=1')),
      throwsA(isA<Ao3NeedsSignIn>()),
    );
  });
}
