/// Reads pages from AO3 with the saved session.
///
/// The app has no API key and AO3 has no official API, so this reads the same
/// pages a browser reads. Every request goes through [RequestGate], which keeps
/// one request at a time and at least 5 seconds between them.
///
/// The session cookie is read through a function, so this class never stores
/// it. Nothing here posts anything to AO3.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../auth/session.dart';
import 'ao3_answer.dart';
import 'ao3_page_cache.dart';
import 'ao3_queue_source.dart';
import 'page_source.dart';
import 'request_gate.dart';

/// Talks to AO3. Tests give it a fake [http.Client].
class Ao3Client implements Ao3QueueSource, Ao3FormPoster {
  Ao3Client({
    required Future<Ao3Session?> Function() session,
    http.Client? httpClient,
    RequestGate? gate,
    String userAgent = kUserAgent,
    Duration timeout = const Duration(seconds: 60),
    Ao3PageCache? cache,
    this.onResponse,
  })  : _session = session,
        _http = httpClient ?? http.Client(),
        gate = gate ?? RequestGate(),
        _userAgent = userAgent,
        _timeout = timeout,
        cache = cache ?? Ao3PageCache();

  /// The address of AO3, without a trailing slash.
  static const String kBase = 'https://archiveofourown.org';

  /// AO3 asks each app to say who it is. No other header is needed.
  static const String kUserAgent = 'FicTracker/1.2.0 '
      '(+https://github.com/lizziewyott-debug/fic-tracker; '
      'personal AO3 bookmark tracker; one request at a time)';

  /// Called with every answer, before the app decides what it is. A diagnosis
  /// sets it for one request, then clears it.
  void Function(
    int status,
    Map<String, String> headers,
    String finalUrl,
    String body,
  )? onResponse;

  final Future<Ao3Session?> Function() _session;
  final http.Client _http;
  final String _userAgent;
  final Duration _timeout;

  @override

  /// The shared queue. One gate per app, so two screens cannot both ask AO3.
  @override
  final RequestGate gate;

  /// Pages kept for a short time, so a page already read is not read again.
  final Ao3PageCache cache;

  @override
  void clearCache() => cache.clear();

  /// Stops further requests, for example when I press Pause and Cancel.
  void cancel() => gate.cancel();

  /// Lets requests run again after a pause.
  void resume() => gate.reset();

  void close() => _http.close();

  /// Errors that already say what went wrong must not be wrapped again.
  static bool _isKnownError(Object error) =>
      error is Ao3RequestCancelled ||
      error is Ao3RateLimited ||
      error is Ao3NeedsSignIn ||
      error is Ao3NotFound ||
      error is Ao3Blocked ||
      error is Ao3Challenge ||
      error is Ao3SessionLimit ||
      error is Ao3NetworkError;

