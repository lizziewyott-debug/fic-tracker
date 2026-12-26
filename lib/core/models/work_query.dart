/// Search, filter and sort options for the library list.
library;

import 'enums.dart';

enum WorkSort {
  title('Title'),
  author('Author'),
  words('Words'),
  updated('Last updated'),
  added('Date added'),
  rating('My rating'),
  status('Status'),
  lastRead('Last read');

  const WorkSort(this.label);

  final String label;
}

class WorkQuery {
  const WorkQuery({
    this.search,
    this.statuses = const <ReadingStatus>{},
    this.workStatuses = const <WorkStatus>{},
    this.fandoms = const <String>{},
    this.tags = const <String>{},
    this.allTags = const <String>{},
    this.excludedTags = const <String>{},
    this.bookmarkTags = const <String>{},
    this.excludedBookmarkTags = const <String>{},
    this.workIds = const <int>{},
    this.tagMatchAll = true,
    this.favoritesOnly = false,
    this.downloadedOnly = false,
    this.showDeleted = false,
    this.deletedOnly = false,
    this.priority,
    this.sort = WorkSort.updated,
    this.ascending = false,
    this.limit = 500,
    this.offset = 0,
  });

  /// Free text. Matches title, author name, notes and tag names.
  final String? search;

  final Set<ReadingStatus> statuses;
  final Set<WorkStatus> workStatuses;

  /// Fandom names. A work matches when it has any of them.
  final Set<String> fandoms;

  /// Any tag name. A work matches when it has any of them.
  final Set<String> tags;

  /// Works must have every one of these tags.
  final Set<String> allTags;

  /// Works with any of these tags are left out.
  final Set<String> excludedTags;

  /// My bookmark tags. Kept apart from the work's own tags.
  final Set<String> bookmarkTags;

  /// Works with any of these bookmark tags are left out.
  final Set<String> excludedBookmarkTags;

  /// Only these fic ids. Used by "open Library filtered to changed fics".
  final Set<int> workIds;

  /// True means "all of these"; false means "any of these", for [tags].
  final bool tagMatchAll;

  final bool favoritesOnly;
  final bool downloadedOnly;

  /// Show works that AO3 removed or I hid. They are flagged in the list.
  final bool showDeleted;

  /// Show only works that AO3 removed (not hidden ones).
  final bool deletedOnly;

  final Priority? priority;

  final WorkSort sort;
  final bool ascending;
  final int limit;
  final int offset;

  bool get hasFilters =>
      (search?.trim().isNotEmpty ?? false) ||
      statuses.isNotEmpty ||
      workStatuses.isNotEmpty ||
      fandoms.isNotEmpty ||
      tags.isNotEmpty ||
      allTags.isNotEmpty ||
      excludedTags.isNotEmpty ||
      bookmarkTags.isNotEmpty ||
      excludedBookmarkTags.isNotEmpty ||
      workIds.isNotEmpty ||
      favoritesOnly ||
      downloadedOnly ||
      showDeleted ||
      deletedOnly ||
      priority != null;

  WorkQuery copyWith({
    String? search,
    bool clearSearch = false,
    Set<ReadingStatus>? statuses,
    Set<WorkStatus>? workStatuses,
    Set<String>? fandoms,
    Set<String>? tags,
    Set<String>? allTags,
    Set<String>? excludedTags,
    Set<String>? bookmarkTags,
    Set<String>? excludedBookmarkTags,
    Set<int>? workIds,
    bool? tagMatchAll,
    bool? favoritesOnly,
    bool? downloadedOnly,
    bool? showDeleted,
    bool? deletedOnly,
    Priority? priority,
    bool clearPriority = false,
    WorkSort? sort,
    bool? ascending,
    int? limit,
    int? offset,
  }) {
    return WorkQuery(
      search: clearSearch ? null : (search ?? this.search),
      statuses: statuses ?? this.statuses,
      workStatuses: workStatuses ?? this.workStatuses,
      fandoms: fandoms ?? this.fandoms,
      tags: tags ?? this.tags,
      allTags: allTags ?? this.allTags,
      excludedTags: excludedTags ?? this.excludedTags,
      bookmarkTags: bookmarkTags ?? this.bookmarkTags,
      excludedBookmarkTags: excludedBookmarkTags ?? this.excludedBookmarkTags,
      workIds: workIds ?? this.workIds,
      tagMatchAll: tagMatchAll ?? this.tagMatchAll,
      favoritesOnly: favoritesOnly ?? this.favoritesOnly,
      downloadedOnly: downloadedOnly ?? this.downloadedOnly,
      showDeleted: showDeleted ?? this.showDeleted,
      deletedOnly: deletedOnly ?? this.deletedOnly,
      priority: clearPriority ? null : (priority ?? this.priority),
      sort: sort ?? this.sort,
      ascending: ascending ?? this.ascending,
      limit: limit ?? this.limit,
      offset: offset ?? this.offset,
    );
  }
}
