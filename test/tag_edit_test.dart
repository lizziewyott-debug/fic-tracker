/// Tests for bookmark tag editing.
///
/// No network and no account: made-up AO3 pages and a fake page source. The
/// database is a real SQLite file in a temp folder.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/ao3/fetch/ao3_client.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:fic_tracker/core/ao3/parse/parsed.dart';
import 'package:fic_tracker/core/ao3/write/bookmark_edit_page.dart';
import 'package:fic_tracker/core/ao3/write/bookmark_tag_writer.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/tags/tag_edit_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_support.dart';

String sample(String name) =>
    File('test/fixtures/ao3/$name').readAsStringSync();

const String kSignInHtml = '<html><body>'
    '<form action="/users/login" method="post">'
    '<input name="user[username]"><input name="user[password]">'
    '</form></body></html>';

/// An AO3 reader that answers with made-up pages and records every request.
class _FakeSource implements Ao3PageSource, Ao3FormPoster {
  _FakeSource({String? html, this.pageError})
      : html = html ?? sample('bookmark_edit.html');

  String html;
  Object? pageError;
  final List<Uri> reads = <Uri>[];
  final List<(Uri, Map<String, String>)> posts = <(Uri, Map<String, String>)>[];

  @override
  Future<String> page(Uri uri) async {
    reads.add(uri);
    final Object? error = pageError;
    if (error != null) {
      throw error;
    }
    return html;
  }

  @override
  Future<String> pageOfPath(String path) => page(Uri.parse(path));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => page(uri);

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('A test does not download files.');

  @override
  Future<String> postForm(Uri uri, Map<String, String> fields) async {
    posts.add((uri, fields));
    return '<html><body><a href="/users/logout">Log Out</a></body></html>';
  }
}

Work makeWork({
  String bookmarkId = '9001',
  List<String> appTags = const <String>['comfort read'],
}) {
  return Work(
    id: 7,
    ao3Id: '1234567',
    title: 'The Lantern Keeper',
    bookmarkId: bookmarkId,
    tags: <Tag>[
      const Tag(name: 'Made Up Fandom', kind: TagKind.fandom, position: 0),
      for (int i = 0; i < appTags.length; i++)
        Tag(name: appTags[i], kind: TagKind.bookmark, position: 1 + i),
    ],
  );
}

