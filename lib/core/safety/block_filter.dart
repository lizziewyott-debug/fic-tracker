/// Hiding works I asked not to see.
///
/// Hiding never deletes anything, on AO3 or in the library. It only keeps a
/// work out of the list until I turn hiding off.
library;

import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';

class BlockFilter {
  const BlockFilter({
    this.authors = const <String>{},
    this.tags = const <String>{},
    this.bookmarkTags = const <String>{},
    this.showBlocked = false,
  });

  static const BlockFilter none = BlockFilter();

  final Set<String> authors;

  /// Work tags I hid.
  final Set<String> tags;

  /// My bookmark tags I hid. Kept apart from [tags].
  final Set<String> bookmarkTags;

  /// True when I asked to see hidden works again.
  final bool showBlocked;

  bool get isEmpty => authors.isEmpty && tags.isEmpty && bookmarkTags.isEmpty;

  String _lower(String value) => value.trim().toLowerCase();

  bool isBlocked(Work work) {
    if (showBlocked) {
      return false;
    }
    final Set<String> names = authors.map(_lower).toSet();
    if (names.isNotEmpty) {
      for (final dynamic author in work.authors) {
        if (names.contains(_lower(author.name as String))) {
          return true;
        }
      }
    }
    final Set<String> words = tags.map(_lower).toSet();
    if (words.isNotEmpty) {
      for (final Tag tag in work.tags) {
        if (tag.kind.isWorkTag && words.contains(_lower(tag.name))) {
          return true;
        }
      }
    }
    final Set<String> bookmarkWords = bookmarkTags.map(_lower).toSet();
    if (bookmarkWords.isNotEmpty) {
      for (final Tag tag in work.tags) {
        if (tag.kind == TagKind.bookmark &&
            bookmarkWords.contains(_lower(tag.name))) {
          return true;
        }
      }
    }
    return false;
  }

  int countHidden(List<Work> works) => works.where(isBlocked).length;

  List<Work> apply(List<Work> works) {
    if (authors.isEmpty && tags.isEmpty && bookmarkTags.isEmpty) {
      return works;
    }
    return <Work>[
      for (final Work work in works)
        if (!isBlocked(work)) work,
    ];
  }
}

/// True when tags and the summary must stay hidden on the work page.
///
/// Spoiler control is a choice in Settings. It only hides the tags and the
/// summary of a work I have not started.
bool hideForSpoilers({
  required bool spoilersOn,
  required ReadingStatus status,
  required bool revealed,
}) =>
    spoilersOn &&
    !revealed &&
    (status == ReadingStatus.unread || status == ReadingStatus.toBeRead);
