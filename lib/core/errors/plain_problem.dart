/// Plain-language problems for every error the app shows.
///
/// Each problem says three things:
/// - what happened;
/// - what is safe;
/// - what to try.
///
/// Technical text from the system stays out of the message. A report can still
/// carry it for the person who chooses to send it.
library;

import '../i18n/strings.dart';

class PlainProblem {
  const PlainProblem({
    required this.whatHappened,
    required this.whatIsSafe,
    required this.whatToTry,
    this.details,
  });

  final String whatHappened;
  final String whatIsSafe;
  final String whatToTry;

  /// The original text, kept only for a report the person chooses to send.
  final String? details;

  /// The three parts as one short message.
  String get message => '$whatHappened $whatIsSafe $whatToTry';

  /// The parts for a report, with no library data.
  String get reportText => 'What happened: $whatHappened\n'
      'What is safe: $whatIsSafe\n'
      'What to try: $whatToTry';
}

/// Turns an error into plain words. It never includes system jargon in the
/// message shown on screen.
PlainProblem describeProblem(Object error, {String? action}) {
  final String type = error.runtimeType.toString();
  final String raw = error.toString().trim();
  final String lower = raw.toLowerCase();
  final String doing = action ?? tr('error.action.this_step');

  bool has(String word) => lower.contains(word);

  final bool network = type.contains('Socket') ||
      type.contains('Timeout') ||
      type.contains('Http') ||
      type.contains('Network') ||
      has('sockettexception') ||
      has('timeoutexception') ||
      has('failed host lookup') ||
      has('connection') && has('refused') ||
      has('could not reach');
  if (network) {
    return PlainProblem(
      whatHappened: tr('error.what.network'),
      whatIsSafe: tr('error.safe.library'),
      whatToTry: tr('error.try.connection'),
      details: raw,
    );
  }

  final bool file = type.contains('FileSystem') ||
      type.contains('PathNotFound') ||
      has('filenotfound') ||
      has('no such file') ||
      has('cannot open file') ||
      has('permission denied') ||
      has('os error') ||
      has('errno');
  if (file) {
    return PlainProblem(
      whatHappened: tr('error.what.file'),
      whatIsSafe: tr('error.safe.library'),
      whatToTry: tr('error.try.file'),
      details: raw,
    );
  }

  final bool data = type.contains('Format') ||
      type.contains('Json') ||
      has('formatexception') ||
      has('not valid json') ||
      has('unexpected character');
  if (data) {
    return PlainProblem(
      whatHappened: tr('error.what.file_contents'),
      whatIsSafe: tr('error.safe.library'),
      whatToTry: tr('error.try.file_contents'),
      details: raw,
    );
  }

  final bool library = type.contains('Database') ||
      has('databaseexception') ||
      has('sqlite') ||
      has('database is locked') ||
      has('no such table');
  if (library) {
    return PlainProblem(
      whatHappened: tr('error.what.library'),
      whatIsSafe: tr('error.safe.library'),
      whatToTry: tr('error.try.library'),
      details: raw,
    );
  }

  if (type.contains('BackupException')) {
    return PlainProblem(
      whatHappened: _plainPart(raw, fallback: tr('error.what.backup')),
      whatIsSafe: tr('error.safe.backup'),
      whatToTry: tr('error.try.backup'),
      details: raw,
    );
  }

  if (type.contains('UpdateException')) {
    return PlainProblem(
      whatHappened: _plainPart(raw, fallback: tr('error.what.update')),
      whatIsSafe: tr('error.safe.update'),
      whatToTry: tr('error.try.connection'),
      details: raw,
    );
  }

  if (type.contains('RollbackException')) {
    return PlainProblem(
      whatHappened: _plainPart(raw, fallback: tr('error.what.rollback')),
      whatIsSafe: tr('error.safe.backup'),
      whatToTry: tr('error.try.rollback'),
      details: raw,
    );
  }

  return PlainProblem(
    whatHappened: tr('error.what.generic', <String, String>{'value1': doing}),
    whatIsSafe: tr('error.safe.library'),
    whatToTry: tr('error.try.retry'),
    details: raw,
  );
}

/// Just the "what happened" sentence, for places that add their own safe and
/// try words.
String plainReason(Object error, {String? action}) =>
    describeProblem(error, action: action).whatHappened;

/// A message that already explains the problem in plain words, or null when it
/// holds technical parts that should stay out of the main message.
String _plainPart(String raw, {required String fallback}) {
  String text = raw.trim();
  // Drop a trailing technical bracket such as "(OS Error: ...)".
  text = text.replaceAll(
      RegExp(r'\s*\([^)]*(error|errno|exception)[^)]*\)\s*$',
          caseSensitive: false),
      '');
  final String lower = text.toLowerCase();
  final bool technical = lower.contains('exception') ||
      lower.contains('sqlite') ||
      lower.contains('os error') ||
      lower.contains('errno') ||
      lower.contains('status ') ||
      lower.contains('stack') ||
      lower.contains('null is not') ||
      lower.contains("type '") ||
      text.isEmpty ||
      text.length > 220;
  if (technical) {
    return fallback;
  }
  return text;
}