void main() {
  group('the bookmark edit page', () {
    test('every field is read, with the form action made absolute', () {
      final BookmarkEditPage page = parseBookmarkEditPage(
        sample('bookmark_edit.html'),
        address: Uri.parse('https://archiveofourown.org/bookmarks/9001/edit'),
      );

      expect(page.authenticityToken, 'token-abc-123');
      expect(page.tagString, 'comfort read, slow burn');
      expect(page.tags, <String>['comfort read', 'slow burn']);
      expect(page.notes, 'Read this on the train.');
      expect(page.collections, 'Cozy Reads');
      expect(page.isPrivate, isTrue);
      expect(page.isRec, isFalse);
      expect(page.methodOverride, 'put');
      expect(page.action, 'https://archiveofourown.org/bookmarks/9001');
      expect(page.workTitle, 'The Lantern Keeper');
    });

    test('a sign-in page is refused with a plain reason', () {
      expect(
        () => parseBookmarkEditPage(kSignInHtml),
        throwsA(isA<Ao3ParseException>().having(
          (Ao3ParseException e) => e.message,
          'message',
          contains('sign-in'),
        )),
      );
    });

    test('a page that is not the form is refused, not half read', () {
      expect(
        () => parseBookmarkEditPage(
            '<html><body><p>Nothing here</p></body></html>'),
        throwsA(isA<Ao3ParseException>()),
      );
    });

    test('a tag line is split and joined without blanks or duplicates', () {
      expect(splitTagString(' a ,, b , A '), <String>['a', 'b']);
      expect(joinTagString(<String>['a', ' b ', '']), 'a, b');
    });
  });

  group('the writer', () {
    test('only the tag line is new, and every other field comes back as it was',
        () async {
      final _FakeSource source = _FakeSource();
      final BookmarkTagWriter writer = BookmarkTagWriter(source: source);
      final Work work = makeWork();

      final BookmarkEditPreview preview = await writer.prepare(
        work,
        wantedTags: <String>['slow burn', 'train book'],
      );
      await writer.save(preview);

      expect(source.posts, hasLength(1));
      final (Uri uri, Map<String, String> fields) = source.posts.single;
      expect(uri.toString(), 'https://archiveofourown.org/bookmarks/9001');
      expect(fields['bookmark[tag_string]'], 'slow burn, train book');
      expect(fields['authenticity_token'], 'token-abc-123');
      expect(fields['_method'], 'put');
      expect(fields['bookmark[bookmarker_notes]'], 'Read this on the train.');
      expect(fields['bookmark[collection_names]'], 'Cozy Reads');
      expect(fields['bookmark[private]'], '1');
      expect(
        fields.containsKey('bookmark[rec]'),
        isFalse,
        reason: 'an unchecked box must stay unchecked, so it is left out',
      );
      expect(
        fields.keys.where((String key) =>
            !key.startsWith('bookmark[') &&
            key != '_method' &&
            key != 'authenticity_token'),
        isEmpty,
        reason: 'nothing else may be sent to AO3',
      );
    });

    test('a difference between AO3 and the app is shown, with both lists',
        () async {
      final _FakeSource source = _FakeSource();
      final BookmarkTagWriter writer = BookmarkTagWriter(source: source);

      final BookmarkEditPreview preview = await writer.prepare(
        makeWork(appTags: <String>['comfort read']),
        wantedTags: <String>['comfort read', 'slow burn'],
      );

      expect(preview.hasConflict, isTrue);
      expect(preview.onAo3Tags, <String>['comfort read', 'slow burn']);
      expect(preview.inAppTags, <String>['comfort read']);
    });

    test('the same tags in a different letter case are not a conflict',
        () async {
      final _FakeSource source =
          _FakeSource(html: sample('bookmark_edit.html'));
      final BookmarkTagWriter writer = BookmarkTagWriter(source: source);

      final BookmarkEditPreview preview = await writer.prepare(
        makeWork(appTags: <String>['Comfort Read', 'Slow Burn']),
        wantedTags: <String>['comfort read'],
      );

      expect(preview.hasConflict, isFalse);
    });

    test('AO3 saying "retry later" is passed to the caller, not hidden',
        () async {
      final _FakeSource source = _FakeSource(
        pageError: const Ao3RateLimited(
          retryAfter: Duration(seconds: 90),
          message: 'AO3 asked the app to try again later.',
        ),
      );
      final BookmarkTagWriter writer = BookmarkTagWriter(source: source);

      await expectLater(
        writer.prepare(makeWork(), wantedTags: <String>['x']),
        throwsA(isA<Ao3RateLimited>()),
      );
      expect(source.posts, isEmpty, reason: 'a read that failed sends nothing');
    });

    test('a work without an AO3 bookmark is refused before any request', () {
      final _FakeSource source = _FakeSource();
      final BookmarkTagWriter writer = BookmarkTagWriter(source: source);

      expect(
        () => writer.prepare(makeWork(bookmarkId: ''), wantedTags: <String>[]),
        throwsA(isA<Ao3ParseException>()),
      );
      expect(source.reads, isEmpty);
    });
  });

  group('the AO3 client form post', () {
    Ao3Client clientWith(MockClient http, RequestGate gate) {
      return Ao3Client(
        httpClient: http,
        gate: gate,
        session: () async =>
            const Ao3Session(cookie: 'session=abc', username: 'tester'),
      );
    }

    test('sends a form with the cookie and refuses nothing else', () async {
      final List<Duration> waits = <Duration>[];
      final RequestGate gate = RequestGate(
        minimumGap: Duration.zero,
        sleep: (Duration d) async => waits.add(d),
      );
      late http.Request seen;
      final Ao3Client client = clientWith(
        MockClient((http.Request request) async {
          seen = request;
          return http.Response(
            '<html><body><a href="/users/logout">Log Out</a></body></html>',
            200,
          );
        }),
        gate,
      );

      await client.postForm(
        Uri.parse('https://archiveofourown.org/bookmarks/9001'),
        <String, String>{'bookmark[tag_string]': 'a, b'},
      );

      expect(seen.method, 'POST');
      expect(seen.headers['cookie'], 'session=abc');
      expect(seen.headers['content-type'], contains('x-www-form-urlencoded'));
      expect(seen.bodyFields, <String, String>{'bookmark[tag_string]': 'a, b'});
    });

    test('a 429 blocks the queue and is reported', () async {
      final List<Duration> waits = <Duration>[];
      final RequestGate gate = RequestGate(
        minimumGap: Duration.zero,
        sleep: (Duration d) async => waits.add(d),
      );
      final Ao3Client client = clientWith(
        MockClient((http.Request request) async =>
            http.Response('Retry later', 429, headers: <String, String>{
              'retry-after': '60',
            })),
        gate,
      );

      await expectLater(
        client.postForm(
          Uri.parse('https://archiveofourown.org/bookmarks/9001'),
          <String, String>{'bookmark[tag_string]': 'a'},
        ),
        throwsA(isA<Ao3RateLimited>()),
      );
      expect(gate.waitNeeded(), greaterThan(Duration.zero));
    });

    test('a sign-in page after the post means the session is gone', () async {
      final RequestGate gate = RequestGate(minimumGap: Duration.zero);
      final Ao3Client client = clientWith(
        MockClient(
            (http.Request request) async => http.Response(kSignInHtml, 200)),
        gate,
      );

      await expectLater(
        client.postForm(
          Uri.parse('https://archiveofourown.org/bookmarks/9001'),
          <String, String>{'bookmark[tag_string]': 'a'},
        ),
        throwsA(isA<Ao3NeedsSignIn>()),
      );
    });

    test('a 422 says the change was not saved', () async {
      final RequestGate gate = RequestGate(minimumGap: Duration.zero);
      final Ao3Client client = clientWith(
        MockClient((http.Request request) async => http.Response('no', 422)),
        gate,
      );

      await expectLater(
        client.postForm(
          Uri.parse('https://archiveofourown.org/bookmarks/9001'),
          <String, String>{'bookmark[tag_string]': 'a'},
        ),
        throwsA(isA<Ao3NetworkError>().having(
          (Ao3NetworkError e) => e.message,
          'message',
          contains('not accept'),
        )),
      );
    });

    test('a reader that only reads cannot save, and says so', () async {
      final BookmarkTagWriter writer =
          BookmarkTagWriter(source: _ReadOnlySource());
      final BookmarkEditPreview preview =
          await writer.prepare(makeWork(), wantedTags: <String>['a']);

      await expectLater(
        writer.save(preview),
        throwsA(isA<Ao3NetworkError>().having(
          (Ao3NetworkError e) => e.message,
          'message',
          contains('cannot send'),
        )),
      );
    });
  });

  group('the Windows browser form post', () {
    test('posts from inside the page and returns what AO3 said', () async {
      final _FakeBrowser browser = _FakeBrowser()
        ..answer = _browserAnswer(
          body: '<html><body><a href="/users/logout">Log Out</a></body></html>',
        );
      final WebViewPageSource source = _browserSource(browser);

      final String body = await source.postForm(
        Uri.parse('https://archiveofourown.org/bookmarks/9001'),
        <String, String>{
          'authenticity_token': 'token-abc-123',
          'bookmark[tag_string]': 'a, b',
        },
      );

      expect(body, contains('Log Out'));
      final String start = browser.scripts
          .firstWhere((String s) => s.contains("method: 'POST'"));
      expect(start, contains('credentials: \'include\''));
      expect(start, contains('token-abc-123'));
      expect(start, contains('tag_string'));
    });

    test('a "retry later" answer holds the queue and is reported', () async {
      final _FakeBrowser browser = _FakeBrowser()
        ..answer = _browserAnswer(
          body: 'Retry later',
          status: 429,
          retryAfter: '120',
        );
      final WebViewPageSource source = _browserSource(browser);

      await expectLater(
        source.postForm(
          Uri.parse('https://archiveofourown.org/bookmarks/9001'),
          <String, String>{'bookmark[tag_string]': 'a'},
        ),
        throwsA(isA<Ao3RateLimited>()),
      );
      expect(source.gate.waitNeeded(), greaterThan(Duration.zero));
    });
  });

  group('the waiting list and the history', () {
    late TestLibrary library;
    late TagEditStore store;

    setUp(() async {
      library = await TestLibrary.open();
      store = TagEditStore.fromAppDatabase(library.database);
    });

    tearDown(() async {
      await library.dispose();
    });

    test('a plan that fails stays waiting, with its reason', () async {
      final int id = await store.plan(
        bookmarkId: '9001',
        workId: 7,
        workTitle: 'The Lantern Keeper',
        before: <String>['a'],
        after: <String>['a', 'b'],
      );
      await store.markSending(id);
      await store.markFailed(id, 'The network was offline.');

      final List<PlannedTagEdit> waiting = await store.waiting();
      expect(waiting, hasLength(1));
      expect(waiting.single.state, TagEditState.failed);
      expect(waiting.single.error, 'The network was offline.');
      expect(waiting.single.after, <String>['a', 'b']);
    });

    test('planning the same bookmark twice leaves one plan', () async {
      await store.plan(
        bookmarkId: '9001',
        workTitle: 'One',
        before: <String>[],
        after: <String>['a'],
      );
      await store.plan(
        bookmarkId: '9001',
        workTitle: 'One',
        before: <String>[],
        after: <String>['a', 'b'],
      );

      final List<PlannedTagEdit> waiting = await store.waiting();
      expect(waiting, hasLength(1));
      expect(waiting.single.after, <String>['a', 'b']);
    });

    test('a saved change leaves the list and joins the history', () async {
      final int id = await store.plan(
        bookmarkId: '9001',
        workTitle: 'The Lantern Keeper',
        before: <String>['a'],
        after: <String>['a', 'b'],
      );
      await store.markSent(id);

      expect(await store.waiting(), isEmpty);
      final List<TagHistoryEntry> history = await store.history();
      expect(history, hasLength(1));
      expect(history.single.before, <String>['a']);
      expect(history.single.after, <String>['a', 'b']);
      expect(history.single.undone, isFalse);
    });

    test('undo plans the earlier tags and marks the history row', () async {
      final int id = await store.plan(
        bookmarkId: '9001',
        workTitle: 'The Lantern Keeper',
        before: <String>['a'],
        after: <String>['a', 'b'],
      );
      await store.markSent(id);
      final TagHistoryEntry entry = (await store.history()).single;

      final int undoId = await store.undo(entry);

      final List<PlannedTagEdit> waiting = await store.waiting();
      expect(waiting, hasLength(1));
      expect(waiting.single.id, undoId);
      expect(waiting.single.before, <String>['a', 'b']);
      expect(waiting.single.after, <String>['a']);
      expect((await store.history()).single.undone, isTrue);
    });

    test('nothing here talks to AO3', () async {
      // The store has no page source at all: this is the proof that a planned,
      // failed or undone change can never send itself.
      await store.plan(
        bookmarkId: '9001',
        workTitle: 'One',
        before: <String>[],
        after: <String>['a'],
      );
      expect(await store.waiting(), hasLength(1));
    });
  });
}

