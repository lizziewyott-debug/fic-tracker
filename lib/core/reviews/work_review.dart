/// My own review of one work: private, kept on this device, never posted.
///
/// A review holds my verdict, whether I would read the work again, what I
/// liked, what did not work for me, and star ratings with notes by category.
/// The rating out of 5 is the library's own rating, so it is one number
/// everywhere. The rest lives in one settings key, so a backup carries it and
/// the database does not change.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
import '../models/work.dart';
import '../settings/json_map_store.dart';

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

/// One thing I can rate in a review: plot, characters, prose, or a category
/// I add myself.
class ReviewCategory {
  const ReviewCategory({
    required this.id,
    required this.name,
    this.builtIn = false,
  });

  final String id;
  final String name;
  final bool builtIn;

  Map<String, Object?> toJson() => <String, Object?>{'id': id, 'name': name};

  static ReviewCategory? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = '${value['id'] ?? ''}'.trim();
    final String name = '${value['name'] ?? ''}'.trim();
    if (id.isEmpty || name.isEmpty) {
      return null;
    }
    return ReviewCategory(id: id, name: name);
  }

  @override
  bool operator ==(Object other) =>
      other is ReviewCategory &&
      other.id == id &&
      other.name == name &&
      other.builtIn == builtIn;

  @override
  int get hashCode => Object.hash(id, name, builtIn);
}

/// The categories every review starts with.
const List<ReviewCategory> kBuiltInReviewCategories = <ReviewCategory>[
  ReviewCategory(id: 'plot', name: 'Plot', builtIn: true),
  ReviewCategory(id: 'characters', name: 'Characters', builtIn: true),
  ReviewCategory(id: 'prose', name: 'Prose', builtIn: true),
];

/// The settings key that holds my own review categories.
const String kReviewCategoriesKey = 'review.categories';

/// The name to show for a category id. A category in [categories] wins; the
/// built-in three have English names; any other id is shown as it is.
String reviewCategoryName(
  String id, [
  List<ReviewCategory> categories = kBuiltInReviewCategories,
]) {
  for (final ReviewCategory category in categories) {
    if (category.id == id) {
      return category.name;
    }
  }
  for (final ReviewCategory category in kBuiltInReviewCategories) {
    if (category.id == id) {
      return category.name;
    }
  }
  return id;
}

/// My own categories for review ratings, on top of the built-in three.
class ReviewCategoryStore {
  ReviewCategoryStore(SettingsDao settings) : _settings = settings;

  final SettingsDao _settings;

