/// What AO3 actually answered, kept as a sample.
///
/// This is for a diagnosis, not for a normal sync. One answer is captured, the
/// personal parts are replaced with plain words, and the rest is saved as a
/// JSON file. A test can then check the app's reading against the saved file
/// instead of asking AO3 again.
///
/// The samples hold no cookie, no password, no user name and no e-mail
/// address. Nothing here sends a request.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../fetch/ao3_answer.dart';

export '../fetch/ao3_answer.dart' show Ao3AnswerKind, Ao3AnswerReader;

/// One answer from AO3, with the personal parts removed.
class Ao3Sample {
  const Ao3Sample({
    required this.kind,
    required this.status,
    required this.headers,
    required this.finalUrl,
    required this.body,
    this.recordedAt,
    this.note,
  });

  final Ao3AnswerKind kind;
  final int status;

  /// Only a short, safe list of headers: type, server, wait and challenge flag.
  final Map<String, String> headers;

  /// The address that answered, without the query string.
  final String finalUrl;

  /// The page, with names and tokens replaced. Empty for a file answer.
  final String body;

  final DateTime? recordedAt;
  final String? note;

  Map<String, Object?> toJson() => <String, Object?>{
        'kind': kind.name,
        'status': status,
        'headers': headers,
        'finalUrl': finalUrl,
        'body': body,
        if (recordedAt != null) 'recordedAt': recordedAt!.toIso8601String(),
        if (note != null) 'note': note,
      };

  static Ao3Sample fromJson(Map<String, Object?> json) => Ao3Sample(
        kind: Ao3AnswerKind.values.firstWhere(
          (Ao3AnswerKind value) => value.name == json['kind'],
          orElse: () => Ao3AnswerKind.other,
        ),
        status: json['status'] is num ? (json['status']! as num).toInt() : 0,
        headers: <String, String>{
          for (final MapEntry<Object?, Object?> entry
              in (json['headers'] as Map<Object?, Object?>? ??
                      <Object?, Object?>{})
                  .entries)
            '${entry.key}': '${entry.value}',
        },
        finalUrl: '${json['finalUrl'] ?? ''}',
        body: '${json['body'] ?? ''}',
        recordedAt: DateTime.tryParse('${json['recordedAt'] ?? ''}'),
        note: json['note'] as String?,
      );
}

/// The headers worth keeping: no cookie, no token, no personal value.
const List<String> kSafeHeaders = <String>[
  'content-type',
  'server',
  'retry-after',
  'cf-mitigated',
  'cf-ray',
  'location',
  'date',
];

/// Replaces the personal parts of a page with plain words.
///
/// A sample may be shared in a bug report. It must not hold my name, my
/// e-mail, my session or a token that could still be used.
String redactAo3Page(String body) {
  String text = body;

  // Cookies and form tokens.
  text = text.replaceAllMapped(
    RegExp(r'(_otwarchive_session|cf_clearance)=[^;\s"&]+'),
    (Match m) => '${m.group(1)}=SAMPLE_SESSION',
  );
  text = text.replaceAllMapped(
    RegExp(r'(name="authenticity_token"[^>]*value=")[^"]*(")'),
    (Match m) => '${m.group(1)}REDACTED_TOKEN${m.group(2)}',
  );
  text = text.replaceAllMapped(
    RegExp(r'(name="csrf-token"\s+content=")[^"]*(")'),
    (Match m) => '${m.group(1)}REDACTED_TOKEN${m.group(2)}',
  );

  // E-mail addresses.
  text = text.replaceAll(
    RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
    'someone@example.invalid',
  );

  // The signed-in name in the AO3 header, and the name on a bookmark note.
  text = text.replaceAllMapped(
    RegExp(r'(<div id="greeting">)[\s\S]*?(</div>)', caseSensitive: false),
    (Match m) => '${m.group(1)}\n      <a href="/users/sample_reader">'
        'sample_reader</a>\n      <a href="/users/logout">Log Out</a>\n    '
        '${m.group(2)}',
  );

  // A private note is not part of the diagnosis.
  text = text.replaceAll(
    RegExp(r'<p class="message">[\s\S]*?</p>', caseSensitive: false),
    '<p class="message">[note removed]</p>',
  );

  // User names, but never the system pages.
  const Set<String> keep = <String>{
    'logout',
    'login',
    'password',
    'new',
    'sample_reader',
  };
  text = text.replaceAllMapped(
    RegExp(r'/users/([A-Za-z0-9_-]+)'),
    (Match m) =>
        keep.contains(m.group(1)) ? m.group(0)! : '/users/sample_reader',
  );
  // The words inside a user link are names too.
  text = text.replaceAllMapped(
    RegExp(r'(<a href="/users/sample_reader">)[^<]*(</a>)'),
    (Match m) => '${m.group(1)}sample_reader${m.group(2)}',
  );

  return text;
}

/// Saves a captured answer as one JSON sample, and reads it back.
class Ao3SampleRecorder {
  Ao3SampleRecorder({required this.folder});

  /// Where the samples go. The app uses a folder beside the library.
  final Directory folder;

  Ao3Sample? _last;

  /// The last answer, before it is saved.
  Ao3Sample? get last => _last;

  /// Takes one answer and keeps the safe parts. Returns what will be saved.
  Ao3Sample capture({
    required int status,
    required Map<String, String> headers,
    required String finalUrl,
    required String body,
    String? note,
  }) {
    final String safeUrl = _withoutQuery(finalUrl);
    final Map<String, String> safeHeaders = <String, String>{
      for (final MapEntry<String, String> entry in headers.entries)
        if (kSafeHeaders.contains(entry.key.toLowerCase()))
          entry.key.toLowerCase(): entry.value,
    };
    final String safeBody = redactAo3Page(body);
    _last = Ao3Sample(
      kind: Ao3AnswerReader.kindOf(
        status: status,
        headers: safeHeaders,
        body: safeBody,
        finalUrl: safeUrl,
      ),
      status: status,
      headers: safeHeaders,
      finalUrl: safeUrl,
      body: safeBody,
      recordedAt: DateTime.now(),
      note: note,
    );
    return _last!;
  }

  /// Writes the last answer as `<name>.json`. The file is made fresh, so an
  /// older sample with the same name is replaced.
  Future<File> save({required String name}) async {
    final Ao3Sample? sample = _last;
    if (sample == null) {
      throw StateError('Nothing was captured yet.');
    }
    await folder.create(recursive: true);
    final File file = File(p.join(folder.path, '${_safeName(name)}.json'));
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(sample.toJson()),
      flush: true,
    );
    return file;
  }

  /// Reads a saved sample.
  static Future<Ao3Sample> load(File file) async {
    final Object? decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('This is not an AO3 sample.');
    }
    return Ao3Sample.fromJson(decoded);
  }

  static String _safeName(String name) {
    final String clean = name.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '-');
    return clean.isEmpty ? 'ao3-sample' : clean;
  }

  static String _withoutQuery(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      return url;
    }
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    ).toString();
  }
}
