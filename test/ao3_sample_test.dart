/// Tests for the AO3 answer samples and the recorder.
///
/// No network and no real AO3 page: the made-up files in
/// `test/samples/ao3/` stand in for each kind of answer.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/ao3/diagnose/ao3_sample.dart';
import 'package:fic_tracker/core/ao3/fetch/ao3_client.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

/// A browser that answers the reader's scripts with one saved page.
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

String _read(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

/// The status and headers each made-up file stands for.
class _SampleCase {
  const _SampleCase(this.file, this.kind, this.status,
      [this.headers = const {}]);

  final String file;
  final Ao3AnswerKind kind;
  final int status;
  final Map<String, String> headers;
}

const List<_SampleCase> _cases = <_SampleCase>[
  _SampleCase('success.html', Ao3AnswerKind.page, 200),
  _SampleCase(
    'challenge.html',
    Ao3AnswerKind.challenge,
    403,
    <String, String>{'cf-mitigated': 'challenge'},
  ),
  _SampleCase(
    'rate_limited.html',
    Ao3AnswerKind.rateLimited,
    429,
    <String, String>{'retry-after': '600'},
  ),
  _SampleCase('blocked.html', Ao3AnswerKind.blocked, 403),
  _SampleCase('sign_in.html', Ao3AnswerKind.signIn, 200),
];

void main() {
  group('each saved sample is read as the right kind of answer', () {
    for (final _SampleCase sample in _cases) {
      test(sample.file, () {
        final Ao3AnswerKind kind = Ao3AnswerReader.kindOf(
          status: sample.status,
          headers: sample.headers,
          body: _read(sample.file),
        );
        expect(kind, sample.kind);
      });
    }

    test('a challenge that arrives as a normal page is still a challenge', () {
      expect(
        Ao3AnswerReader.kindOf(
          status: 200,
          headers: const <String, String>{},
          body: _read('challenge.html'),
        ),
        Ao3AnswerKind.challenge,
      );
    });

    test('403 with "retry later" is a rate limit, not a block', () {
      expect(
        Ao3AnswerReader.kindOf(
          status: 403,
          headers: const <String, String>{},
          body: _read('rate_limited.html'),
        ),
        Ao3AnswerKind.rateLimited,
      );
    });

    test('404 is a missing page', () {
      expect(
        Ao3AnswerReader.kindOf(
          status: 404,
          headers: const <String, String>{},
          body: '<html><body>Not found</body></html>',
        ),
        Ao3AnswerKind.notFound,
      );
    });

    test('a login address counts as a sign-in, even without the form', () {
      expect(
        Ao3AnswerReader.kindOf(
          status: 200,
          headers: const <String, String>{},
          body: '<html><body>Please sign in.</body></html>',
          finalUrl: 'https://archiveofourown.org/users/login',
        ),
        Ao3AnswerKind.signIn,
      );
    });
  });

  group('redaction', () {
    test('removes the name, the note, the tokens and the e-mail', () {
      final String text = redactAo3Page(_read('success.html'));
      expect(text, isNot(contains('sample_writer')));
      expect(text, isNot(contains('My note on this one.')));
      expect(text, isNot(contains('SAMPLE_TOKEN')));
      expect(text, contains('sample_reader'));
      expect(text, contains('/users/logout'));
      // The bookmark itself is still there, so a parser test can use it.
      expect(text, contains('/works/1234567'));
      expect(text, contains('A Lantern in the Rain'));
    });

    test('keeps system links, so a sign-in page stays a sign-in page', () {
      final String text = redactAo3Page(_read('sign_in.html'));
      expect(text, contains('/users/password/new'));
      expect(
        Ao3AnswerReader.kindOf(
          status: 200,
          headers: const <String, String>{},
          body: text,
        ),
        Ao3AnswerKind.signIn,
      );
    });

    test('removes an e-mail address and a session cookie', () {
      final String text = redactAo3Page(
        '<p>mail me at reader@example.org</p>'
        '<p>_otwarchive_session=abc123secret; path=/</p>',
      );
      expect(text, isNot(contains('reader@example.org')));
      expect(text, isNot(contains('abc123secret')));
      expect(text, contains('someone@example.invalid'));
    });
  });

  group('the recorder', () {
    late Directory folder;
    late Ao3SampleRecorder recorder;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('ao3-samples-');
      recorder = Ao3SampleRecorder(folder: folder);
    });

    tearDown(() {
      if (folder.existsSync()) {
        folder.deleteSync(recursive: true);
      }
    });

    test('keeps only the safe headers', () {
      final Ao3Sample sample = recorder.capture(
        status: 429,
        headers: const <String, String>{
          'content-type': 'text/html; charset=utf-8',
          'retry-after': '600',
          'set-cookie': '_otwarchive_session=secret',
          'x-personal': 'reader@example.org',
        },
        finalUrl: 'https://archiveofourown.org/users/me/bookmarks?page=2',
        body: _read('rate_limited.html'),
      );
      expect(sample.kind, Ao3AnswerKind.rateLimited);
      expect(sample.headers.keys, <String>['content-type', 'retry-after']);
      expect(sample.finalUrl, 'https://archiveofourown.org/users/me/bookmarks');
      expect(sample.headers.values.join(), isNot(contains('secret')));
    });

    test('saves and reads a sample without personal data', () async {
      recorder.capture(
        status: 200,
        headers: const <String, String>{
          'content-type': 'text/html',
          'set-cookie': '_otwarchive_session=secret',
        },
        finalUrl: 'https://archiveofourown.org/users/me/bookmarks',
        body: _read('success.html'),
        note: 'first try',
      );
      final File file = await recorder.save(name: 'my bookmarks / page 1');

      expect(p.basename(file.path), 'my-bookmarks-page-1.json');
      final String saved = await file.readAsString();
      expect(saved, isNot(contains('SAMPLE_TOKEN')));
      expect(saved, isNot(contains('secret')));
      expect(saved, isNot(contains('sample_writer')));

      final Ao3Sample loaded = await Ao3SampleRecorder.load(file);
      expect(loaded.kind, Ao3AnswerKind.page);
      expect(loaded.status, 200);
      expect(loaded.note, 'first try');
      expect(loaded.body, contains('A Lantern in the Rain'));
    });

    test('makes a new file each time, and keeps the JSON readable', () async {
      recorder.capture(
        status: 403,
        headers: const <String, String>{},
        finalUrl: 'https://archiveofourown.org/users/me/bookmarks',
        body: _read('blocked.html'),
      );
      final File file = await recorder.save(name: 'blocked');
      final Map<String, Object?> json =
          jsonDecode(await file.readAsString()) as Map<String, Object?>;
      expect(json['kind'], 'blocked');
      expect(json['recordedAt'], isNotEmpty);
    });

    test('refuses to save before anything was captured', () async {
      expect(() => recorder.save(name: 'empty'), throwsStateError);
    });
  });

  group('the fetch layers report their answer to the recorder', () {
    test('a plain request', () async {
      late Ao3Sample sample;
      final Ao3SampleRecorder recorder =
          Ao3SampleRecorder(folder: Directory.systemTemp);
      final Ao3Client client = Ao3Client(
        session: () async => null,
        gate: RequestGate(minimumGap: Duration.zero),
        httpClient: MockClient((http.Request request) async {
          return http.Response(
            _read('rate_limited.html'),
            429,
            headers: <String, String>{'retry-after': '600'},
          );
        }),
        onResponse:
            (int status, Map<String, String> headers, String url, String body) {
          sample = recorder.capture(
            status: status,
            headers: headers,
            finalUrl: url,
            body: body,
          );
        },
      );

      await expectLater(
        client
            .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
        throwsA(isA<Ao3RateLimited>()),
      );
      expect(sample.kind, Ao3AnswerKind.rateLimited);
      expect(sample.status, 429);
    });

    test('an answer inside the built-in browser', () async {
      late Ao3Sample sample;
      final Ao3SampleRecorder recorder =
          Ao3SampleRecorder(folder: Directory.systemTemp);
      final _FakeBrowser browser = _FakeBrowser()
        ..answer = _answer(
          status: 403,
          body: _read('challenge.html'),
          url: 'https://archiveofourown.org/users/me/bookmarks',
        );
      final WebViewPageSource reader = WebViewPageSource(
        channel: browser,
        pollInterval: Duration.zero,
        gate: RequestGate(minimumGap: Duration.zero),
        onAnswer:
            (int status, Map<String, String> headers, String url, String body) {
          sample = recorder.capture(
            status: status,
            headers: headers,
            finalUrl: url,
            body: body,
          );
        },
      );

      // A 403 challenge is a stop, not a sign-in problem. The diagnosis still
      // gets the answer itself, and it says "challenge".
      await expectLater(
        reader
            .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
        throwsA(isA<Ao3Challenge>()),
      );
      expect(sample.kind, Ao3AnswerKind.challenge);
    });
  });
}
