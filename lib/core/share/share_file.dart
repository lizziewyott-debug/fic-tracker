/// A small file I can send a friend: a list of works, and only the fields I
/// tick.
///
/// The file is plain JSON text with a format name and a version. It holds no
/// password, no session, no database, no backup, no log and no folder path.
/// Only the fields I tick leave this device, and nothing is sent anywhere
/// automatically.
library;

import 'dart:convert';

import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../reviews/work_review.dart';

/// The name in every share file, so a wrong file is refused at once.
const String kShareFormat = 'fic-tracker-share';

/// The version this build writes and can read.
const int kShareVersion = 1;

/// The first part of the file name.
const String kShareFileNamePrefix = 'fic-tracker-share';

/// One field a work can carry into a share file.
enum ShareField {
  title('Title'),
  author('Author'),
  link('AO3 link and id'),
  tags('Tags'),
  summary('Summary'),
  rating('My rating'),
  labels('My labels'),
  review('My review');

  const ShareField(this.label);

  final String label;

  /// True for the fields that are on when the screen opens. My notes and my
  /// review are off, because they are mine.
  bool get onByDefault =>
      this == ShareField.title ||
      this == ShareField.author ||
      this == ShareField.link;

  static ShareField? fromName(Object? value) {
    final String text = value?.toString() ?? '';
    for (final ShareField field in ShareField.values) {
      if (field.name == text) {
        return field;
      }
    }
    return null;
  }
}

/// A share file that cannot be read. The message is plain and shown as it is.
class ShareFileException implements Exception {
  const ShareFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One tag in a share file. The kind keeps a fandom apart from a label.
class ShareTag {
  const ShareTag({required this.name, required this.kind});

  final String name;
  final TagKind kind;

  Map<String, Object?> toJson() =>
      <String, Object?>{'name': name, 'kind': kind.dbValue};

  static ShareTag? fromJson(Object? value) {
    if (value is! Map<String, Object?>) {
      return null;
    }
    final String name = (value['name'] as String?)?.trim() ?? '';
    if (name.isEmpty) {
      return null;
    }
    return ShareTag(name: name, kind: TagKind.fromDb(value['kind']));
  }
}

/// My review, when I ticked it.
class ShareReview {
  const ShareReview({
    this.verdict,
    this.readAgain,
    this.liked = '',
    this.notWorked = '',
    this.writtenAt,
    this.ratings = const <String, int>{},
    this.notes = const <String, String>{},
  });

  final ReviewVerdict? verdict;
  final bool? readAgain;
  final String liked;
  final String notWorked;
  final DateTime? writtenAt;
  final Map<String, int> ratings;
  final Map<String, String> notes;

  bool get isEmpty =>
      verdict == null &&
      readAgain == null &&
      liked.trim().isEmpty &&
      notWorked.trim().isEmpty &&
      ratings.isEmpty &&
      notes.values.every((String note) => note.trim().isEmpty);

  WorkReview toReview() => WorkReview(
        verdict: verdict,
        readAgain: readAgain,
        liked: liked,
        notWorked: notWorked,
        writtenAt: writtenAt,
        ratings: ratings,
        notes: notes,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (verdict != null) 'verdict': verdict!.name,
        if (readAgain != null) 'readAgain': readAgain,
        if (liked.trim().isNotEmpty) 'liked': liked,
        if (notWorked.trim().isNotEmpty) 'notWorked': notWorked,
        if (writtenAt != null)
          'writtenAt': writtenAt!.toUtc().toIso8601String(),
        if (ratings.isNotEmpty) 'ratings': ratings,
        if (notes.values.any((String note) => note.trim().isNotEmpty))
          'notes': notes,
      };

  static ShareReview fromReview(WorkReview review) => ShareReview(
        verdict: review.verdict,
        readAgain: review.readAgain,
        liked: review.liked,
        notWorked: review.notWorked,
        writtenAt: review.writtenAt,
        ratings: review.ratings,
        notes: review.notes,
      );

