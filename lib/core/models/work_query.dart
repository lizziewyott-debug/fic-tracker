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
  status('Status');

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
    this.favoritesOnly = false,
    this.downloadedOnly = false,
    this.showDeleted = false,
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

  final bool favoritesOnly;
  final bool downloadedOnly;

  /// Show works that AO3 removed or I hid. They are flagged in the list.
  final bool showDeleted;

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
      favoritesOnly ||
      downloadedOnly ||
      priority != null;

  WorkQuery copyWith({
    String? search,
    bool clearSearch = false,
    Set<ReadingStatus>? statuses,
    Set<WorkStatus>? workStatuses,
    Set<String>? fandoms,
    Set<String>? tags,
    bool? favoritesOnly,
    bool? downloadedOnly,
    bool? showDeleted,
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
      favoritesOnly: favoritesOnly ?? this.favoritesOnly,
      downloadedOnly: downloadedOnly ?? this.downloadedOnly,
      showDeleted: showDeleted ?? this.showDeleted,
      priority: clearPriority ? null : (priority ?? this.priority),
      sort: sort ?? this.sort,
      ascending: ascending ?? this.ascending,
      limit: limit ?? this.limit,
      offset: offset ?? this.offset,
    );
  }
}
