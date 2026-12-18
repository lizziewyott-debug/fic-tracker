/// Builds a work with a new bookmark tag list, keeping other tags in place.
library;

import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../sync/bookmark_status.dart';

/// Replaces the bookmark tags on [work] with [names].
///
/// The reading status comes from [readingStatus] when given, otherwise from
/// the status named by [names]. Other tags keep their place.
Work workWithBookmarkTags(
  Work work,
  List<String> names, {
  ReadingStatus? readingStatus,
}) {
  final List<Tag> others =
      work.tags.where((Tag tag) => tag.kind != TagKind.bookmark).toList();
  int next = 0;
  for (final Tag tag in others) {
    if (tag.position >= next) {
      next = tag.position + 1;
    }
  }
  final List<Tag> tags = <Tag>[...others];
  for (final String name in names) {
    tags.add(Tag(name: name, kind: TagKind.bookmark, position: next++));
  }
  return work.copyWith(
    tags: tags,
    readingStatus: readingStatus ?? readingStatusFromBookmarkTags(names),
  );
}
