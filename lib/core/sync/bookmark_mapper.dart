/// Turns AO3 page data into library works, without losing what I changed.
///
/// The rules from MASTER_PROMPT.md:
/// - AO3's own details update: title, summary, rating, language, words,
///   chapters, work status, last updated, series and the work's tags.
/// - AO3 bookmark tags set my reading status when a tag names one, for example
///   "Reading", "Reread" or "To Be Read". A bookmark with no status tag
///   leaves my reading status alone.
/// - My other details never change from a sync: my rating, dates, times read,
///   drop reasons, priority, my labels, my notes, favourite and hidden flags.
/// - AO3's bookmark note is kept apart from my own notes. My bookmark tags,
///   bookmark note and collections are never overwritten by a sync. When AO3's
///   bookmark tags or note changed too, both values are shown so I can choose.
library;

import 'dart:convert';

import '../ao3/parse/parsed.dart';
import '../models/author.dart';
import '../models/bookmark_conflict.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import 'bookmark_status.dart';

class BookmarkMapper {
  const BookmarkMapper();

  /// A work seen for the first time.
  Work newFromBookmark(
    ParsedBookmark bookmark, {
    ParsedWorkDetails? details,
    bool markedForLater = false,
    DateTime? now,
    String? source,
    int? importBatchId,
    DateTime? importBatchAt,
  }) {
    final DateTime stamp = now ?? DateTime.now();
    final String? ao3Note = _clean(bookmark.bookmarkNotes);
    final List<String> bookmarkTags = _cleanNames(bookmark.bookmarkTags);
    final ReadingStatus? tagStatus =
        readingStatusFromBookmarkTags(bookmarkTags);
    return Work(
      ao3Id: bookmark.ao3Id,
      title: _titleOf(bookmark, details),
      summary: details?.summary ?? bookmark.summary,
      workUrl: bookmark.workUrl.isEmpty ? null : bookmark.workUrl,
      rating: details?.rating,
      language: details?.language,
      wordCount: details?.wordCount ?? bookmark.wordCount,
      chaptersPosted: details?.chaptersPosted ?? bookmark.chaptersPosted,
      chaptersTotal: details?.chaptersTotal ?? bookmark.chaptersTotal,
      workStatus: _statusOf(
        details,
        bookmark.workStatusText,
        chaptersPosted: details?.chaptersPosted ?? bookmark.chaptersPosted,
        chaptersTotal: details?.chaptersTotal ?? bookmark.chaptersTotal,
      ),
      lastUpdated: details?.lastUpdated ?? bookmark.lastUpdated,
      seriesName: details?.seriesName ?? bookmark.seriesName,
      seriesUrl: details?.seriesUrl ?? bookmark.seriesUrl,
      ao3SeriesId: details?.seriesId ?? bookmark.seriesId,
      seriesPosition: details?.seriesPosition ?? bookmark.seriesPosition,
      isExternal: bookmark.isExternal,
      isMarkedForLater: markedForLater,
      readingStatus: tagStatus ??
          (markedForLater ? ReadingStatus.toBeRead : ReadingStatus.unread),
      // AO3's bookmark note goes in its own field. My notes stay empty.
      notes: null,
      bookmarkNotes: ao3Note,
      bookmarkNotesAo3: ao3Note,
      bookmarkTagsAo3: encodeTagNames(bookmarkTags),
      bookmarkedAt: bookmark.bookmarkedAt,
      bookmarkId: bookmark.bookmarkId,
      bookmarkPrivate: bookmark.isPrivate,
      bookmarkRec: bookmark.isRec,
      bookmarkCollections: _clean(bookmark.bookmarkCollections),
      authors: _authors(details?.authors ?? bookmark.authors),
      tags: _tagsFor(bookmark, details, bookmarkTagNames: bookmarkTags),
      createdAt: stamp,
      updatedAt: stamp,
      lastSyncedAt: stamp,
      ao3FetchedAt: details == null ? null : stamp,
      importSource: source,
      importBatchId: importBatchId,
      importBatchAt: importBatchAt,
    );
  }

