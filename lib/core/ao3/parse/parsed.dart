/// What an AO3 page gives the app, before it becomes a [Work].
///
/// The parsers fill these in. Nothing here writes to the library: the sync
/// service decides what to keep, so my own notes and statuses are never lost.
library;

import '../../models/enums.dart';

/// One tag as AO3 shows it.
class ParsedTag {
  const ParsedTag(this.name, this.kind);

  final String name;
  final TagKind kind;

  @override
  String toString() => 'ParsedTag($kind: $name)';
}

/// One author as AO3 shows it. Anonymous works have an empty name.
class ParsedAuthor {
  const ParsedAuthor(this.name, this.ao3Url);

  final String name;
  final String? ao3Url;

  @override
  String toString() => 'ParsedAuthor($name)';
}

/// One bookmark from my AO3 bookmark list.
class ParsedBookmark {
  const ParsedBookmark({
    required this.workUrl,
    required this.title,
    this.ao3Id,
    this.authors = const <ParsedAuthor>[],
    this.summary,
    this.wordCount,
    this.chaptersPosted,
    this.chaptersTotal,
    this.workStatusText,
    this.lastUpdated,
    this.tags = const <ParsedTag>[],
    this.bookmarkTags = const <String>[],
    this.bookmarkNotes,
    this.bookmarkId,
    this.isPrivate = false,
    this.isRec = false,
    this.bookmarkCollections,
    this.bookmarkedAt,
    this.isExternal = false,
    this.isRestricted = false,
    this.seriesName,
    this.seriesUrl,
    this.seriesId,
    this.seriesPosition,
    this.isDeleted = false,
  });

  /// The link on AO3. For an external bookmark this is the outside address, and
  /// [ao3Id] is null.
  final String workUrl;

  final String title;

  /// The work id in an AO3 link, for example "1234567". Null for external
  /// bookmarks and for hand-made entries.
  final String? ao3Id;

  final List<ParsedAuthor> authors;
  final String? summary;
  final int? wordCount;
  final int? chaptersPosted;
  final int? chaptersTotal;

  /// The words AO3 uses, for example "Complete Work" or "Work in Progress".
  final String? workStatusText;

  final DateTime? lastUpdated;

  /// The work's own tags from the bookmark page: fandoms and the rest.
  final List<ParsedTag> tags;

  /// My bookmark tags.
  final List<String> bookmarkTags;

  /// My bookmark notes.
  final String? bookmarkNotes;

  final String? bookmarkId;

  /// True when the bookmark is visible to me only.
  final bool isPrivate;

  /// True when I recommended the work.
  final bool isRec;

  final String? bookmarkCollections;

  /// The day the bookmark was made on AO3, when the page shows it.
  final DateTime? bookmarkedAt;

  /// True for a bookmark that points outside AO3.
  final bool isExternal;

  /// True when the work needs a signed-in AO3 account to read.
  final bool isRestricted;

  final String? seriesName;
  final String? seriesUrl;
  final String? seriesId;
  final int? seriesPosition;

  /// True when the bookmark says the work was deleted on AO3.
  final bool isDeleted;

  @override
  String toString() => 'ParsedBookmark($ao3Id, $title)';
}

/// One page of my bookmark list.
class ParsedBookmarkPage {
  const ParsedBookmarkPage({
    required this.bookmarks,
    this.page = 1,
    this.totalPages,
    this.needsSignIn = false,
    this.notFound = false,
    this.totalBookmarks,
    this.isChallenge = false,
    this.isBlocked = false,
    this.isRateLimited = false,
    this.isAdultNotice = false,
    this.isError = false,
    this.isEmptyConfirmed = false,
  });

  final List<ParsedBookmark> bookmarks;
  final int page;

  /// AO3 shows how many pages there are. Null when the page does not say.
  final int? totalPages;

  /// How many bookmarks AO3 says the whole list holds (for example "of 234
  /// Bookmarks"). Null when the page does not say.
  final int? totalBookmarks;

  /// True when AO3 sent the public page instead of my bookmarks: the session
  /// has expired or I am not signed in.
  final bool needsSignIn;

  /// True when the page was not a bookmark list at all.
  final bool notFound;

  /// Special pages that are never a bookmark list. They must stop an import
  /// and must never be read as "no bookmarks".
  final bool isChallenge;
  final bool isBlocked;
  final bool isRateLimited;
  final bool isAdultNotice;
  final bool isError;

