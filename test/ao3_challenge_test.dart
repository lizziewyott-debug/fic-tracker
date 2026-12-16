/// A Cloudflare check must never be read as a normal AO3 page.
///
/// No network: a fake client and a fake browser give saved challenge pages.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/ao3/fetch/ao3_answer.dart';
import 'package:fic_tracker/core/ao3/fetch/ao3_client.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

String _read(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

class _FakeBrowser implements Ao3BrowserChannel {
  bool ready = true;
  Map<String, Object?>? answer;

  @override
  Future<String?> runScript(String script) async {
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

void main() {
  test('a 200 challenge is a challenge, not a page', () {
    expect(
      Ao3AnswerReader.kindOf(
        status: 200,
        headers: const <String, String>{},
        body: _read('challenge.html'),
      ),
      Ao3AnswerKind.challenge,
    );
  });

  test('the cf-mitigated header alone marks a challenge', () {
    expect(
      Ao3AnswerReader.kindOf(
        status: 200,
        headers: const <String, String>{'cf-mitigated': 'challenge'},
        body: '<html><body>One moment.</body></html>',
      ),
      Ao3AnswerKind.challenge,
    );
  });

  group('the plain client', () {
    Ao3Client clientFor(String body, int status, RequestGate gate) {
      return Ao3Client(
        session: () async => null,
        gate: gate,
        httpClient: MockClient((http.Request request) async {
          return http.Response(body, status);
        }),
      );
    }

    test('stops on a 200 challenge and holds the queue', () async {
      final RequestGate gate = RequestGate(minimumGap: Duration.zero);
      final Ao3Client client = clientFor(_read('challenge.html'), 200, gate);
      await expectLater(
        client
            .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
        throwsA(isA<Ao3Challenge>()),
      );
      expect(gate.waitNeeded(), greaterThan(const Duration(minutes: 10)));
    });

    test('does not call a 403 challenge a sign-in problem', () async {
      final Ao3Client client = clientFor(
        _read('challenge.html'),
        403,
        RequestGate(minimumGap: Duration.zero),
      );
      await expectLater(
        client.page(Uri.parse('https://archiveofourown.org/works/1234567')),
        throwsA(isA<Ao3Challenge>()),
      );
    });

    test('a normal page is still a page', () async {
      final Ao3Client client = clientFor(
        _read('success.html'),
        200,
        RequestGate(minimumGap: Duration.zero),
      );
      final String body = await client
          .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks'));
      expect(body, contains('A Lantern in the Rain'));
    });
  });

  group('the built-in browser reader', () {
    WebViewPageSource reader(
      _FakeBrowser browser,
      RequestGate gate,
    ) {
      return WebViewPageSource(
        channel: browser,
        pollInterval: Duration.zero,
        gate: gate,
        timeout: const Duration(seconds: 5),
      );
    }

    test('stops on a 200 challenge and holds the queue', () async {
      final _FakeBrowser browser = _FakeBrowser()
        ..answer = _answer(body: _read('challenge.html'));
      final RequestGate gate = RequestGate(minimumGap: Duration.zero);

      await expectLater(
        reader(browser, gate)
            .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
        throwsA(isA<Ao3Challenge>()),
      );
      expect(gate.waitNeeded(), greaterThan(const Duration(minutes: 10)));
    });

    test('does not call a 403 challenge a sign-in problem', () async {
      final _FakeBrowser browser = _FakeBrowser()
        ..answer = _answer(body: _read('challenge.html'), status: 403);
      await expectLater(
        reader(browser, RequestGate(minimumGap: Duration.zero))
            .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
        throwsA(isA<Ao3Challenge>()),
      );
    });

    test('a normal page is still read', () async {
      final _FakeBrowser browser = _FakeBrowser()
        ..answer = _answer(body: _read('success.html'));
      final String body = await reader(
        browser,
        RequestGate(minimumGap: Duration.zero),
      ).page(Uri.parse('https://archiveofourown.org/users/me/bookmarks'));
      expect(body, contains('A Lantern in the Rain'));
    });
  });
}
