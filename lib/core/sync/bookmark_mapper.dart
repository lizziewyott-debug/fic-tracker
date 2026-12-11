/// Turns AO3 page data into library works, without losing what I changed.
///
/// The rules from MASTER_PROMPT.md:
/// - AO3's own details update: title, summary, rating, language, words,
///   chapters, work status, last updated, series and the work's tags.
/// - My details never change from a sync: reading status, my rating, dates,
///   times read, drop reasons, priority, my labels, my notes, favourite and
///   hidden flags.
/// - Bookmark tags and collections come from AO3, but they only fill an empty
///   place. My notes win over AO3's bookmark note.
library;

import '../ao3/parse/parsed.dart';
import '../models/author.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';

class BookmarkMapper {
  const BookmarkMapper();

  /// A work seen for the first time.
  Work newFromBookmark(
    ParsedBookmark bookmark, {
    ParsedWorkDetails? details,
    bool markedForLater = false,
    DateTime? now,
  }) {
    final DateTime stamp = now ?? DateTime.now();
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
      readingStatus:
          markedForLater ? ReadingStatus.toBeRead : ReadingStatus.unread,
      notes: _clean(bookmark.bookmarkNotes),
      bookmarkId: bookmark.bookmarkId,
      bookmarkPrivate: bookmark.isPrivate,
      bookmarkRec: bookmark.isRec,
      bookmarkCollections: _clean(bookmark.bookmarkCollections),
      authors: _authors(details?.authors ?? bookmark.authors),
      tags: _tagsFor(
        bookmark,
        details,
        existingBookmarkTags: const <Tag>[],
      ),
      createdAt: stamp,
      updatedAt: stamp,
      lastSyncedAt: stamp,
      ao3FetchedAt: details == null ? null : stamp,
    );
  }

  /// A work I already have. AO3's details move on; my details stay put.
  Work merge(
    Work existing,
    ParsedBookmark bookmark, {
    ParsedWorkDetails? details,
    bool markedForLater = false,
    DateTime? now,
  }) {
    final DateTime stamp = now ?? DateTime.now();
    final List<Tag> bookmarkTags = existing.bookmarkTags.isNotEmpty
        ? existing.bookmarkTags
        : _bookmarkTags(bookmark);
    final String? ao3Note = _clean(bookmark.bookmarkNotes);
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
      lastUpdated: details?.lastUpdated ?? bookmark.lastUpdated,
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
      // My own fields are only ever filled in, never reset.
      notes: _clean(existing.notes) ?? ao3Note,
      bookmarkId: existing.bookmarkId ?? bookmark.bookmarkId,
      bookmarkPrivate: existing.bookmarkPrivate || bookmark.isPrivate,
      bookmarkRec: existing.bookmarkRec || bookmark.isRec,
      bookmarkCollections: _clean(existing.bookmarkCollections) ??
          _clean(bookmark.bookmarkCollections),
      authors: _authors(details?.authors ?? bookmark.authors),
      tags: _tagsFor(bookmark, details, existingBookmarkTags: bookmarkTags),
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
      lastUpdated: details.lastUpdated,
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
        ...existing.customLabels,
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
    required List<Tag> existingBookmarkTags,
  }) {
    final List<Tag> workTags = _tagsFromParsed(
      details?.allTags ?? bookmark.tags,
    );
    // Keep my bookmark tags when I already have some: those are mine.
    final List<Tag> mine = existingBookmarkTags.isNotEmpty
        ? existingBookmarkTags
        : _bookmarkTags(bookmark);
    final List<Tag> all = <Tag>[...workTags, ...mine];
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

  static List<Tag> _bookmarkTags(ParsedBookmark bookmark) {
    return <Tag>[
      for (final String name in bookmark.bookmarkTags)
        if (name.trim().isNotEmpty)
          Tag(name: name.trim(), kind: TagKind.bookmark),
    ];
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
}
