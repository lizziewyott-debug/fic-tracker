/// Reads my reading status from my AO3 bookmark tags.
///
/// A bookmark tag such as "Reading", "Reread" or "To Be Read" is my own label
/// on AO3. Import and sync use the matching reading status, so AO3 is the
/// source. Other bookmark tags are ignored. When a bookmark has more than one
/// status tag, the most active one wins:
/// Re-reading, Reading, On Hold, Dropped, To Be Read, Read, Unread.
library;

import '../models/enums.dart';

/// Maps a normalised bookmark tag to the reading status it names.
const Map<String, ReadingStatus> _statusByTag = <String, ReadingStatus>{
  'unread': ReadingStatus.unread,
  'not read': ReadingStatus.unread,
  'to be read': ReadingStatus.toBeRead,
  'tbr': ReadingStatus.toBeRead,
  'to read': ReadingStatus.toBeRead,
  'want to read': ReadingStatus.toBeRead,
  'read later': ReadingStatus.toBeRead,
  'reading list': ReadingStatus.toBeRead,
  'reading': ReadingStatus.reading,
  'currently reading': ReadingStatus.reading,
  'reading now': ReadingStatus.reading,
  'started reading': ReadingStatus.reading,
  'read': ReadingStatus.read,
  'finished': ReadingStatus.read,
  'finished reading': ReadingStatus.read,
  'already read': ReadingStatus.read,
  'completed': ReadingStatus.read,
  'reread': ReadingStatus.rereading,
  're read': ReadingStatus.rereading,
  'rereading': ReadingStatus.rereading,
  're reading': ReadingStatus.rereading,
  'reading again': ReadingStatus.rereading,
  'on hold': ReadingStatus.onHold,
  'onhold': ReadingStatus.onHold,
  'paused': ReadingStatus.onHold,
  'taking a break': ReadingStatus.onHold,
  'dropped': ReadingStatus.dropped,
  'dnf': ReadingStatus.dropped,
  'did not finish': ReadingStatus.dropped,
  'didn t finish': ReadingStatus.dropped,
  'couldn t finish': ReadingStatus.dropped,
  'abandoned': ReadingStatus.dropped,
  'pending': ReadingStatus.pending,
};

const List<ReadingStatus> _priority = <ReadingStatus>[
  ReadingStatus.rereading,
  ReadingStatus.reading,
  ReadingStatus.onHold,
  ReadingStatus.dropped,
  ReadingStatus.toBeRead,
  ReadingStatus.read,
  ReadingStatus.unread,
  ReadingStatus.pending,
];

/// The reading status named by [bookmarkTags], or null when no tag names one.
ReadingStatus? readingStatusFromBookmarkTags(Iterable<String> bookmarkTags) {
  final Set<ReadingStatus> found = <ReadingStatus>{};
  for (final String tag in bookmarkTags) {
    final ReadingStatus? status = _statusByTag[_normalise(tag)];
    if (status != null) {
      found.add(status);
    }
  }
  for (final ReadingStatus status in _priority) {
    if (found.contains(status)) {
      return status;
    }
  }
  return null;
}

/// The bookmark tag name written to AO3 for [status].
String statusTagName(ReadingStatus status) => status.label;

/// Adds the tag for [status] to [currentTags] when no status tag is present.
///
/// Returns null when [currentTags] already has a status tag, so an existing
/// status on AO3 is never replaced or duplicated. The other tags stay in the
/// same order.
List<String>? withStatusTag(List<String> currentTags, ReadingStatus status) {
  if (readingStatusFromBookmarkTags(currentTags) != null) {
    return null;
  }
  final String tag = statusTagName(status);
  final List<String> result = currentTags
      .map((String name) => name.trim())
      .where((String name) => name.isNotEmpty)
      .toList();
  if (!result.any((String name) => name.toLowerCase() == tag.toLowerCase())) {
    result.add(tag);
  }
  return result;
}

String _normalise(String tag) =>
    tag.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