/// A browser that answers the scripts the Windows reader sends.
class _FakeBrowser implements Ao3BrowserChannel {
  final List<String> scripts = <String>[];
  Map<String, Object?>? answer;

  @override
  Future<String?> runScript(String script) async {
    scripts.add(script);
    if (script.contains("method: 'POST'")) {
      return 'started';
    }
    if (script.contains('__ficTrackerResult')) {
      final Map<String, Object?>? current = answer;
      return current == null ? null : jsonEncode(current);
    }
    return 'started';
  }

  @override
  Future<bool> isReady() async => true;

  @override
  Future<bool> ensureStarted() => isReady();

  @override
  Future<void> clearCookies() async {}
}

Map<String, Object?> _browserAnswer({
  required String body,
  int status = 200,
  String? retryAfter,
}) {
  return <String, Object?>{
    'status': status,
    'url': 'https://archiveofourown.org/bookmarks/9001',
    'retryAfter': retryAfter,
    'body': base64.encode(utf8.encode(body)),
  };
}

WebViewPageSource _browserSource(_FakeBrowser browser) {
  return WebViewPageSource(
    channel: browser,
    pollInterval: Duration.zero,
    timeout: const Duration(seconds: 5),
    gate: RequestGate(minimumGap: Duration.zero),
  );
}

/// A reader with no write path at all, like a reader used only for reading.
class _ReadOnlySource implements Ao3PageSource {
  @override
  Future<String> page(Uri uri) async => sample('bookmark_edit.html');

  @override
  Future<String> pageOfPath(String path) => page(Uri.parse(path));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => null;

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('A test does not download files.');
}
