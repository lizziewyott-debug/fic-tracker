/// Reading AO3 pages through the built-in browser on Windows.
///
/// Why this exists: AO3's session cookie is HttpOnly, and webview_windows 0.4.0
/// cannot read cookies. So on Windows the app does not send a cookie with a
/// normal request. It asks the signed-in browser engine to read the page
/// instead: a `fetch` inside the AO3 page sends the session by itself.
///
/// The one-at-a-time rule and the 5 second gap still apply, because every read
/// goes through the same [RequestGate] as the plain HTTP client.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../auth/secure_session_store.dart';
import '../../auth/session.dart';
import 'ao3_answer.dart';
import 'ao3_page_cache.dart';
import 'ao3_queue_source.dart';
import 'page_source.dart';
import 'request_gate.dart';

/// The few browser calls this file needs.
///
/// A test passes a fake, so no real browser is needed to test the reader.
abstract class Ao3BrowserChannel {
  /// Runs one short script and gives back its text result, or null when the
  /// browser is not ready.
  Future<String?> runScript(String script);

  Future<bool> isReady();

  /// Deletes the browser's cookies, for Sign Out.
  Future<void> clearCookies();

  /// Starts the browser and leaves it on AO3. A channel that is always ready
  /// can keep this default.
  Future<bool> ensureStarted() => isReady();
}

/// A browser that can read the AO3 name shown in its signed-in page header.
abstract class Ao3BrowserIdentity {
  Future<String?> signedInName();
}

/// A browser channel that can load a page and show it, for the shown-page
/// reader. Kept apart so a simple test channel needs no page loading.
abstract class Ao3ShownPageChannel implements Ao3BrowserChannel {
  /// Loads [uri] in the browser and waits until the page is shown. Returns
  /// false when the page could not be loaded.
  Future<bool> openPage(Uri uri);

  /// Makes the current page visible for a person, without loading another
  /// page. Used to show a check or a block page.
  Future<void> present();
}

