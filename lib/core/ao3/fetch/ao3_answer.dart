/// What an AO3 answer is, read in one place for every platform.
///
/// Both readers use this: the plain client and the built-in browser. The order
/// matters. A Cloudflare check can arrive as 403, 503 or even a normal 200
/// page, so it is looked for first. "Retry later" is looked for before a plain
/// block, because AO3 uses both words and status 403 for it.
library;

/// The kinds of answer AO3 can give a signed-in reader.
enum Ao3AnswerKind {
  /// A normal AO3 page, signed in.
  page,

  /// A Cloudflare check, which a person must finish in the built-in browser.
  challenge,

  /// "Retry later": 429, or 503 with those words.
  rateLimited,

  /// A block, such as 403 without "retry later".
  blocked,

  /// AO3 wants a sign-in again.
  signIn,

  /// The page is gone.
  notFound,

  /// Something else, such as a server error.
  other,
}

/// The first wait after a Cloudflare check. Each block in a row doubles it,
/// up to 8 hours, through the request gate.
///
/// A check is not something the app can pass, and asking again in a loop only
/// makes it worse. The app stops and tells me instead.
const Duration kChallengeWait = Duration(minutes: 15);

class Ao3AnswerReader {
  const Ao3AnswerReader._();

  static Ao3AnswerKind kindOf({
    required int status,
    required Map<String, String> headers,
    required String body,
    String finalUrl = '',
  }) {
    final String text = body.toLowerCase();
    final String challengeFlag = (headers['cf-mitigated'] ?? '').toLowerCase();
    if (challengeFlag == 'challenge' || isChallenge(text)) {
      return Ao3AnswerKind.challenge;
    }
    if (status == 429 || saysRetryLater(text)) {
      return Ao3AnswerKind.rateLimited;
    }
    if (status == 401) {
      return Ao3AnswerKind.signIn;
    }
    if (status == 404) {
      return Ao3AnswerKind.notFound;
    }
    if (status == 403 || status == 1020 || isBlockPage(text)) {
      return Ao3AnswerKind.blocked;
    }
    if (status >= 200 && status < 300) {
      if (isSignInPage(text, finalUrl)) {
        return Ao3AnswerKind.signIn;
      }
      return Ao3AnswerKind.page;
    }
    return Ao3AnswerKind.other;
  }

  /// True for a Cloudflare check page, whatever its status code.
  static bool isChallenge(String text) {
    final String body = text.toLowerCase();
    return body.contains('cf-chl') ||
        body.contains('challenge-platform') ||
        body.contains('__cf_chl') ||
        body.contains('just a moment...') ||
        body.contains('enable javascript and cookies to continue') ||
        body.contains('checking your browser before accessing');
  }

  static bool isBlockPage(String text) {
    final String body = text.toLowerCase();
    return body.contains('you have been blocked') ||
        body.contains('access denied') ||
        body.contains('error 1020') ||
        body.contains('attention required');
  }

  static bool saysRetryLater(String text) {
    final String body = text.toLowerCase();
    return body.contains('retry later') || body.contains('try again later');
  }

  /// AO3's sign-in page: the session is gone or was never there.
  static bool isSignInPage(String text, String finalUrl) {
    if (finalUrl.contains('/users/login')) {
      return true;
    }
    final bool hasUserField = text.contains('name="user[username]"');
    final bool hasPasswordField = text.contains('name="user[password]"');
    if (!hasUserField || !hasPasswordField) {
      return false;
    }
    // A signed-in page offers Log Out. The sign-in page does not.
    return !text.contains('/users/logout');
  }
}