  /// A work I already have. AO3's details move on; my details stay put.
  ///
  /// Any bookmark tag or bookmark note change where my edit and AO3's change
  /// differ is added to [conflicts]. My value stays on the work.
  Work merge(
    Work existing,
    ParsedBookmark bookmark, {
    ParsedWorkDetails? details,
    bool markedForLater = false,
    DateTime? now,
    List<BookmarkConflict>? conflicts,
  }) {
    final DateTime stamp = now ?? DateTime.now();
    final List<String> ao3Tags = _cleanNames(bookmark.bookmarkTags);
    final List<String> mineTags =
        existing.bookmarkTags.map((Tag tag) => tag.name).toList();
    final String? baselineRaw = existing.bookmarkTagsAo3;
    final List<String>? baselineTags =
        baselineRaw == null ? null : decodeTagNames(baselineRaw);

    List<String> nextTags;
    if (_sameNames(mineTags, ao3Tags)) {
      // Both sides agree, so there is nothing to ask.
      nextTags = ao3Tags;
    } else if (baselineTags == null) {
      if (mineTags.isEmpty || _sameNames(mineTags, ao3Tags)) {
        nextTags = ao3Tags;
      } else {
        nextTags = mineTags;
        conflicts?.add(BookmarkConflict(
          workId: existing.id ?? 0,
          field: BookmarkConflict.tagsField,
          mine: encodeTagNames(mineTags),
          theirs: encodeTagNames(ao3Tags),
          createdAt: stamp,
        ));
      }
    } else if (_sameNames(mineTags, baselineTags)) {
      // I did not edit my tags here, so AO3's tags are adopted.
      nextTags = ao3Tags;
    } else if (_sameNames(ao3Tags, baselineTags)) {
      // AO3's tags did not change, so my edited tags stay.
      nextTags = mineTags;
    } else {
      // Both sides changed: keep mine and let me choose later.
      nextTags = mineTags;
      conflicts?.add(BookmarkConflict(
        workId: existing.id ?? 0,
        field: BookmarkConflict.tagsField,
        mine: encodeTagNames(mineTags),
        theirs: encodeTagNames(ao3Tags),
        createdAt: stamp,
      ));
    }

    // The status comes from the bookmark tags the app will keep, so my own
    // status tag still counts when a conflict keeps my tags.
    final ReadingStatus? tagStatus = readingStatusFromBookmarkTags(nextTags);
    final String? ao3Note = _clean(bookmark.bookmarkNotes);
    final String? mineNote = _clean(existing.bookmarkNotes);
    final String? baselineNote = _clean(existing.bookmarkNotesAo3);
    String? nextNote;
    if (mineNote == ao3Note) {
      nextNote = ao3Note;
    } else if (baselineNote == null) {
      if (mineNote == null || mineNote == ao3Note) {
        nextNote = ao3Note;
      } else {
        nextNote = mineNote;
        conflicts?.add(BookmarkConflict(
          workId: existing.id ?? 0,
          field: BookmarkConflict.notesField,
          mine: mineNote,
          theirs: ao3Note,
          createdAt: stamp,
        ));
      }
    } else if (mineNote == baselineNote) {
      nextNote = ao3Note;
    } else if (ao3Note == baselineNote) {
      nextNote = mineNote;
    } else {
      nextNote = mineNote;
      conflicts?.add(BookmarkConflict(
        workId: existing.id ?? 0,
        field: BookmarkConflict.notesField,
        mine: mineNote,
        theirs: ao3Note,
        createdAt: stamp,
      ));
    }

    return existing.copyWith(
      ao3Id: existing.ao3Id ?? bookmark.ao3Id,
      // A field I corrected by hand keeps my value. Everything else follows
      // AO3.
      title:
          _keep(existing, 'title', existing.title, _titleOf(bookmark, details)),
      summary: _keep(existing, 'summary', existing.summary,
          details?.summary ?? bookmark.summary),
      workUrl: existing.workUrl ??
          (bookmark.workUrl.isEmpty ? null : bookmark.workUrl),
      rating: _keep(existing, 'rating', existing.rating,
          details?.rating ?? existing.rating),
      language: _keep(existing, 'language', existing.language,
          details?.language ?? existing.language),
      wordCount: _keep(existing, 'word_count', existing.wordCount,
          details?.wordCount ?? bookmark.wordCount),
      chaptersPosted: _keep(
          existing,
          'chapters_posted',
          existing.chaptersPosted,
          details?.chaptersPosted ?? bookmark.chaptersPosted),
      chaptersTotal: _keep(existing, 'chapters_total', existing.chaptersTotal,
          details?.chaptersTotal ?? bookmark.chaptersTotal),
      workStatus: _keep(
        existing,
        'work_status',
        existing.workStatus,
        _statusOf(
          details,
          bookmark.workStatusText,
          chaptersPosted: details?.chaptersPosted ?? bookmark.chaptersPosted,
          chaptersTotal: details?.chaptersTotal ?? bookmark.chaptersTotal,
          fallback: existing.workStatus,
        ),
      ),
      lastUpdated:
          details?.lastUpdated ?? bookmark.lastUpdated ?? existing.lastUpdated,
      seriesName: _keep(existing, 'series_name', existing.seriesName,
          details?.seriesName ?? bookmark.seriesName),
      seriesUrl: details?.seriesUrl ?? bookmark.seriesUrl,
      ao3SeriesId: details?.seriesId ?? bookmark.seriesId,
      seriesPosition: _keep(
          existing,
          'series_position',
          existing.seriesPosition,
          details?.seriesPosition ?? bookmark.seriesPosition),
      isExternal: bookmark.isExternal,
      isMarkedForLater: existing.isMarkedForLater || markedForLater,
      // An AO3 bookmark tag that names a status sets it. With no status tag,
      // the status I set in the app stays.
      readingStatus: tagStatus ?? existing.readingStatus,
      // My own notes are never touched by a sync.
      notes: existing.notes,
      bookmarkNotes: nextNote,
      clearBookmarkNotes: nextNote == null,
      bookmarkNotesAo3: ao3Note,
      clearBookmarkNotesAo3: ao3Note == null,
      bookmarkTagsAo3: encodeTagNames(ao3Tags),
      bookmarkedAt: bookmark.bookmarkedAt ?? existing.bookmarkedAt,
      bookmarkId: existing.bookmarkId ?? bookmark.bookmarkId,
      bookmarkPrivate: bookmark.isPrivate,
      bookmarkRec: bookmark.isRec,
      bookmarkCollections: _clean(bookmark.bookmarkCollections),
      clearBookmarkCollections: _clean(bookmark.bookmarkCollections) == null,
      authors: _authors(details?.authors ?? bookmark.authors),
      tags: _tagsFor(
        bookmark,
        details,
        bookmarkTagNames: nextTags,
        existingTags: existing.tags,
      ),
      updatedAt: stamp,
      lastSyncedAt: stamp,
      ao3FetchedAt: details == null ? existing.ao3FetchedAt : stamp,
    );
  }