  static ShareReview? fromJson(Object? value) {
    if (value is! Map<String, Object?>) {
      return null;
    }
    final Map<String, int> ratings = <String, int>{};
    final Object? rawRatings = value['ratings'];
    if (rawRatings is Map) {
      for (final MapEntry<Object?, Object?> entry in rawRatings.entries) {
        if (entry.key is String && entry.value is num) {
          final int stars = (entry.value! as num).toInt();
          if (stars >= 1 && stars <= 5) {
            ratings[entry.key! as String] = stars;
          }
        }
      }
    }
    final Map<String, String> notes = <String, String>{};
    final Object? rawNotes = value['notes'];
    if (rawNotes is Map) {
      for (final MapEntry<Object?, Object?> entry in rawNotes.entries) {
        if (entry.key is String &&
            entry.value is String &&
            (entry.value! as String).trim().isNotEmpty) {
          notes[entry.key! as String] = entry.value! as String;
        }
      }
    }
    return ShareReview(
      verdict: ReviewVerdict.fromName(value['verdict']),
      readAgain:
          value['readAgain'] is bool ? value['readAgain']! as bool : null,
      liked: (value['liked'] as String?) ?? '',
      notWorked: (value['notWorked'] as String?) ?? '',
      writtenAt: DateTime.tryParse((value['writtenAt'] as String?) ?? ''),
      ratings: ratings,
      notes: notes,
    );
  }
}

/// One work in a share file. A field that was not ticked is absent, so it
/// cannot be read by the friend.
class ShareEntry {
  const ShareEntry({
    this.title,
    this.author,
    this.ao3Id,
    this.url,
    this.summary,
    this.tags = const <ShareTag>[],
    this.rating,
    this.labels = const <String>[],
    this.review,
  });

  final String? title;
  final String? author;
  final String? ao3Id;
  final String? url;
  final String? summary;
  final List<ShareTag> tags;
  final int? rating;
  final List<String> labels;
  final ShareReview? review;

  /// The line the preview shows.
  String get label => (title ?? '').trim().isEmpty
      ? (url ?? 'A work with no title')
      : title!.trim();

  Map<String, Object?> toJson() => <String, Object?>{
        if (title != null) 'title': title,
        if (author != null) 'author': author,
        if (ao3Id != null) 'ao3Id': ao3Id,
        if (url != null) 'url': url,
        if (summary != null) 'summary': summary,
        if (tags.isNotEmpty)
          'tags': <Map<String, Object?>>[
            for (final ShareTag tag in tags) tag.toJson(),
          ],
        if (rating != null) 'rating': rating,
        if (labels.isNotEmpty) 'labels': labels,
        if (review != null) 'review': review!.toJson(),
      };

  /// True when the entry is safe to read: a real title is there, and a link
  /// or an AO3 id is text when the sender put one in.
  static bool isUsable(Map<String, Object?> map) {
    final Object? title = map['title'];
    if (title is! String || title.trim().isEmpty) {
      return false;
    }
    for (final String key in const <String>['url', 'ao3Id']) {
      final Object? value = map[key];
      if (value != null && value is! String) {
        return false;
      }
    }
    return true;
  }

  static ShareEntry fromJson(Map<String, Object?> map) {
    final List<ShareTag> tags = <ShareTag>[
      for (final Object? value
          in (map['tags'] as List<Object?>?) ?? const <Object?>[])
        if (ShareTag.fromJson(value) case final ShareTag tag) tag,
    ];
    final List<String> labels = <String>[
      for (final Object? value
          in (map['labels'] as List<Object?>?) ?? const <Object?>[])
        if (value is String && value.trim().isNotEmpty) value.trim(),
    ];
    return ShareEntry(
      title: _text(map['title']),
      author: _text(map['author']),
      ao3Id: _text(map['ao3Id']),
      url: _text(map['url']),
      summary: _text(map['summary']),
      tags: tags,
      rating: map['rating'] is num ? (map['rating']! as num).toInt() : null,
      labels: labels,
      review: ShareReview.fromJson(map['review']),
    );
  }
}

String? _text(Object? value) {
  if (value is! String) {
    return null;
  }
  final String clean = value.trim();
  return clean.isEmpty ? null : clean;
}

/// A whole share file.
class ShareFile {
  const ShareFile({
    required this.entries,
    this.fields = const <ShareField>{},
    this.createdAt,
    this.skippedBadEntries = 0,
  });

