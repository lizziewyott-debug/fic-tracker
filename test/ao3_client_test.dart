/// Tests for the AO3 request gate and client. No network: a fake HTTP client.
library;

import 'package:fic_tracker/core/ao3/fetch/ao3_client.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const String kBookmarkHtml = '<html><body><h2>My bookmarks</h2>'
    '<a href="/users/logout">Log Out</a></body></html>';

const String kSignInHtml =
    '<html><body><form action="/users/login" method="post">'
    '<input name="user[username]"><input name="user[password]">'
    '</form></body></html>';

/// A gate that records each wait instead of waiting.
class _RecordingGate {
  _RecordingGate({Duration gap = const Duration(seconds: 5)}) {
    gate = RequestGate(
      minimumGap: gap,
      sleep: (Duration d) async => waits.add(d),
    );
  }

  final List<Duration> waits = <Duration>[];
  late final RequestGate gate;
}

Ao3Client _client({
  required http.Client httpClient,
  required RequestGate gate,
  String cookie = '',
}) {
  return Ao3Client(
    httpClient: httpClient,
    gate: gate,
    session: () async =>
        cookie.isEmpty ? null : Ao3Session(cookie: cookie, username: 'tester'),
  );
}

http.Client _answering(
  Future<http.Response> Function(http.Request request) handler,
) {
  return MockClient((http.Request request) => handler(request));
}