  /// Puts the work page's details on a work I already have.
  Work mergeDetails(
    Work existing,
    ParsedWorkDetails details, {
    DateTime? now,
  }) {
    final DateTime stamp = now ?? DateTime.now();
    return existing.copyWith(
      title: _keep(existing, 'title', existing.title,
          details.title.trim().isEmpty ? existing.title : details.title),
      summary: _keep(existing, 'summary', existing.summary, details.summary),
      rating: _keep(existing, 'rating', existing.rating, details.rating),
      language:
          _keep(existing, 'language', existing.language, details.language),
      wordCount:
          _keep(existing, 'word_count', existing.wordCount, details.wordCount),
      chaptersPosted: _keep(existing, 'chapters_posted',
          existing.chaptersPosted, details.chaptersPosted),
      chaptersTotal: _keep(existing, 'chapters_total', existing.chaptersTotal,
          details.chaptersTotal),
      workStatus: _keep(
        existing,
        'work_status',
        existing.workStatus,
        _statusOf(
          details,
          null,
          chaptersPosted: details.chaptersPosted,
          chaptersTotal: details.chaptersTotal,
          fallback: existing.workStatus,
        ),
      ),
      lastUpdated: details.lastUpdated ?? existing.lastUpdated,
      seriesName: _keep(
          existing, 'series_name', existing.seriesName, details.seriesName),
      seriesUrl: details.seriesUrl,
      ao3SeriesId: details.seriesId,
      seriesPosition: _keep(existing, 'series_position',
          existing.seriesPosition, details.seriesPosition),
      authors: details.authors.isEmpty
          ? existing.authors
          : _authors(details.authors),
      tags: <Tag>[
        ..._tagsFromParsed(details.allTags),
        ...existing.bookmarkTags,
        ...existing.tags.where(
            (Tag tag) => tag.kind != TagKind.bookmark && !tag.kind.isWorkTag),
      ],
      updatedAt: stamp,
      lastSyncedAt: stamp,
      ao3FetchedAt: stamp,
    );
  }

  /// My own value for a field I corrected, otherwise AO3's value.
  static T _keep<T>(Work existing, String field, T mine, T fromAo3) {
    return existing.localOverrides.contains(field) ? mine : fromAo3;
  }

  static String _titleOf(ParsedBookmark bookmark, ParsedWorkDetails? details) {
    final String fromPage = details?.title.trim() ?? '';
    if (fromPage.isNotEmpty) {
      return fromPage;
    }
    final String fromBookmark = bookmark.title.trim();
    return fromBookmark.isEmpty ? 'Untitled bookmarked work' : fromBookmark;
  }

