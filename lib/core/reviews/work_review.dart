/// My own review of one work: private, kept on this device, never posted.
///
/// A review holds my verdict, whether I would read the work again, what I
/// liked, and what did not work for me. The rating out of 5 is the library's
/// own rating, so it is one number everywhere. The rest lives in one settings
/// key, so a backup carries it and the database does not change.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
import '../models/work.dart';

/// What I thought of a work, in my own words.
enum ReviewVerdict {
  loved('Loved it'),
  liked('Liked it'),
  fine('It was fine'),
  notForMe('Not for me');

  const ReviewVerdict(this.label);

  final String label;

  static ReviewVerdict? fromName(Object? value) {
    final String text = value?.toString() ?? '';
    for (final ReviewVerdict verdict in ReviewVerdict.values) {
      if (verdict.name == text) {
        return verdict;
      }
    }
    return null;
  }
}

/// One review. An empty review is no review, so a work I never wrote about is
/// left out of the Reviews screen and the export.
class WorkReview {
  const WorkReview({
    this.verdict,
    this.readAgain,
    this.liked = '',
    this.notWorked = '',
    this.writtenAt,
  });

  /// Null until I pick one.
  final ReviewVerdict? verdict;

  /// True for yes, false for no, null when I have not said.
  final bool? readAgain;

  final String liked;
  final String notWorked;

  /// When I last wrote in this review.
  final DateTime? writtenAt;

  bool get hasContent =>
      verdict != null ||
      readAgain != null ||
      liked.trim().isNotEmpty ||
      notWorked.trim().isNotEmpty;

  /// The first line of what I liked, or of what did not work.
  String get firstLine {
    for (final String text in <String>[liked, notWorked]) {
      final String clean = text.trim().replaceAll('\n', ' ');
      if (clean.isNotEmpty) {
        return clean;
      }
    }
    return '';
  }

  String get readAgainLabel {
    switch (readAgain) {
      case true:
        return 'I would read it again';
      case false:
        return 'I would not read it again';
      case null:
        return '';
    }
  }

  WorkReview copyWith({
    ReviewVerdict? verdict,
    bool? readAgain,
    String? liked,
    String? notWorked,
    DateTime? writtenAt,
  }) {
    return WorkReview(
      verdict: verdict ?? this.verdict,
      readAgain: readAgain ?? this.readAgain,
      liked: liked ?? this.liked,
      notWorked: notWorked ?? this.notWorked,
      writtenAt: writtenAt ?? this.writtenAt,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'verdict': verdict?.name,
        'readAgain': readAgain,
        'liked': liked,
        'notWorked': notWorked,
        'writtenAt': writtenAt?.toUtc().millisecondsSinceEpoch,
      };

  static WorkReview fromJson(Object? value) {
    if (value is! Map) {
      return const WorkReview();
    }
    String text(String key) {
      final Object? raw = value[key];
      return raw is String ? raw : '';
    }

    final Object? again = value['readAgain'];
    final Object? at = value['writtenAt'];
    return WorkReview(
      verdict: ReviewVerdict.fromName(value['verdict']),
      readAgain: again is bool ? again : null,
      liked: text('liked'),
      notWorked: text('notWorked'),
      writtenAt: at is int
          ? DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toLocal()
          : null,
    );
  }
}

/// Where my reviews are kept. The same key is in every backup.
const String kWorkReviewsKey = 'work.reviews';

class ReviewStore {
  ReviewStore(this._settings);

  final SettingsDao _settings;

  Future<Map<int, WorkReview>> all() async {
    final String? text = await _settings.read(kWorkReviewsKey);
    if (text == null || text.isEmpty) {
      return <int, WorkReview>{};
    }
    final Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      // A damaged line must never stop a screen from opening.
      return <int, WorkReview>{};
    }
    if (data is! Map) {
      return <int, WorkReview>{};
    }
    final Map<int, WorkReview> result = <int, WorkReview>{};
    for (final MapEntry<Object?, Object?> entry in data.entries) {
      final int? id = int.tryParse('${entry.key}');
      if (id == null) {
        continue;
      }
      final WorkReview review = WorkReview.fromJson(entry.value);
      if (review.hasContent) {
        result[id] = review;
      }
    }
    return result;
  }

  Future<WorkReview?> forWork(int workId) async => (await all())[workId];

  /// Saves one review. A review with nothing in it removes the entry, so the
  /// Reviews screen stays free of blank rows. The work itself is never touched.
  Future<void> save(int workId, WorkReview review) async {
    final Map<int, WorkReview> every = await all();
    if (review.hasContent) {
      every[workId] = review;
    } else {
      every.remove(workId);
    }
    final Map<String, Object?> raw = <String, Object?>{
      for (final MapEntry<int, WorkReview> entry in every.entries)
        '${entry.key}': entry.value.toJson(),
    };
    await _settings.write(kWorkReviewsKey, jsonEncode(raw));
  }
}

/// One review with the work it belongs to, for the Reviews screen.
class ReviewEntry {
  const ReviewEntry({required this.work, required this.review});

  final Work work;
  final WorkReview review;

  int? get workId => work.id;

  DateTime? get writtenAt => review.writtenAt;
}

/// Every review joined to its work, newest first.
///
/// A review whose work is not in the library any more is left out, because
/// there is nothing to open. Works with no review are left out too.
List<ReviewEntry> reviewEntries(
  List<Work> works,
  Map<int, WorkReview> reviews,
) {
  final List<ReviewEntry> entries = <ReviewEntry>[
    for (final Work work in works)
      if (work.id != null && reviews[work.id] != null)
        ReviewEntry(work: work, review: reviews[work.id]!),
  ];
  entries.sort((ReviewEntry a, ReviewEntry b) {
    final DateTime? left = a.writtenAt;
    final DateTime? right = b.writtenAt;
    if (left == null && right == null) {
      return a.work.title.toLowerCase().compareTo(b.work.title.toLowerCase());
    }
    if (left == null) {
      return 1;
    }
    if (right == null) {
      return -1;
    }
    return right.compareTo(left);
  });
  return entries;
}

/// The reviews that match my search and my verdict choices.
///
/// The search looks at the title, the author, what I liked and what did not
/// work. No verdict chosen means every verdict.
List<ReviewEntry> filterReviews(
  List<ReviewEntry> entries, {
  String search = '',
  Set<ReviewVerdict> verdicts = const <ReviewVerdict>{},
}) {
  final String needle = search.trim().toLowerCase();
  return <ReviewEntry>[
    for (final ReviewEntry entry in entries)
      if ((verdicts.isEmpty || verdicts.contains(entry.review.verdict)) &&
          (needle.isEmpty ||
              entry.work.title.toLowerCase().contains(needle) ||
              entry.work.authorLine.toLowerCase().contains(needle) ||
              entry.review.liked.toLowerCase().contains(needle) ||
              entry.review.notWorked.toLowerCase().contains(needle)))
        entry,
  ];
}
