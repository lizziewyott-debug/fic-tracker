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
}