  Future<List<ReviewCategory>> _custom() async {
    final String? raw = await _settings.read(kReviewCategoriesKey);
    if (raw == null || raw.trim().isEmpty) {
      return <ReviewCategory>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        return <ReviewCategory>[];
      }
      final List<ReviewCategory> result = <ReviewCategory>[];
      for (final Object? item in decoded) {
        final ReviewCategory? category = ReviewCategory.fromJson(item);
        if (category != null) {
          result.add(category);
        }
      }
      return result;
    } on Object {
      return <ReviewCategory>[];
    }
  }

  /// Built-in categories first, then mine in the order I added them.
  Future<List<ReviewCategory>> all() async =>
      <ReviewCategory>[...kBuiltInReviewCategories, ...await _custom()];

  Future<void> _saveCustom(List<ReviewCategory> custom) => _settings.write(
        kReviewCategoriesKey,
        jsonEncode(
            <Object?>[for (final ReviewCategory c in custom) c.toJson()]),
      );

  bool _sameName(String a, String b) =>
      a.trim().toLowerCase() == b.trim().toLowerCase();

  /// Adds a category. Empty or duplicate names are refused with null.
  Future<ReviewCategory?> add(String name) async {
    final String clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty) {
      return null;
    }
    final List<ReviewCategory> current = await all();
    if (current.any((ReviewCategory c) => _sameName(c.name, clean))) {
      return null;
    }
    final List<ReviewCategory> custom = await _custom();
    String id = 'custom-${DateTime.now().microsecondsSinceEpoch}';
    int suffix = 1;
    while (current.any((ReviewCategory c) => c.id == id)) {
      id = 'custom-${DateTime.now().microsecondsSinceEpoch}-${suffix++}';
    }
    final ReviewCategory category = ReviewCategory(
        id: id,
        name: clean.substring(0, clean.length > 60 ? 60 : clean.length));
    custom.add(category);
    await _saveCustom(custom);
    return category;
  }

  /// Changes the name of one of my own categories. The built-in three cannot
  /// be renamed. A duplicate or empty name leaves it as it was.
  Future<bool> rename(String id, String name) async {
    final String clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty) {
      return false;
    }
    final List<ReviewCategory> custom = await _custom();
    final int at = custom.indexWhere((ReviewCategory c) => c.id == id);
    if (at < 0) {
      return false;
    }
    final List<ReviewCategory> current = await all();
    if (current
        .any((ReviewCategory c) => c.id != id && _sameName(c.name, clean))) {
      return false;
    }
    custom[at] = ReviewCategory(
      id: id,
      name: clean.substring(0, clean.length > 60 ? 60 : clean.length),
    );
    await _saveCustom(custom);
    return true;
  }

  /// Removes one of my own categories and clears its stars and notes from
  /// every review. The built-in three stay.
  Future<bool> remove(String id) async {
    final List<ReviewCategory> custom = await _custom();
    final int at = custom.indexWhere((ReviewCategory c) => c.id == id);
    if (at < 0) {
      return false;
    }
    custom.removeAt(at);
    await _saveCustom(custom);
    await ReviewStore(_settings).clearCategory(id);
    return true;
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
    this.ratings = const <String, int>{},
    this.notes = const <String, String>{},
  });

  /// Null until I pick one.
  final ReviewVerdict? verdict;

  /// True for yes, false for no, null when I have not said.
  final bool? readAgain;

  final String liked;
  final String notWorked;

  /// When I last wrote in this review.
  final DateTime? writtenAt;

  /// My stars by category id, from 1 to 5.
  final Map<String, int> ratings;

  /// My note by category id.
  final Map<String, String> notes;

  bool get hasContent =>
      verdict != null ||
      readAgain != null ||
      liked.trim().isNotEmpty ||
      notWorked.trim().isNotEmpty ||
      ratings.isNotEmpty ||
      notes.values.any((String note) => note.trim().isNotEmpty);

  int? ratingFor(String categoryId) => ratings[categoryId];

  String noteFor(String categoryId) => notes[categoryId] ?? '';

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
    Map<String, int>? ratings,
    Map<String, String>? notes,
  }) {
    return WorkReview(
      verdict: verdict ?? this.verdict,
      readAgain: readAgain ?? this.readAgain,
      liked: liked ?? this.liked,
      notWorked: notWorked ?? this.notWorked,
      writtenAt: writtenAt ?? this.writtenAt,
      ratings: ratings ?? this.ratings,
      notes: notes ?? this.notes,
    );
  }

  /// A copy with one category's stars changed. Zero or null clears the stars.
  WorkReview withCategoryRating(String categoryId, int? stars) {
    final Map<String, int> next = <String, int>{...ratings};
    if (stars == null || stars <= 0) {
      next.remove(categoryId);
    } else {
      next[categoryId] = stars > 5 ? 5 : stars;
    }
    return copyWith(ratings: next);
  }

  /// A copy with one category's note changed. A blank note is removed.
  WorkReview withCategoryNote(String categoryId, String note) {
    final Map<String, String> next = <String, String>{...notes};
    if (note.trim().isEmpty) {
      next.remove(categoryId);
    } else {
      next[categoryId] = note;
    }
    return copyWith(notes: next);
  }

  /// A copy without one category's stars and note.
  WorkReview withoutCategory(String categoryId) {
    final Map<String, int> nextRatings = <String, int>{...ratings}
      ..remove(categoryId);
    final Map<String, String> nextNotes = <String, String>{...notes}
      ..remove(categoryId);
    return copyWith(ratings: nextRatings, notes: nextNotes);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'verdict': verdict?.name,
        'readAgain': readAgain,
        'liked': liked,
        'notWorked': notWorked,
        'writtenAt': writtenAt?.toUtc().millisecondsSinceEpoch,
        if (ratings.isNotEmpty)
          'ratings': <String, int>{
            for (final MapEntry<String, int> entry in ratings.entries)
              if (entry.value >= 1 && entry.value <= 5) entry.key: entry.value,
          },
        if (notes.values.any((String note) => note.trim().isNotEmpty))
          'notes': <String, String>{
            for (final MapEntry<String, String> entry in notes.entries)
              if (entry.value.trim().isNotEmpty) entry.key: entry.value,
          },
      };

  static WorkReview fromJson(Object? value) {
    if (value is! Map) {
      return const WorkReview();
    }
    String text(String key) {
      final Object? raw = value[key];
      return raw is String ? raw : '';
    }

    Map<String, int> ratings() {
      final Object? raw = value['ratings'];
      if (raw is! Map) {
        return const <String, int>{};
      }
      final Map<String, int> result = <String, int>{};
      for (final MapEntry<Object?, Object?> entry in raw.entries) {
        final Object? key = entry.key;
        final Object? stars = entry.value;
        if (key is String && stars is num) {
          final int value = stars.toInt();
          if (value >= 1 && value <= 5) {
            result[key] = value;
          }
        }
      }
      return result;
    }

    Map<String, String> notes() {
      final Object? raw = value['notes'];
      if (raw is! Map) {
        return const <String, String>{};
      }
      final Map<String, String> result = <String, String>{};
      for (final MapEntry<Object?, Object?> entry in raw.entries) {
        final Object? key = entry.key;
        final Object? text = entry.value;
        if (key is String && text is String && text.trim().isNotEmpty) {
          result[key] = text;
        }
      }
      return result;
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
      ratings: ratings(),
      notes: notes(),
    );
  }
}