void main() {
  test('the first request waits nothing and the second waits 5 seconds',
      () async {
    final _RecordingGate recording = _RecordingGate();
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((_) async => http.Response(kBookmarkHtml, 200)),
    );

    await client
        .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks'));
    await client.page(
        Uri.parse('https://archiveofourown.org/users/me/bookmarks?page=2'));

    expect(recording.waits, hasLength(1));
    expect(recording.waits.single.inMilliseconds, greaterThan(4800));
    expect(recording.waits.single.inMilliseconds, lessThanOrEqualTo(5000));
  });

  test('only one request is in flight at a time', () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    int inFlight = 0;
    int maxInFlight = 0;
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((_) async {
        inFlight++;
        if (inFlight > maxInFlight) {
          maxInFlight = inFlight;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
        inFlight--;
        return http.Response(kBookmarkHtml, 200);
      }),
    );

    await Future.wait<void>(<Future<void>>[
      client.page(Uri.parse('https://archiveofourown.org/a')).then((_) {}),
      client.page(Uri.parse('https://archiveofourown.org/b')).then((_) {}),
      client.page(Uri.parse('https://archiveofourown.org/c')).then((_) {}),
    ]);

    expect(maxInFlight, 1);
  });

  test('requests keep the order they were asked in', () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    final List<String> order = <String>[];
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((http.Request request) async {
        order.add(request.url.path);
        return http.Response(kBookmarkHtml, 200);
      }),
    );

    await client.page(Uri.parse('https://archiveofourown.org/one'));
    await client.page(Uri.parse('https://archiveofourown.org/two'));
    await client.page(Uri.parse('https://archiveofourown.org/three'));

    expect(order, <String>['/one', '/two', '/three']);
  });

  test('a 429 with Retry-After blocks the next request for that long',
      () async {
    final _RecordingGate recording = _RecordingGate();
    bool limited = false;
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((_) async {
        if (!limited) {
          limited = true;
          return http.Response('Retry later', 429, headers: <String, String>{
            'retry-after': '120',
          });
        }
        return http.Response(kBookmarkHtml, 200);
      }),
    );

    await expectLater(
      client.page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
      throwsA(
        isA<Ao3RateLimited>().having(
          (Ao3RateLimited e) => e.retryAfter,
          'retryAfter',
          const Duration(seconds: 120),
        ),
      ),
    );

    await client
        .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks'));
    // A few milliseconds pass between AO3's answer and the next request, so the
    // wait is a touch under the full 120 seconds.
    expect(
      recording.waits.any((Duration d) => d.inSeconds >= 118),
      isTrue,
      reason: 'the gate must hold every request while AO3 says retry later, '
          'but the waits were ${recording.waits}',
    );
  });

  test('the AO3 retry-later page (503) counts as rate limited', () async {
    final _RecordingGate recording = _RecordingGate();
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering(
        (_) async => http.Response('<h1>Retry later</h1>', 503),
      ),
    );

    await expectLater(
      client.page(Uri.parse('https://archiveofourown.org/works/1')),
      throwsA(isA<Ao3RateLimited>()),
    );
    expect(recording.waits, isEmpty);
    expect(recording.gate.waitNeeded(), greaterThan(Duration.zero));
  });

  test('a missing work is Ao3NotFound, and null from maybeMissingPage',
      () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((_) async => http.Response('Not found', 404)),
    );

    await expectLater(
      client.page(Uri.parse('https://archiveofourown.org/works/9')),
      throwsA(isA<Ao3NotFound>()),
    );
    expect(
      await client
          .maybeMissingPage(Uri.parse('https://archiveofourown.org/works/9')),
      isNull,
    );
  });

  test('the sign-in page means the session is gone', () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((_) async => http.Response(kSignInHtml, 200)),
    );

    await expectLater(
      client.page(Uri.parse('https://archiveofourown.org/users/me/bookmarks')),
      throwsA(isA<Ao3NeedsSignIn>()),
    );
  });

  test('a normal signed-in page is not mistaken for the sign-in page',
      () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((_) async => http.Response(kBookmarkHtml, 200)),
    );

    final String body = await client
        .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks'));
    expect(body, contains('My bookmarks'));
  });

  test('a socket problem is Ao3NetworkError', () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering(
        (_) async => throw http.ClientException('no network'),
      ),
    );

    await expectLater(
      client.page(Uri.parse('https://archiveofourown.org/works/1')),
      throwsA(isA<Ao3NetworkError>()),
    );
  });

  test('the saved cookie is sent when signed in', () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    String? seen;
    final Ao3Client client = _client(
      gate: recording.gate,
      cookie: '_otwarchive_session=abc123',
      httpClient: _answering((http.Request request) async {
        seen = request.headers['cookie'];
        return http.Response(kBookmarkHtml, 200);
      }),
    );

    await client
        .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks'));
    expect(seen, '_otwarchive_session=abc123');

    seen = null;
    final _RecordingGate recording2 = _RecordingGate(gap: Duration.zero);
    final Ao3Client signedOut = _client(
      gate: recording2.gate,
      httpClient: _answering((http.Request request) async {
        seen = request.headers['cookie'];
        return http.Response(kBookmarkHtml, 200);
      }),
    );
    await signedOut
        .page(Uri.parse('https://archiveofourown.org/users/me/bookmarks'));
    expect(seen, isNull);
  });

  test('cancel stops the queue, and resume lets it work again', () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    int requests = 0;
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((_) async {
        requests++;
        return http.Response(kBookmarkHtml, 200);
      }),
    );

    client.cancel();
    await expectLater(
      client.page(Uri.parse('https://archiveofourown.org/works/1')),
      throwsA(isA<Ao3RequestCancelled>()),
    );
    expect(requests, 0);

    client.resume();
    await client.page(Uri.parse('https://archiveofourown.org/works/1'));
    expect(requests, 1);
  });

  test('pageOfPath makes a full AO3 address', () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    String? path;
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((http.Request request) async {
        path = request.url.toString();
        return http.Response(kBookmarkHtml, 200);
      }),
    );

    await client.pageOfPath('/users/me/bookmarks?page=3');
    expect(path, 'https://archiveofourown.org/users/me/bookmarks?page=3');
  });

  test('an address that is not AO3 is refused', () async {
    final _RecordingGate recording = _RecordingGate(gap: Duration.zero);
    final Ao3Client client = _client(
      gate: recording.gate,
      httpClient: _answering((_) async => http.Response(kBookmarkHtml, 200)),
    );

    await expectLater(
      client.page(Uri.parse('https://example.com/works/1')),
      throwsA(isA<Ao3NetworkError>()),
    );
  });
}