/// Reads AO3 pages inside the built-in browser.
class WebViewPageSource
    implements Ao3QueueSource, Ao3FormPoster, Ao3ShownPageSource {
  WebViewPageSource({
    required this.channel,
    RequestGate? gate,
    this.pollInterval = const Duration(milliseconds: 250),
    this.timeout = const Duration(seconds: 90),
    this.onAnswer,
    Ao3PageCache? cache,
  })  : gate = gate ?? RequestGate(),
        cache = cache ?? Ao3PageCache();

  /// The browser that runs the scripts.
  final Ao3BrowserChannel channel;

  @override

  /// The shared queue: one request at a time, 5 seconds apart.
  @override
  final RequestGate gate;

  /// Pages kept for a short time, so a page already read is not read again.
  final Ao3PageCache cache;

  @override
  void clearCache() => cache.clear();

  /// Called with every browser answer, before the app decides what it is. A
  /// diagnosis sets it for one request, then clears it.
  void Function(
    int status,
    Map<String, String> headers,
    String finalUrl,
    String body,
  )? onAnswer;

  /// How often the app looks for the answer.
  final Duration pollInterval;

  /// How long one page read may take before the app gives up.
  final Duration timeout;

  static const String site = 'https://archiveofourown.org';

  /// Stops further reads, for example when I press Cancel.
  void cancel() => gate.cancel();

  /// Lets reads happen again after a stop.
  void resume() => gate.reset();

  @override
  Future<String> pageOfPath(String path) {
    final String clean = path.startsWith('/') ? path : '/$path';
    return page(Uri.parse('$site$clean'));
  }

  @override
  Future<String> page(Uri uri) async {
    if (!isAo3Address(uri)) {
      throw Ao3NetworkError('Not an AO3 address: $uri');
    }
    final String? saved = cache.get(uri);
    if (saved != null) {
      return saved;
    }
    return gate.run<String>(() => _read(uri));
  }

  /// Loads [uri] in the signed-in browser and reads the shown page.
  ///
  /// This is the automatic import path for bookmarks and history: the browser
  /// itself navigates with its own session, exactly like the page-by-page
  /// import, and the app reads the page on screen.
  @override
  Future<String> shownPage(Uri uri) async {
    if (!isAo3Address(uri)) {
      throw Ao3NetworkError('Not an AO3 address: $uri');
    }
    return gate.run<String>(() => _readShown(uri));
  }

  /// The AO3 name from the signed-in browser page, when it can be read.
  ///
  /// This is a local check of the page already in the browser, not an extra
  /// AO3 request.
  Future<String?> signedInUsername() async {
    try {
      if (!await channel.isReady()) {
        return null;
      }
      final Object raw = channel;
      if (raw is! Ao3BrowserIdentity) {
        return null;
      }
      final String? name = await raw.signedInName();
      final String clean = name?.trim() ?? '';
      return clean.isEmpty ? null : clean;
    } on Object {
      return null;
    }
  }

  /// Makes the signed-in browser visible so a person can finish a check.
  Future<void> presentBrowser() async {
    final Object raw = channel;
    if (raw is Ao3ShownPageChannel) {
      try {
        await raw.present();
      } on Object {
        // Showing the page is a help, never a reason to fail the run.
      }
    }
  }

  Future<String> _readShown(Uri uri) async {
    if (!await channel.ensureStarted()) {
      throw const Ao3NetworkError(
        'The built-in browser is not ready yet. Open Fic Tracker again.',
      );
    }
    final Object raw = channel;
    if (raw is! Ao3ShownPageChannel) {
      throw const Ao3NetworkError(
        'This reader cannot show pages in the built-in browser.',
      );
    }
    final Ao3ShownPageChannel shownChannel = raw;
    final bool opened = await shownChannel.openPage(uri);
    if (!opened) {
      throw const Ao3NetworkError(
        'The built-in browser could not open the page. Open Fic Tracker again.',
      );
    }
    final Map<String, Object?> page = await _waitForShownPage();
    final String finalUrl =
        page['url'] is String ? page['url']! as String : uri.toString();
    final String body = page['html'] is String ? page['html']! as String : '';
    final Map<String, Object?> answer = <String, Object?>{
      'status': 200,
      'url': finalUrl,
      'body': base64.encode(utf8.encode(body)),
    };
    // A shown bookmarks page has no HTTP status for the app to read, so a
    // "retry later" page on the bookmarks address is the rate-limit sign.
    // Other shown pages keep their normal text, which may contain those words.
    final Uri? shownUri = Uri.tryParse(finalUrl);
    // A challenge, block, sign-in page or missing-page page has its own clear
    // answer. Any other page must be the exact page that was asked for.
    final Ao3AnswerKind kind = Ao3AnswerReader.kindOf(
      status: 200,
      headers: const <String, String>{},
      body: body,
      finalUrl: finalUrl,
    );
    if (kind != Ao3AnswerKind.challenge &&
        kind != Ao3AnswerKind.blocked &&
        kind != Ao3AnswerKind.signIn &&
        kind != Ao3AnswerKind.notFound &&
        (shownUri == null || !_sameShownPage(uri, shownUri))) {
      throw const Ao3NetworkError(
        'AO3 showed a different page than the one the app asked for. '
        'The import stopped. Nothing was changed.',
      );
    }
    final bool bookmarksPage = uri.path.contains('/bookmarks') &&
        shownUri != null &&
        shownUri.path.contains('/bookmarks') &&
        _sameShownPage(uri, shownUri);
    return _understand(uri, answer, shownBookmarksPage: bookmarksPage);
  }

  /// True when the shown page has the same AO3 user path and page number as
  /// the page the app asked for. A stale page from an earlier load is not
  /// accepted as the next page.
  static bool _sameShownPage(Uri requested, Uri shown) {
    if (shown.host.toLowerCase() != requested.host.toLowerCase()) {
      return false;
    }
    String cleanPath(String path) {
      final String lower = path.toLowerCase();
      return lower.length > 1 && lower.endsWith('/')
          ? lower.substring(0, lower.length - 1)
          : lower;
    }

    if (cleanPath(shown.path) != cleanPath(requested.path)) {
      return false;
    }
    int pageOf(Uri uri) {
      final int? page = int.tryParse(uri.queryParameters['page'] ?? '');
      return page == null || page < 1 ? 1 : page;
    }

    return pageOf(shown) == pageOf(requested);
  }

  /// Waits until the browser shows a finished AO3 page. The browser load has
  /// already finished; this also waits out a slow script or a redirect.
  Future<Map<String, Object?>> _waitForShownPage() async {
    final DateTime deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final String? raw = await channel.runScript(_shownPageScript);
      if (raw == null) {
        throw const Ao3NetworkError('The built-in browser closed.');
      }
      final String text = raw.trim();
      if (text.isNotEmpty && text != 'null' && text != 'undefined') {
        Object? decoded;
        try {
          decoded = jsonDecode(text);
        } on FormatException {
          decoded = null;
        }
        if (decoded is Map) {
          final Map<String, Object?> page = <String, Object?>{
            for (final MapEntry<Object?, Object?> entry in decoded.entries)
              '${entry.key}': entry.value,
          };
          final String url =
              page['url'] is String ? page['url']! as String : '';
          final String body =
              page['html'] is String ? page['html']! as String : '';
          final Uri? shown = Uri.tryParse(url);
          final bool atAo3 = shown != null &&
              (shown.host == 'archiveofourown.org' ||
                  shown.host.endsWith('.archiveofourown.org'));
          if (page['ready'] == true && atAo3 && body.isNotEmpty) {
            return page;
          }
        }
      }
      await Future<void>.delayed(pollInterval);
    }
    throw const Ao3NetworkError('AO3 did not show the page in time.');
  }

  /// Reads the shown page's address and HTML without changing it.
  static const String _shownPageScript = '''
(function () {
  try {
    var h = document.documentElement;
    if (!h) return null;
    return JSON.stringify({
      url: String(window.location.href),
      ready: document.readyState === 'complete',
      html: String(h.outerHTML)
    });
  } catch (e) {
    return null;
  }
})();
''';

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    try {
      return await page(uri);
    } on Ao3NotFound {
      return null;
    }
  }

  /// Reads one of AO3's own download files inside the built-in browser.
  ///
  /// The file comes back as base64 in pieces, because one very long script
  /// answer is slow and can be cut short. The pieces are joined and decoded, so
  /// the saved file is byte for byte what AO3 sent.
  @override
  Future<Ao3File> file(Uri uri) {
    if (!isAo3Address(uri)) {
      return Future<Ao3File>.error(Ao3NetworkError('Not an AO3 address: $uri'));
    }
    return gate.run<Ao3File>(() => _readFile(uri));
  }

  /// Sends one form inside the signed-in browser on Windows.
  ///
  /// The session cookie cannot be read out of this browser, so a change has to
  /// be made from inside the page, exactly like a read. It uses the same queue,
  /// so the 5 second rule holds, and the same answer reading, so a "retry
  /// later" or a lost session is reported the same way.
  @override
  Future<String> postForm(Uri uri, Map<String, String> fields) {
    if (!isAo3Address(uri)) {
      return Future<String>.error(
        Ao3NetworkError('Not an AO3 address: $uri'),
      );
    }
    return gate.run<String>(() => _post(uri, fields));
  }

  Future<String> _post(Uri uri, Map<String, String> fields) async {
    if (!await channel.ensureStarted()) {
      throw const Ao3NetworkError(
        'The built-in browser is not ready yet. Open Fic Tracker again.',
      );
    }
    final String? started = await channel.runScript(_postScript(uri, fields));
    if (started == null) {
      throw const Ao3NetworkError(
        'The built-in browser is not ready yet. Open Fic Tracker again.',
      );
    }
    final Map<String, Object?> answer = await _waitForAnswer();
    return _understand(uri, answer);
  }

  /// The script that sends the form from inside the AO3 page.
  ///
  /// The body is sent as a plain form, and the browser adds the session cookie
  /// itself because the request comes from AO3's own page.
  static String _postScript(Uri uri, Map<String, String> fields) {
    final String url = jsonEncode(uri.toString());
    final String body = jsonEncode(Uri(queryParameters: fields).query);
    final String token = jsonEncode(fields['authenticity_token'] ?? '');
    return '''
(function () {
  window.__ficTrackerResult = null;
  try {
    var headers = {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'text/html,application/xhtml+xml'
    };
    if ($token) { headers['X-CSRF-Token'] = $token; }
    fetch($url, {
      method: 'POST',
      credentials: 'include',
      redirect: 'follow',
      headers: headers,
      body: $body
    }).then(function (r) {
      return r.text().then(function (t) {
        window.__ficTrackerResult = {
          status: r.status,
          url: r.url,
          retryAfter: r.headers.get('retry-after'),
          body: btoa(unescape(encodeURIComponent(t)))
        };
      });
    }).catch(function (e) {
      window.__ficTrackerResult = {error: String(e && e.message ? e.message : e)};
    });
  } catch (e) {
    window.__ficTrackerResult = {error: String(e)};
  }
  return 'started';
})();
''';
  }

  /// How much base64 text is read from the browser in one go.
  static const int _chunk = 400000;

  Future<Ao3File> _readFile(Uri uri) async {
    if (!await channel.ensureStarted()) {
      throw const Ao3NetworkError(
        'The built-in browser is not ready yet. Open Fic Tracker again.',
      );
    }
    final String? started = await channel.runScript(_fileStartScript(uri));
    if (started == null) {
      throw const Ao3NetworkError(
        'The built-in browser is not ready yet. Open Fic Tracker again.',
      );
    }
    final Map<String, Object?> meta = await _waitForFileMeta();
    _understandFile(uri, meta);

    final int size = meta['size'] is num ? (meta['size']! as num).toInt() : 0;
    // The body is base64, so it is longer than the file. Read its own length, or
    // the last piece of the file is lost.
    int bodyLength =
        meta['bodyLength'] is num ? (meta['bodyLength']! as num).toInt() : 0;
    if (bodyLength <= 0) {
      final String? length = await channel.runScript(
        '(function(){var f=window.__ficTrackerFile;'
        "return (f&&typeof f.body==='string')?String(f.body.length):null;})();",
      );
      bodyLength = int.tryParse(length ?? '') ?? 0;
    }
    if (bodyLength <= 0 && size > 0) {
      throw const Ao3NetworkError(
        'The file did not arrive complete. Try the download again.',
      );
    }
    final StringBuffer base64Text = StringBuffer();
    for (int offset = 0; offset < bodyLength; offset += _chunk) {
      final String? part = await channel.runScript(
        '(function(){var f=window.__ficTrackerFile;'
        "if(!f||typeof f.body!=='string')return null;"
        'return f.body.substr($offset, $_chunk);})();',
      );
      if (part == null) {
        throw const Ao3NetworkError(
          'The built-in browser stopped while the file was arriving.',
        );
      }
      base64Text.write(part);
    }
    // Free the browser's memory: the file is in the app now.
    await channel.runScript('window.__ficTrackerFile = null;');

    Uint8List bytes;
    try {
      bytes = base64.decode(base64Text.toString());
    } on Object {
      throw const Ao3NetworkError(
        'The file did not arrive complete. Try the download again.',
      );
    }
    if (size > 0 && bytes.length != size) {
      throw const Ao3NetworkError(
        'The file did not arrive complete. Try the download again.',
      );
    }

    return Ao3File(
      bytes: bytes,
      contentType: meta['contentType'] as String?,
      fileName: _fileNameFrom(meta['disposition'] as String?),
    );
  }

  /// Looks for the browser's answer until the bytes are there, or time runs
  /// out. Large files take longer, so the wait is generous.
  Future<Map<String, Object?>> _waitForFileMeta() async {
    final DateTime deadline = DateTime.now().add(timeout * 4);
    while (DateTime.now().isBefore(deadline)) {
      final String? raw = await channel.runScript(_fileMetaScript);
      if (raw == null) {
        throw const Ao3NetworkError('The built-in browser closed.');
      }
      final String text = raw.trim();
      if (text.isEmpty || text == 'null' || text == 'undefined') {
        await Future<void>.delayed(pollInterval);
        continue;
      }
      Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        throw const Ao3NetworkError(
          'The built-in browser gave an answer the app could not read.',
        );
      }
      if (decoded is Map) {
        final Map<String, Object?> answer = <String, Object?>{
          for (final MapEntry<Object?, Object?> entry in decoded.entries)
            '${entry.key}': entry.value,
        };
        if (answer['error'] != null || answer['ready'] == true) {
          return answer;
        }
      }
      await Future<void>.delayed(pollInterval);
    }
    throw const Ao3NetworkError('AO3 did not send the file in time.');
  }

  /// Turns the browser's answer into a file, or into the right problem.
  void _understandFile(Uri uri, Map<String, Object?> answer) {
    final Object? error = answer['error'];
    if (error != null) {
      throw Ao3NetworkError('The file did not come from AO3: $error');
    }
    final int status =
        answer['status'] is num ? (answer['status']! as num).toInt() : 0;
    final String finalUrl =
        answer['url'] is String ? answer['url']! as String : uri.toString();
    final String? retryAfter =
        answer['retryAfter'] is String ? answer['retryAfter']! as String : null;

    if (status == 404) {
      throw Ao3NotFound(uri.toString());
    }
    if (status == 429 || status == 503) {
      final Duration wait =
          _parseRetryAfter(retryAfter) ?? const Duration(seconds: 60);
      gate.recordBlock(
        reason: 'AO3 asked the app to try again later',
        askedWait: wait,
      );
      throw Ao3RateLimited(
        retryAfter: wait,
        message: 'AO3 asked the app to try again later.',
      );
    }
    if (status == 401 || status == 403) {
      throw const Ao3NeedsSignIn('AO3 did not accept the saved session.');
    }
    if (status < 200 || status >= 300) {
      throw Ao3NetworkError('AO3 answered with status $status.');
    }
    if (finalUrl.contains('/users/login')) {
      // A sign-in page instead of a file: the session is gone. AO3's own HTML
      // file is a web page too, so a page is not refused here. The download
      // service looks at the bytes for a sign-in form.
      throw const Ao3NeedsSignIn(
        'AO3 asked for a sign-in. Please sign in again.',
      );
    }
  }

  static String? _fileNameFrom(String? disposition) {
    if (disposition == null) {
      return null;
    }
    final RegExpMatch? quoted = RegExp(
      r'filename\*?=(?:UTF-8\x27\x27)?"?([^";]+)"?',
    ).firstMatch(disposition);
    return quoted?.group(1)?.trim();
  }

  /// The script that starts a file read inside the AO3 page.
  static String _fileStartScript(Uri uri) {
    final String url = jsonEncode(uri.toString());
    return '''
(function () {
  window.__ficTrackerFile = null;
  try {
    fetch($url, {credentials: 'include', redirect: 'follow'}).then(function (r) {
      return r.arrayBuffer().then(function (buf) {
        var bytes = new Uint8Array(buf);
        var binary = '';
        var size = 0x8000;
        for (var i = 0; i < bytes.length; i += size) {
          binary += String.fromCharCode.apply(null, bytes.subarray(i, i + size));
        }
        var body = btoa(binary);
        window.__ficTrackerFile = {
          status: r.status,
          url: r.url,
          contentType: r.headers.get('content-type'),
          disposition: r.headers.get('content-disposition'),
          retryAfter: r.headers.get('retry-after'),
          size: bytes.length,
          bodyLength: body.length,
          body: body
        };
      });
    }).catch(function (e) {
      window.__ficTrackerFile = {error: String(e && e.message ? e.message : e)};
    });
  } catch (e) {
    window.__ficTrackerFile = {error: String(e)};
  }
  return 'started';
})();
''';
  }

  /// The script that reports progress, without the bytes themselves.
  static const String _fileMetaScript = '''
(function () {
  var f = window.__ficTrackerFile;
  if (!f) return null;
  return JSON.stringify({
    error: f.error || null,
    status: f.status || 0,
    url: f.url || '',
    contentType: f.contentType || null,
    disposition: f.disposition || null,
    retryAfter: f.retryAfter || null,
    size: f.size || 0,
    bodyLength: f.bodyLength || 0,
    ready: typeof f.body === 'string'
  });
})();
''';

  /// True for archiveofourown.org and its subdomains. Nothing else is read.
  static bool isAo3Address(Uri uri) {
    final String host = uri.host.toLowerCase();
    return host == 'archiveofourown.org' ||
        host.endsWith('.archiveofourown.org');
  }

  Future<String> _read(Uri uri) async {
    if (!await channel.ensureStarted()) {
      throw const Ao3NetworkError(
        'The built-in browser is not ready yet. Open Fic Tracker again.',
      );
    }
    final String? started = await channel.runScript(_startScript(uri));
    if (started == null) {
      throw const Ao3NetworkError(
        'The built-in browser is not ready yet. Open Fic Tracker again.',
      );
    }
    final Map<String, Object?> answer = await _waitForAnswer();
    return _understand(uri, answer);
  }

  /// Looks for the answer until the browser has one, or time runs out.
  Future<Map<String, Object?>> _waitForAnswer() async {
    final DateTime deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final String? raw = await channel.runScript(_pollScript);
      if (raw == null) {
        throw const Ao3NetworkError('The built-in browser closed.');
      }
      final String text = raw.trim();
      if (text.isEmpty || text == 'null' || text == 'undefined') {
        await Future<void>.delayed(pollInterval);
        continue;
      }
      Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        throw const Ao3NetworkError(
          'The built-in browser gave an answer the app could not read.',
        );
      }
      if (decoded is Map) {
        return <String, Object?>{
          for (final MapEntry<Object?, Object?> entry in decoded.entries)
            '${entry.key}': entry.value,
        };
      }
      await Future<void>.delayed(pollInterval);
    }
    throw const Ao3NetworkError('AO3 did not answer in time.');
  }

  /// Turns the browser's answer into a page, or into the right problem.
  String _understand(
    Uri uri,
    Map<String, Object?> answer, {
    bool shownBookmarksPage = false,
  }) {
    final Object? error = answer['error'];
    if (error != null) {
      throw Ao3NetworkError('The request did not reach AO3: $error');
    }

    final int status =
        answer['status'] is num ? (answer['status']! as num).toInt() : 0;
    final String finalUrl =
        answer['url'] is String ? answer['url']! as String : uri.toString();
    final String body = _decodeBody(answer['body']);
    final String? retryAfter =
        answer['retryAfter'] is String ? answer['retryAfter']! as String : null;
    onAnswer?.call(
      status,
      <String, String>{
        if (retryAfter != null) 'retry-after': retryAfter,
      },
      finalUrl,
      body,
    );
    // A Cloudflare check is never a page, whatever status it came with.
    final Ao3AnswerKind kind = Ao3AnswerReader.kindOf(
      status: status,
      headers: <String, String>{
        if (retryAfter != null) 'retry-after': retryAfter,
      },
      body: body,
      finalUrl: finalUrl,
    );
    if (kind == Ao3AnswerKind.challenge) {
      gate.recordBlock(
        reason: 'AO3 asked for a browser check',
        askedWait: kChallengeWait,
      );
      throw Ao3Challenge(uri.toString());
    }
    if (kind == Ao3AnswerKind.blocked && status != 401) {
      gate.recordBlock(reason: 'AO3 refused the request');
      throw const Ao3Blocked();
    }

    // A normal page can contain the words "try again later" in its story text.
    // Only a shown bookmarks page or a real rate-limit error answer counts.
    final bool realRateLimit = status == 429 ||
        status == 503 ||
        (status == 403 && Ao3AnswerReader.saysRetryLater(body));
    if (kind == Ao3AnswerKind.rateLimited &&
        (shownBookmarksPage || realRateLimit)) {
      final Duration wait =
          _parseRetryAfter(retryAfter) ?? const Duration(seconds: 60);
      gate.recordBlock(
        reason: 'AO3 asked the app to try again later',
        askedWait: wait,
      );
      throw Ao3RateLimited(
        retryAfter: wait,
        message: 'AO3 asked the app to try again later.',
      );
    }

    if (status >= 200 && status < 300) {
      if (kind == Ao3AnswerKind.signIn) {
        throw const Ao3NeedsSignIn(
          'AO3 asked for a sign-in. Please sign in again.',
        );
      }
      gate.recordSuccess();
      cache.put(uri, body);
      return body;
    }

    if (status == 404) {
      throw Ao3NotFound(uri.toString());
    }

    if (status == 429 ||
        status == 503 ||
        (status == 403 && Ao3AnswerReader.saysRetryLater(body))) {
      final Duration wait =
          _parseRetryAfter(retryAfter) ?? const Duration(seconds: 60);
      gate.recordBlock(
        reason: 'AO3 asked the app to try again later',
        askedWait: wait,
      );
      throw Ao3RateLimited(
        retryAfter: wait,
        message: 'AO3 asked the app to try again later.',
      );
    }

    if (status == 401 || status == 403) {
      throw const Ao3NeedsSignIn('AO3 did not accept the saved session.');
    }

    throw Ao3NetworkError('AO3 answered with status $status.');
  }

  /// The page body comes back as base64, so quotes and newlines survive.
  static String _decodeBody(Object? value) {
    if (value is! String || value.isEmpty) {
      return '';
    }
    try {
      return utf8.decode(base64.decode(value));
    } on Object {
      return '';
    }
  }

  static Duration? _parseRetryAfter(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    final String text = raw.trim();
    final int? seconds = int.tryParse(text);
    if (seconds != null) {
      return seconds < 0 ? Duration.zero : Duration(seconds: seconds);
    }
    final DateTime? when = DateTime.tryParse(text);
    if (when == null) {
      return null;
    }
    final Duration wait = when.difference(DateTime.now().toUtc());
    return wait.isNegative ? Duration.zero : wait;
  }

  /// The script that starts the read inside the AO3 page.
  static String _startScript(Uri uri) {
    final String url = jsonEncode(uri.toString());
    return '''
(function () {
  window.__ficTrackerResult = null;
  try {
    fetch($url, {
      credentials: 'include',
      redirect: 'follow',
      headers: {'Accept': 'text/html,application/xhtml+xml'}
    }).then(function (r) {
      return r.text().then(function (t) {
        window.__ficTrackerResult = {
          status: r.status,
          url: r.url,
          retryAfter: r.headers.get('retry-after'),
          body: btoa(unescape(encodeURIComponent(t)))
        };
      });
    }).catch(function (e) {
      window.__ficTrackerResult = {error: String(e && e.message ? e.message : e)};
    });
  } catch (e) {
    window.__ficTrackerResult = {error: String(e)};
  }
  return 'started';
})();
''';
  }

  /// Asks for the answer. This script only reads a value, so it returns at once.
  static const String _pollScript =
      'window.__ficTrackerResult ? JSON.stringify(window.__ficTrackerResult) : null';
}

