/// Tests for reading a file through the built-in browser on Windows.
///
/// The browser hands the file over as base64 text, in pieces. These tests use a
/// fake browser that answers exactly the way the real script does, so a mistake
/// in the hand-over shows up here instead of on a Windows machine.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:flutter_test/flutter_test.dart';

/// A browser that answers like the real one: base64 in a string, with the byte
/// length and the base64 length both reported.
class FakeBrowser implements Ao3BrowserChannel {
  FakeBrowser({
    required this.bytes,
    this.contentType = 'application/epub+zip',
    this.url = 'https://archiveofourown.org/downloads/1/story.epub',
    this.status = 200,
    this.reportBodyLength = true,
  });

  final Uint8List bytes;
  final String contentType;
  final String url;
  final int status;

  /// False stands for an answer that does not say how long the body is.
  final bool reportBodyLength;

  String? _body;

  @override
  Future<bool> isReady() async => true;

  @override
  Future<bool> ensureStarted() => isReady();

  @override
  Future<void> clearCookies() async {}

  @override
  Future<String?> runScript(String script) async {
    if (script.contains('fetch(')) {
      _body = base64.encode(bytes);
      return 'started';
    }
    if (script.contains('JSON.stringify')) {
      if (_body == null) {
        return null;
      }
      return jsonEncode(<String, Object?>{
        'error': null,
        'status': status,
        'url': url,
        'contentType': contentType,
        'disposition': 'attachment; filename="story.epub"',
        'retryAfter': null,
        'size': bytes.length,
        'bodyLength': reportBodyLength ? _body!.length : 0,
        'ready': true,
      });
    }
    if (script.contains('f.body.length')) {
      return '${_body!.length}';
    }
    final RegExpMatch? piece =
        RegExp(r'substr\((\d+), (\d+)\)').firstMatch(script);
    if (piece != null) {
      final String body = _body ?? '';
      final int offset = int.parse(piece.group(1)!);
      final int length = int.parse(piece.group(2)!);
      if (offset >= body.length) {
        return '';
      }
      final int end =
          offset + length > body.length ? body.length : offset + length;
      return body.substring(offset, end);
    }
    if (script.contains('__ficTrackerFile = null')) {
      _body = null;
      return 'null';
    }
    return null;
  }
}

void main() {
  WebViewPageSource sourceFor(FakeBrowser browser) => WebViewPageSource(
        channel: browser,
        pollInterval: Duration.zero,
      );

  test('a file longer than one piece arrives whole', () async {
    // 500,000 bytes is more than one 400,000 character piece of base64.
    final Uint8List bytes = Uint8List.fromList(
      List<int>.generate(500000, (int i) => i % 251),
    );
    final Ao3File file = await sourceFor(FakeBrowser(bytes: bytes))
        .file(Uri.parse('https://archiveofourown.org/downloads/1/story.epub'));

    expect(file.bytes.length, bytes.length);
    expect(file.bytes, bytes);
    expect(file.fileName, 'story.epub');
  });

  test('a file still arrives when the answer gives no body length', () async {
    final Uint8List bytes = Uint8List.fromList(
      List<int>.generate(120000, (int i) => i % 97),
    );
    final Ao3File file = await sourceFor(
      FakeBrowser(bytes: bytes, reportBodyLength: false),
    ).file(Uri.parse('https://archiveofourown.org/downloads/1/story.epub'));

    expect(file.bytes, bytes);
  });

  test('AO3\'s own HTML file is accepted', () async {
    final Uint8List bytes = Uint8List.fromList(
      utf8.encode(
          '<html><body><h1>Chapter One</h1><p>Made up.</p></body></html>'),
    );
    final Ao3File file = await sourceFor(
      FakeBrowser(bytes: bytes, contentType: 'text/html; charset=utf-8'),
    ).file(Uri.parse('https://archiveofourown.org/downloads/1/story.html'));

    expect(utf8.decode(file.bytes), contains('Chapter One'));
  });

  test('an empty file is handed over, so the app can say it is empty',
      () async {
    final Ao3File file = await sourceFor(FakeBrowser(bytes: Uint8List(0)))
        .file(Uri.parse('https://archiveofourown.org/downloads/1/story.epub'));

    expect(file.bytes, isEmpty);
  });

  test('a sign-in page is not handed over as a file', () async {
    final FakeBrowser browser = FakeBrowser(
      bytes: Uint8List.fromList(utf8.encode('<html>sign in</html>')),
      contentType: 'text/html; charset=utf-8',
      url: 'https://archiveofourown.org/users/login?restricted=true',
    );

    expect(
      () => sourceFor(browser).file(
          Uri.parse('https://archiveofourown.org/downloads/1/story.epub')),
      throwsA(isA<Ao3NeedsSignIn>()),
    );
  });

  test('a file that is not on AO3 is refused', () async {
    expect(
      () => sourceFor(FakeBrowser(bytes: Uint8List(4)))
          .file(Uri.parse('https://example.invalid/story.epub')),
      throwsA(isA<Ao3NetworkError>()),
    );
  });
}