  final List<ShareEntry> entries;
  final Set<ShareField> fields;
  final DateTime? createdAt;

  /// Entries that were damaged and left out. They are never read.
  final int skippedBadEntries;

  int get count => entries.length;

  Map<String, Object?> toJson(String deviceName) => <String, Object?>{
        'format': kShareFormat,
        'version': kShareVersion,
        'createdAt': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
        'fields': <String>[for (final ShareField field in fields) field.name],
        'works': <Map<String, Object?>>[
          for (final ShareEntry entry in entries) entry.toJson(),
        ],
      };
}

/// Builds the text of a share file from the works I ticked.
///
/// Only the ticked fields are written. A field with no value is left out, so
/// an empty summary never looks like a summary.
String shareFileJson({
  required List<Work> works,
  required Set<ShareField> fields,
  Map<int, WorkReview> reviews = const <int, WorkReview>{},
  String deviceName = 'A friend',
  DateTime? now,
}) {
  final List<ShareEntry> entries = <ShareEntry>[];
  for (final Work work in works) {
    final WorkReview? review = work.id == null ? null : reviews[work.id!];
    final ShareReview? shared = review == null || review.hasContent == false
        ? null
        : ShareReview.fromReview(review);
    entries.add(ShareEntry(
      title: fields.contains(ShareField.title) ? work.title : null,
      author: fields.contains(ShareField.author) ? work.authorLine : null,
      ao3Id: fields.contains(ShareField.link) ? work.ao3Id : null,
      url: fields.contains(ShareField.link) ? work.workUrl : null,
      summary: fields.contains(ShareField.summary) ? work.summary : null,
      tags: fields.contains(ShareField.tags)
          ? <ShareTag>[
              for (final Tag tag in work.tags)
                ShareTag(name: tag.name, kind: tag.kind),
            ]
          : const <ShareTag>[],
      rating: fields.contains(ShareField.rating) ? work.personalRating : null,
      labels: fields.contains(ShareField.labels)
          ? <String>[for (final Tag tag in work.customLabels) tag.name]
          : const <String>[],
      review: fields.contains(ShareField.review) ? shared : null,
    ));
  }
  return const JsonEncoder.withIndent('  ').convert(
    ShareFile(
            entries: entries, fields: fields, createdAt: now ?? DateTime.now())
        .toJson(deviceName),
  );
}

/// Reads a share file. A file that is not a share file, or one from a newer
/// build, is refused with one plain line.
ShareFile decodeShareFile(String text) {
  final Object? data;
  try {
    data = jsonDecode(text);
  } on Object {
    throw const ShareFileException(
      'This is not a Fic Tracker share file. Ask your friend for the .json '
      'file they sent.',
    );
  }
  if (data is! Map<String, Object?> || data['format'] != kShareFormat) {
    throw const ShareFileException(
      'This is not a Fic Tracker share file. Ask your friend for the .json '
      'file they sent.',
    );
  }
  final int version =
      data['version'] is num ? (data['version']! as num).toInt() : 0;
  if (version > kShareVersion) {
    throw const ShareFileException(
      'This share file was made by a newer Fic Tracker. Update the app, then '
      'choose the file again.',
    );
  }
  final List<Object?> rawWorks =
      (data['works'] as List<Object?>?) ?? const <Object?>[];
  final List<ShareEntry> entries = <ShareEntry>[];
  int skipped = 0;
  for (final Object? value in rawWorks) {
    if (value is Map<String, Object?> && ShareEntry.isUsable(value)) {
      entries.add(ShareEntry.fromJson(value));
    } else {
      skipped++;
    }
  }
  if (skipped > 0 && entries.isEmpty) {
    throw const ShareFileException(
      'This share file has no work the app can read. Ask your friend to send '
      'it again.',
    );
  }
  final Set<ShareField> fields = <ShareField>{
    for (final Object? value
        in (data['fields'] as List<Object?>?) ?? const <Object?>[])
      if (ShareField.fromName(value) case final ShareField field) field,
  };
  return ShareFile(
    entries: entries,
    fields: fields,
    createdAt: DateTime.tryParse((data['createdAt'] as String?) ?? ''),
    skippedBadEntries: skipped,
  );
}