/// The session on Windows.
///
/// There is no cookie for the app to keep: the signed-in browser engine holds
/// it. So this store keeps only the AO3 user name and the times, and reports
/// "signed in" while the browser still has its session. Nothing secret is kept
/// here, and no password is ever stored.
class Ao3BrowserSessionStore implements SessionStore {
  Ao3BrowserSessionStore({
    SecureKeyValueStore? storage,
    Ao3BrowserChannel? browser,
  })  : _storage = storage ?? const FlutterSecureKeyValueStore(),
        _browser = browser;

  final SecureKeyValueStore _storage;
  final Ao3BrowserChannel? _browser;

  /// Stands for "the browser has the session". It is never sent anywhere.
  static const String marker = 'built-in-browser';

  static const String _usernameKey = 'ao3.browser.username';
  static const String _savedAtKey = 'ao3.browser.savedAt';
  static const String _checkedAtKey = 'ao3.browser.checkedAt';

  @override
  Future<Ao3Session?> load() async {
    try {
      final String? username = await _storage.read(_usernameKey);
      if (username == null || username.trim().isEmpty) {
        return null;
      }
      final String? savedAt = await _storage.read(_savedAtKey);
      final String? checkedAt = await _storage.read(_checkedAtKey);
      return Ao3Session(
        cookie: marker,
        username: username,
        savedAt: savedAt == null ? null : DateTime.tryParse(savedAt),
        lastCheckedAt: checkedAt == null ? null : DateTime.tryParse(checkedAt),
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> save(Ao3Session session) async {
    final String? username = session.username;
    if (username == null || username.trim().isEmpty) {
      throw ArgumentError('The AO3 user name is needed on Windows.');
    }
    await _storage.write(_usernameKey, username.trim());
    final DateTime savedAt = session.savedAt ?? DateTime.now();
    await _storage.write(_savedAtKey, savedAt.toUtc().toIso8601String());
    final DateTime? checkedAt = session.lastCheckedAt;
    if (checkedAt == null) {
      try {
        await _storage.delete(_checkedAtKey);
      } on Object {
        // A missing key is not a problem.
      }
    } else {
      await _storage.write(_checkedAtKey, checkedAt.toUtc().toIso8601String());
    }
  }

  /// Sign Out: the browser cookies go and the name is deleted.
  @override
  Future<void> clear() async {
    for (final String key in <String>[
      _usernameKey,
      _savedAtKey,
      _checkedAtKey
    ]) {
      try {
        await _storage.delete(key);
      } on Object {
        // A missing key is not a problem.
      }
    }
    try {
      await _browser?.clearCookies();
    } on Object {
      // No browser, or it is already shut: nothing else to clear.
    }
  }
}
