/// Reading pages from AO3, one request at a time.
///
/// MASTER_PROMPT.md rules:
/// - one request at a time across the whole app;
/// - at least 5 seconds between requests;
/// - obey "retry later".
///
/// Every part of the app that reads AO3 goes through [Ao3PageSource], so the
/// rules live in one place and no screen can break them.
library;

import 'dart:typed_data';

/// AO3 showed a Cloudflare check instead of the page.
///
/// The app cannot pass a check and must not try. It stops and tells me, so I
/// can finish the check in the built-in browser myself.
class Ao3Challenge implements Exception {
  const Ao3Challenge([this.url, this.message]);

  final String? url;
  final String? message;

  @override
  String toString() =>
      'Ao3Challenge(${message ?? 'AO3 asked for a check in the browser'})';
}

/// AO3 refused the request without asking for a check or a sign-in.
///
/// The app waits longer each time and never treats this as a deleted fic.
class Ao3Blocked implements Exception {
  const Ao3Blocked([this.message]);

  final String? message;

  @override
  String toString() => 'Ao3Blocked(${message ?? 'AO3 refused the request'})';
}

/// AO3 asked the app to slow down and try again later.
class Ao3RateLimited implements Exception {
  const Ao3RateLimited({this.retryAfter, this.message});

  /// How long AO3 asked the app to wait, when it said.
  final Duration? retryAfter;
  final String? message;

  @override
  String toString() => 'Ao3RateLimited(${message ?? 'retry later'})';
}

/// The saved AO3 session is gone or expired. The app must ask me to sign in.
class Ao3NeedsSignIn implements Exception {
  const Ao3NeedsSignIn([this.message]);

  final String? message;

  @override
  String toString() => 'Ao3NeedsSignIn(${message ?? 'please sign in again'})';
}

/// AO3 no longer shows this page.
class Ao3NotFound implements Exception {
  const Ao3NotFound([this.url]);

  final String? url;

  @override
  String toString() => 'Ao3NotFound(${url ?? ''})';
}

/// The request did not reach AO3, or the answer was not an HTML page.
class Ao3NetworkError implements Exception {
  const Ao3NetworkError(this.message);

  final String message;

  @override
  String toString() => 'Ao3NetworkError: $message';
}

/// One file from AO3: the bytes, and what AO3 said about them.
class Ao3File {
  const Ao3File({required this.bytes, this.contentType, this.fileName});

  final Uint8List bytes;
  final String? contentType;

  /// The name AO3 suggests, from the Content-Disposition header.
  final String? fileName;

  int get length => bytes.length;
}

/// A reader that can also send the one form the app may send.
///
/// The only form is the tag change on my own bookmark, after I confirm it. It
/// is a separate interface on purpose: a reader that only reads (a test, or a
/// screen that must not write) simply does not have it, and the app refuses the
/// change instead of sending it.
abstract class Ao3FormPoster {
  /// Sends one form to AO3. Goes through the same queue as every read, so it is
  /// still one request at a time, at least 5 seconds apart.
  Future<String> postForm(Uri uri, Map<String, String> fields);
}

/// A reader that loads the page in the signed-in built-in browser and reads
/// the page that is shown, like the page-by-page import does.
///
/// The app uses this for bookmarks and history pages, so it reads exactly what
/// the signed-in browser shows and never copies a cookie into another client.
abstract class Ao3ShownPageSource {
  /// Loads [uri] in the signed-in browser and returns the shown page's HTML.
  Future<String> shownPage(Uri uri);
}

/// Reads AO3 pages. One implementation talks to AO3; tests use a fake.
abstract class Ao3PageSource {
  /// Reads one page. Waits for the 5 second gap and the single-request rule.
  ///
  /// Throws [Ao3RateLimited] when AO3 says "retry later",
  /// [Ao3NeedsSignIn] when the page needs a session,
  /// [Ao3NotFound] for a missing page and [Ao3NetworkError] for the rest.
  Future<String> page(Uri uri);

  /// Reads a path on AO3, for example `/users/me/bookmarks?page=2`.
  Future<String> pageOfPath(String path);

  /// Reads a work page and treats "not found" as a deleted work.
  Future<String?> maybeMissingPage(Uri uri);

  /// Reads one download from AO3.
  ///
  /// This is the work's own EPUB, PDF, MOBI, AZW3 or HTML file. It goes through
  /// the same queue as a page read: one request at a time, 5 seconds apart.
  ///
  /// The default refuses, so a page source used only for reading pages (in a
  /// test, for example) needs no download code.
  Future<Ao3File> file(Uri uri) async {
    throw const Ao3NetworkError(
      'This AO3 reader cannot download files.',
    );
  }
}