  static WorkStatus _statusOf(
    ParsedWorkDetails? details,
    String? statusText, {
    int? chaptersPosted,
    int? chaptersTotal,
    WorkStatus fallback = WorkStatus.unknown,
  }) {
    if (details != null) {
      if (details.isDeleted) {
        return WorkStatus.deleted;
      }
      if (details.isComplete) {
        return WorkStatus.finished;
      }
      if (details.chaptersTotal != null && details.chaptersTotal! > 0) {
        return WorkStatus.wip;
      }
    }
    final String text = (statusText ?? '').toLowerCase();
    if (text.contains('complete')) {
      return WorkStatus.finished;
    }
    if (text.contains('progress') || text.contains('wip')) {
      return WorkStatus.wip;
    }
    if (text.contains('hiatus')) {
      return WorkStatus.hiatus;
    }
    if (chaptersPosted != null &&
        chaptersTotal != null &&
        chaptersTotal > 0 &&
        chaptersPosted >= chaptersTotal) {
      return WorkStatus.finished;
    }
    if (chaptersTotal != null && chaptersTotal > 0) {
      return WorkStatus.wip;
    }
    return fallback;
  }

  static List<Tag> _tagsFor(
    ParsedBookmark bookmark,
    ParsedWorkDetails? details, {
    required List<String> bookmarkTagNames,
    List<Tag> existingTags = const <Tag>[],
  }) {
    final List<Tag> workTags = _tagsFromParsed(
      details?.allTags ?? bookmark.tags,
    );
    final List<Tag> mine = <Tag>[
      for (final String name in bookmarkTagNames)
        Tag(name: name, kind: TagKind.bookmark),
    ];
    // My labels, mood tags and trope tags are mine to keep.
    final List<Tag> myOtherTags = <Tag>[
      for (final Tag tag in existingTags)
        if (tag.kind != TagKind.bookmark && !tag.kind.isWorkTag) tag,
    ];
    final List<Tag> all = <Tag>[...workTags, ...mine, ...myOtherTags];
    // The same tag name can arrive twice; the database needs one of each.
    final Set<String> seen = <String>{};
    final List<Tag> unique = <Tag>[];
    for (int i = 0; i < all.length; i++) {
      final String key =
          '${all[i].kind.dbValue}\u0000${all[i].name.toLowerCase()}';
      if (seen.add(key)) {
        unique.add(all[i].copyWith(position: i));
      }
    }
    return unique;
  }

  static List<Tag> _tagsFromParsed(List<ParsedTag> tags) {
    return <Tag>[
      for (final ParsedTag tag in tags)
        if (tag.name.trim().isNotEmpty)
          Tag(name: tag.name.trim(), kind: tag.kind),
    ];
  }

  static List<Author> _authors(List<ParsedAuthor> authors) {
    final List<Author> mapped = <Author>[];
    for (final ParsedAuthor author in authors) {
      final String name = author.name.trim();
      if (name.isEmpty || mapped.any((Author a) => a.name == name)) {
        continue;
      }
      mapped.add(Author(name: name, ao3Url: author.ao3Url));
    }
    return mapped;
  }

  static String? _clean(String? value) {
    final String text = value?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static List<String> _cleanNames(List<String> names) {
    final List<String> result = <String>[];
    final Set<String> seen = <String>{};
    for (final String raw in names) {
      final String name = raw.trim();
      if (name.isNotEmpty && seen.add(name.toLowerCase())) {
        result.add(name);
      }
    }
    return result;
  }

  static bool _sameNames(List<String> a, List<String> b) {
    if (a.length != b.length) {
      return false;
    }
    final List<String> left = a.map((String s) => s.toLowerCase()).toList()
      ..sort();
    final List<String> right = b.map((String s) => s.toLowerCase()).toList()
      ..sort();
    for (int i = 0; i < left.length; i++) {
      if (left[i] != right[i]) {
        return false;
      }
    }
    return true;
  }

  /// AO3's bookmark tags as one JSON line for the baseline column.
  static String encodeTagNames(List<String> names) => jsonEncode(names);

  /// Reads a baseline back. A damaged value gives an empty list.
  static List<String> decodeTagNames(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) {
        return <String>[
          for (final Object? entry in decoded)
            if (entry is String && entry.trim().isNotEmpty) entry.trim(),
        ];
      }
    } on FormatException {
      // Treat a damaged baseline as empty.
    }
    return <String>[];
  }
}