  /// True when AO3's own page structure says the list really is empty (for
  /// example an empty bookmark list with a zero count, or no bookmarks yet).
  final bool isEmptyConfirmed;

  bool get isEmpty => bookmarks.isEmpty;

  /// True when the page is not a normal bookmark list.
  bool get isSpecialPage =>
      needsSignIn ||
      notFound ||
      isChallenge ||
      isBlocked ||
      isRateLimited ||
      isAdultNotice ||
      isError;

  /// True when AO3 says there are bookmarks, but the page showed none. This is
  /// never a real empty page: the sync must stop and say so.
  bool get unexpectedEmpty =>
      bookmarks.isEmpty &&
      !isSpecialPage &&
      !isEmptyConfirmed &&
      ((totalBookmarks ?? 0) > 0 ||
          (totalPages != null && totalPages! > 0 && page <= totalPages!));
}

/// The details of one work, read from the work's own page.
class ParsedWorkDetails {
  const ParsedWorkDetails({
    required this.title,
    this.authors = const <ParsedAuthor>[],
    this.summary,
    this.rating,
    this.warnings = const <ParsedTag>[],
    this.fandoms = const <ParsedTag>[],
    this.relationships = const <ParsedTag>[],
    this.characters = const <ParsedTag>[],
    this.categories = const <ParsedTag>[],
    this.freeformTags = const <ParsedTag>[],
    this.language,
    this.wordCount,
    this.chaptersPosted,
    this.chaptersTotal,
    this.isComplete = false,
    this.lastUpdated,
    this.kudos,
    this.hits,
    this.bookmarks,
    this.comments,
    this.collections,
    this.seriesName,
    this.seriesUrl,
    this.seriesId,
    this.seriesPosition,
    this.isRestricted = false,
    this.isDeleted = false,
  });

  final String title;
  final List<ParsedAuthor> authors;
  final String? summary;

  /// For example "Teen And Up Audiences".
  final String? rating;

  final List<ParsedTag> warnings;
  final List<ParsedTag> fandoms;
  final List<ParsedTag> relationships;
  final List<ParsedTag> characters;
  final List<ParsedTag> categories;
  final List<ParsedTag> freeformTags;
  final String? language;
  final int? wordCount;
  final int? chaptersPosted;
  final int? chaptersTotal;
  final bool isComplete;
  final DateTime? lastUpdated;

  /// AO3's own numbers for the work: how many kudos, hits, bookmarks and
  /// comments it has, and how many collections hold it. Null when the page
  /// did not show one.
  final int? kudos;
  final int? hits;
  final int? bookmarks;
  final int? comments;
  final int? collections;

  final String? seriesName;
  final String? seriesUrl;
  final String? seriesId;
  final int? seriesPosition;

  /// True when the page says the work is only for signed-in users.
  final bool isRestricted;

  /// True when AO3 no longer shows the work: a "not found" page.
  final bool isDeleted;

  /// All work tags in AO3's own group order, ready to save.
  List<ParsedTag> get allTags => <ParsedTag>[
        ...fandoms,
        ...relationships,
        ...characters,
        ...warnings,
        ...categories,
        ...freeformTags,
      ];

  bool get isEmpty => title.trim().isEmpty;
}

/// One entry of my AO3 history.
class ParsedHistoryEntry {
  const ParsedHistoryEntry({
    required this.workUrl,
    required this.title,
    this.ao3Id,
    this.authors = const <ParsedAuthor>[],
    this.visitedAt,
    this.chapter,
  });

  final String workUrl;
  final String title;
  final String? ao3Id;
  final List<ParsedAuthor> authors;
  final DateTime? visitedAt;

  /// The chapter I was on when I last opened the work.
  final int? chapter;
}

/// One page of my AO3 history.
class ParsedHistoryPage {
  const ParsedHistoryPage({
    required this.entries,
    this.page = 1,
    this.totalPages,
    this.needsSignIn = false,
    this.historyIsOff = false,
  });

  final List<ParsedHistoryEntry> entries;
  final int page;
  final int? totalPages;
  final bool needsSignIn;

  /// True when AO3 says history is turned off for this account.
  final bool historyIsOff;
}

/// An AO3 page did not look like the page the app expected.
class Ao3ParseException implements Exception {
  const Ao3ParseException(this.message);

  final String message;

  @override
  String toString() => 'Ao3ParseException: $message';
}
