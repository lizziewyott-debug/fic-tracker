/// Tests for reading status read from AO3 bookmark tags.
library;

import 'package:fic_tracker/core/ao3/parse/parsed.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/bookmark_mapper.dart';
import 'package:fic_tracker/core/sync/bookmark_status.dart';
import 'package:flutter_test/flutter_test.dart';

ParsedBookmark _bookmark(List<String> tags, {String id = '1'}) {
  return ParsedBookmark(
    workUrl: 'https://archiveofourown.org/works/$id',
    title: 'A Made-up Work',
    ao3Id: id,
    bookmarkTags: tags,
  );
}

void main() {
  group('reading status from AO3 bookmark tags', () {
    test('maps status tag names, including common spellings', () {
      expect(readingStatusFromBookmarkTags(<String>['Reading']),
          ReadingStatus.reading);
      expect(readingStatusFromBookmarkTags(<String>['currently-reading']),
          ReadingStatus.reading);
      expect(readingStatusFromBookmarkTags(<String>['Reread']),
          ReadingStatus.rereading);
      expect(readingStatusFromBookmarkTags(<String>['Re-reading']),
          ReadingStatus.rereading);
      expect(readingStatusFromBookmarkTags(<String>['re_read']),
          ReadingStatus.rereading);
      expect(readingStatusFromBookmarkTags(<String>['To Be Read']),
          ReadingStatus.toBeRead);
      expect(readingStatusFromBookmarkTags(<String>['TBR']),
          ReadingStatus.toBeRead);
      expect(
          readingStatusFromBookmarkTags(<String>['read']), ReadingStatus.read);
      expect(readingStatusFromBookmarkTags(<String>['Finished']),
          ReadingStatus.read);
      expect(readingStatusFromBookmarkTags(<String>['On Hold']),
          ReadingStatus.onHold);
      expect(readingStatusFromBookmarkTags(<String>['on-hold']),
          ReadingStatus.onHold);
      expect(readingStatusFromBookmarkTags(<String>['Dropped']),
          ReadingStatus.dropped);
      expect(readingStatusFromBookmarkTags(<String>['DNF']),
          ReadingStatus.dropped);
      expect(readingStatusFromBookmarkTags(<String>['Unread']),
          ReadingStatus.unread);
      expect(readingStatusFromBookmarkTags(<String>['Pending']),
          ReadingStatus.pending);
    });

    test('keeps unrelated bookmark tags out of the reading status', () {
      expect(
        readingStatusFromBookmarkTags(
            <String>['comfort read', 'favorite', 'rainy day']),
        isNull,
      );
      expect(readingStatusFromBookmarkTags(<String>[]), isNull);
    });

    test('a bookmark with more than one status tag uses the active one', () {
      expect(readingStatusFromBookmarkTags(<String>['Reading', 'Read']),
          ReadingStatus.reading);
      expect(readingStatusFromBookmarkTags(<String>['Reread', 'Reading']),
          ReadingStatus.rereading);
      expect(readingStatusFromBookmarkTags(<String>['On Hold', 'To Be Read']),
          ReadingStatus.onHold);
      expect(readingStatusFromBookmarkTags(<String>['Read', 'Unread']),
          ReadingStatus.read);
    });

    test('the status tag is added after the tags already on AO3', () {
      expect(
        withStatusTag(
            <String>['comfort read', 'slow burn'], ReadingStatus.reading),
        <String>['comfort read', 'slow burn', 'Reading'],
      );
      expect(withStatusTag(<String>[], ReadingStatus.toBeRead),
          <String>['To Be Read']);
    });

    test('a bookmark that already has a status tag is left alone', () {
      expect(
        withStatusTag(
            <String>['comfort read', 'On Hold'], ReadingStatus.reading),
        isNull,
      );
      expect(withStatusTag(<String>['Read'], ReadingStatus.read), isNull);
    });
  });

  group('BookmarkMapper uses AO3 bookmark tags for reading status', () {
    const BookmarkMapper mapper = BookmarkMapper();

    test('a new work takes the status named by its bookmark tag', () {
      expect(
          mapper.newFromBookmark(_bookmark(<String>['Reread'])).readingStatus,
          ReadingStatus.rereading);
      expect(
          mapper.newFromBookmark(_bookmark(<String>['favorite'])).readingStatus,
          ReadingStatus.unread);
    });

    test('marked for later stays To Be Read unless the tag names a status', () {
      expect(
          mapper
              .newFromBookmark(_bookmark(<String>[]), markedForLater: true)
              .readingStatus,
          ReadingStatus.toBeRead);
      expect(
          mapper
              .newFromBookmark(_bookmark(<String>['Read']),
                  markedForLater: true)
              .readingStatus,
          ReadingStatus.read);
    });

    test('merge updates from AO3 and keeps my status when AO3 has no tag', () {
      final Work first = mapper.newFromBookmark(_bookmark(<String>['Reading']));
      final Work manual = first.copyWith(readingStatus: ReadingStatus.dropped);

      final Work synced = mapper.merge(manual, _bookmark(<String>['Reading']));
      expect(synced.readingStatus, ReadingStatus.reading,
          reason: 'the AO3 bookmark tag is the source of truth');

      final Work noTag = mapper.merge(synced, _bookmark(<String>['favorite']));
      expect(noTag.readingStatus, ReadingStatus.reading,
          reason: 'no status tag means leave the reading status alone');
    });

    test('merge keeps the status named by my tags when a conflict keeps mine',
        () {
      final Work first =
          mapper.newFromBookmark(_bookmark(<String>['favorite']));
      final Work mine = first.copyWith(tags: <Tag>[
        const Tag(name: 'favorite', kind: TagKind.bookmark, position: 0),
        const Tag(name: 'Reading', kind: TagKind.bookmark, position: 1),
      ]);

      final Work merged =
          mapper.merge(mine, _bookmark(<String>['favorite', 'slow burn']));

      expect(merged.bookmarkTags.map((Tag tag) => tag.name),
          <String>['favorite', 'Reading']);
      expect(merged.readingStatus, ReadingStatus.reading,
          reason: 'the status comes from the bookmark tags the app keeps');
    });
  });
}