/// Where my reviews are kept. The same key is in every backup and sync file.
const String kWorkReviewsKey = 'work.reviews';

class ReviewStore {
  ReviewStore(SettingsDao settings)
      : _map = JsonMapStore(settings, kWorkReviewsKey);

  final JsonMapStore _map;

  Future<Map<int, WorkReview>> all() async {
    final Map<String, Object?> data = await _map.read();
    final Map<int, WorkReview> result = <int, WorkReview>{};
    for (final MapEntry<String, Object?> entry in data.entries) {
      final int? id = int.tryParse(entry.key);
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
    await _map.write(raw);
  }

  /// Removes one category's stars and notes from every review, so a deleted
  /// category does not leave hidden data behind.
  Future<void> clearCategory(String categoryId) async {
    final Map<int, WorkReview> every = await all();
    bool changed = false;
    for (final MapEntry<int, WorkReview> entry in every.entries.toList()) {
      final WorkReview review = entry.value;
      if (!review.ratings.containsKey(categoryId) &&
          !review.notes.containsKey(categoryId)) {
        continue;
      }
      final WorkReview next = review.withoutCategory(categoryId);
      if (next.hasContent) {
        every[entry.key] = next;
      } else {
        every.remove(entry.key);
      }
      changed = true;
    }
    if (!changed) {
      return;
    }
    final Map<String, Object?> raw = <String, Object?>{
      for (final MapEntry<int, WorkReview> entry in every.entries)
        '${entry.key}': entry.value.toJson(),
    };
    await _map.write(raw);
  }

  /// Drops reviews whose work is no longer in the library. Nothing else is
  /// removed, and no work is deleted here.
  Future<void> prune(Set<int> liveWorkIds) => _map.prune(liveWorkIds);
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
/// The search looks at the title, the author, what I liked, what did not
/// work, and my category notes. No verdict chosen means every verdict.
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
              entry.review.notWorked.toLowerCase().contains(needle) ||
              entry.review.notes.values
                  .any((String note) => note.toLowerCase().contains(needle))))
        entry,
  ];
}