  /// A check or a block stops the request before anything else reads it.
  void _guardAnswer(
    int status,
    Map<String, String> headers,
    String body,
    Uri uri,
  ) {
    final Ao3AnswerKind kind = Ao3AnswerReader.kindOf(
      status: status,
      headers: headers,
      body: body,
      finalUrl: uri.toString(),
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
  }

  @override
  Future<String> pageOfPath(String path) {
    final String clean = path.startsWith('/') ? path : '/$path';
    return page(Uri.parse('$kBase$clean'));
  }

  @override
  Future<String> page(Uri uri) async {
    if (!uri.host.contains('archiveofourown.org')) {
      throw Ao3NetworkError('Not an AO3 address: $uri');
    }

    final String? saved = cache.get(uri);
    if (saved != null) {
      return saved;
    }

    final Ao3Session? session = await _session();
    final String cookie =
        session != null && session.isSignedIn ? session.cookie : '';

    final http.Response response;
    try {
      response = await gate.run<http.Response>(() {
        return _http.get(
          uri,
          headers: <String, String>{
            'user-agent': _userAgent,
            'accept': 'text/html,application/xhtml+xml',
            if (cookie.isNotEmpty) 'cookie': cookie,
          },
        ).timeout(_timeout);
      });
    } on TimeoutException {
      throw const Ao3NetworkError('AO3 did not answer in time.');
    } on http.ClientException catch (error) {
      throw Ao3NetworkError('The request did not reach AO3: ${error.message}');
    } on Object catch (error) {
      if (_isKnownError(error)) {
        rethrow;
      }
      throw Ao3NetworkError('The request did not reach AO3: $error');
    }

    final String body = response.body;
    final int status = response.statusCode;
    onResponse?.call(status, response.headers, uri.toString(), body);

    _guardAnswer(status, response.headers, body, uri);

    if (status >= 200 && status < 300) {
      if (_looksLikeSignInPage(body, response)) {
        throw const Ao3NeedsSignIn(
            'AO3 asked for a sign-in. Please sign in again.');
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
          _retryAfter(response) ?? const Duration(seconds: 60);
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

  /// Reads one of AO3's own download files.
  ///
  /// The bytes are kept exactly as AO3 sent them, so a saved copy is always the
  /// author's file and nothing the app rebuilds.
  @override
  Future<Ao3File> file(Uri uri) async {
    if (!uri.host.contains('archiveofourown.org')) {
      throw Ao3NetworkError('Not an AO3 address: $uri');
    }

    final Ao3Session? session = await _session();
    final String cookie =
        session != null && session.isSignedIn ? session.cookie : '';

    final http.Response response;
    try {
      response = await gate.run<http.Response>(() {
        return _http.get(
          uri,
          headers: <String, String>{
            'user-agent': _userAgent,
            'accept':
                'application/epub+zip,application/pdf,application/octet-stream,text/html;q=0.8',
            if (cookie.isNotEmpty) 'cookie': cookie,
          },
        ).timeout(_timeout);
      });
    } on TimeoutException {
      throw const Ao3NetworkError('AO3 did not send the file in time.');
    } on Object catch (error) {
      if (_isKnownError(error)) {
        rethrow;
      }
      throw Ao3NetworkError('The file did not come from AO3: $error');
    }

    final int status = response.statusCode;
    if (status == 404) {
      throw Ao3NotFound(uri.toString());
    }
    if (status == 429 || status == 503) {
      final Duration wait =
          _retryAfter(response) ?? const Duration(seconds: 60);
      gate.recordBlock(
        reason: 'AO3 asked the app to try again later',
        askedWait: wait,
      );
      throw Ao3RateLimited(
        retryAfter: wait,
        message: 'AO3 asked the app to try again later.',
      );
    }
    if (status == 403) {
      // AO3 uses 403 both for a lost session and for "try again later". The
      // page decides which one it is, so a rate limit is never reported as a
      // sign-in problem and the wait is obeyed.
      final String text = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (Ao3AnswerReader.saysRetryLater(text)) {
        final Duration wait =
            _retryAfter(response) ?? const Duration(seconds: 60);
        gate.recordBlock(
          reason: 'AO3 asked the app to try again later',
          askedWait: wait,
        );
        throw Ao3RateLimited(
          retryAfter: wait,
          message: 'AO3 asked the app to try again later.',
        );
      }
    }
    if (status == 401 || status == 403) {
      throw const Ao3NeedsSignIn('AO3 did not accept the saved session.');
    }
    if (status < 200 || status >= 300) {
      throw Ao3NetworkError('AO3 answered with status $status.');
    }

    final Uint8List bytes = response.bodyBytes;
    final String? type = response.headers['content-type'];
    // An error or sign-in page arrives as HTML instead of a file.
    if (type != null && type.contains('text/html')) {
      final String text = utf8.decode(bytes, allowMalformed: true);
      if (_looksLikeSignInPage(text, response)) {
        throw const Ao3NeedsSignIn(
          'AO3 asked for a sign-in. Please sign in again.',
        );
      }
      if (Ao3AnswerReader.saysRetryLater(text)) {
        final Duration wait =
            _retryAfter(response) ?? const Duration(seconds: 60);
        gate.recordBlock(
          reason: 'AO3 asked the app to try again later',
          askedWait: wait,
        );
        throw Ao3RateLimited(
          retryAfter: wait,
          message: 'AO3 asked the app to try again later.',
        );
      }
    }

    return Ao3File(
      bytes: bytes,
      contentType: type,
      fileName: _fileName(response.headers['content-disposition']),
    );
  }

  /// Sends one form to AO3, with the saved session.
  ///
  /// This is used for one thing only: saving the tags on my own bookmark. The
  /// queue is the same one every read uses, so this waits its turn and keeps
  /// the 5 second gap. AO3's own answer decides the result: a sign-in page, a
  /// "retry later" and a missing bookmark each become their own problem type.
  @override
  Future<String> postForm(Uri uri, Map<String, String> fields) async {
    if (!uri.host.contains('archiveofourown.org')) {
      throw Ao3NetworkError('Not an AO3 address: $uri');
    }

    final Ao3Session? session = await _session();
    if (session == null || !session.isSignedIn) {
      throw const Ao3NeedsSignIn(
        'Please sign in to AO3 before changing a bookmark.',
      );
    }

    final http.Response response;
    try {
      response = await gate.run<http.Response>(() {
        return _http
            .post(
              uri,
              headers: <String, String>{
                'user-agent': _userAgent,
                'accept': 'text/html,application/xhtml+xml',
                'content-type': 'application/x-www-form-urlencoded',
                'cookie': session.cookie,
              },
              body: fields,
            )
            .timeout(_timeout);
      });
    } on TimeoutException {
      throw const Ao3NetworkError(
        'AO3 did not answer the change in time. Nothing was sent twice; try '
        'again.',
      );
    } on Object catch (error) {
      if (_isKnownError(error)) {
        rethrow;
      }
      throw Ao3NetworkError('The change did not reach AO3: $error');
    }

    final String body = response.body;
    final int status = response.statusCode;
    onResponse?.call(status, response.headers, uri.toString(), body);

    _guardAnswer(status, response.headers, body, uri);

    if (status >= 200 && status < 300) {
      if (_looksLikeSignInPage(body, response)) {
        throw const Ao3NeedsSignIn(
          'AO3 asked for a sign-in. Please sign in again.',
        );
      }
      return body;
    }

    if (status == 404) {
      throw Ao3NotFound(uri.toString());
    }

    if (status == 429 ||
        status == 503 ||
        (status == 403 && Ao3AnswerReader.saysRetryLater(body))) {
      final Duration wait =
          _retryAfter(response) ?? const Duration(seconds: 60);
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

    if (status == 422) {
      throw const Ao3NetworkError(
        'AO3 did not accept the change. Nothing was saved. Check the tags and '
        'try again.',
      );
    }

    throw Ao3NetworkError(
      'AO3 answered the change with status $status. Nothing was saved.',
    );
  }

  /// The file name AO3 suggests, if it said one.
  static String? _fileName(String? disposition) {
    if (disposition == null) {
      return null;
    }
    final RegExpMatch? quoted =
        RegExp(r'filename\*?=(?:UTF-8\x27\x27)?"?([^";]+)"?')
            .firstMatch(disposition);
    return quoted?.group(1)?.trim();
  }

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    try {
      return await page(uri);
    } on Ao3NotFound {
      return null;
    }
  }

  /// True for AO3's sign-in page: the session is gone or never existed.
  bool _looksLikeSignInPage(String body, http.Response response) {
    final Uri? finalUrl = response.request?.url;
    if (finalUrl != null && finalUrl.path.contains('/users/login')) {
      return true;
    }
    final bool hasUserField = body.contains('name="user[username]"');
    final bool hasPasswordField = body.contains('name="user[password]"');
    if (!hasUserField || !hasPasswordField) {
      return false;
    }
    // A signed-in page offers Log Out. The sign-in page does not.
    return !body.contains('/users/logout');
  }

  /// The wait AO3 asked for, from the Retry-After header.
  Duration? _retryAfter(http.Response response) {
    final String? raw = response.headers['retry-after'];
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    final int? seconds = int.tryParse(raw.trim());
    if (seconds != null) {
      return seconds < 0 ? Duration.zero : Duration(seconds: seconds);
    }
    final DateTime? when = DateTime.tryParse(raw.trim());
    if (when == null) {
      return null;
    }
    final Duration wait = when.difference(DateTime.now().toUtc());
    return wait.isNegative ? Duration.zero : wait;
  }
}
