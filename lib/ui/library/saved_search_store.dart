/// Saved searches: the tag filter and the sort I saved, read back and applied.
///
/// A row that cannot be read is skipped, so one damaged line never hides the
/// rest of my searches. Nothing here changes a work.
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/models/enums.dart';
import '../../core/models/work_query.dart';
import '../../core/i18n/strings.dart';

/// One saved search, ready to put on the library.
class SavedSearch {
  const SavedSearch({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.allTags,
    required this.anyTags,
    required this.excludedTags,
    this.bookmarkTags = const <String>{},
    this.excludedBookmarkTags = const <String>{},
    this.statuses = const <ReadingStatus>{},
    this.workStatuses = const <WorkStatus>{},
    this.fandoms = const <String>{},
    this.favoritesOnly = false,
    this.downloadedOnly = false,
    this.showDeleted = false,
    this.deletedOnly = false,
    required this.tagMatchAll,
    required this.sort,
    required this.ascending,
  });

  final int id;
  final String name;
  final DateTime createdAt;

  /// Tags that must all be present.
  final Set<String> allTags;

  /// Tags where any one is enough.
  final Set<String> anyTags;

  /// Tags a work must not have.
  final Set<String> excludedTags;

  /// My bookmark tags that must all be present.
  final Set<String> bookmarkTags;

  /// My bookmark tags a work must not have.
  final Set<String> excludedBookmarkTags;

  /// Quick filters I saved with the search.
  final Set<ReadingStatus> statuses;
  final Set<WorkStatus> workStatuses;
  final Set<String> fandoms;
  final bool favoritesOnly;
  final bool downloadedOnly;
  final bool showDeleted;
  final bool deletedOnly;

  final bool tagMatchAll;
  final WorkSort sort;
  final bool ascending;

  /// The query this search stands for, kept on top of [base].
  WorkQuery applyTo(WorkQuery base) => base.copyWith(
        clearSearch: true,
        allTags: allTags,
        tags: anyTags,
        excludedTags: excludedTags,
        bookmarkTags: bookmarkTags,
        excludedBookmarkTags: excludedBookmarkTags,
        statuses: statuses,
        workStatuses: workStatuses,
        fandoms: fandoms,
        favoritesOnly: favoritesOnly,
        downloadedOnly: downloadedOnly,
        showDeleted: showDeleted,
        deletedOnly: deletedOnly,
        tagMatchAll: tagMatchAll,
        sort: sort,
        ascending: ascending,
      );

  /// A short plain line, such as "All of these: A, B · Not: C".
  String get summary {
    final List<String> parts = <String>[
      if (allTags.isNotEmpty)
        tr('screen.library.saved.search.store.all_of_these_value1',
            <String, String>{'value1': _join(allTags)}),
      if (anyTags.isNotEmpty)
        tr('screen.library.saved.search.store.any_of_these_value1',
            <String, String>{'value1': _join(anyTags)}),
      if (excludedTags.isNotEmpty)
        tr('screen.library.saved.search.store.not_value1',
            <String, String>{'value1': _join(excludedTags)}),
      if (bookmarkTags.isNotEmpty)
        tr('screen.library.saved.search.store.bookmark_tags_value1',
            <String, String>{'value1': _join(bookmarkTags)}),
      if (excludedBookmarkTags.isNotEmpty)
        tr('screen.library.saved.search.store.not_bookmark_tags_value1',
            <String, String>{'value1': _join(excludedBookmarkTags)}),
      if (statuses.isNotEmpty)
        tr('screen.library.saved.search.store.status_value1', <String, String>{
          'value1': (statuses.map((ReadingStatus s) => s.label).toList()
                ..sort())
              .join(', '),
        }),
      if (workStatuses.isNotEmpty)
        tr(
            'screen.library.saved.search.store.work_status_value1',
            <String, String>{
              'value1': (workStatuses.map((WorkStatus s) => s.label).toList()
                    ..sort())
                  .join(', '),
            }),
      if (favoritesOnly) tr('screen.library.saved.search.store.favorites_only'),
      if (downloadedOnly)
        tr('screen.library.saved.search.store.downloaded_only'),
      if (deletedOnly) tr('screen.library.saved.search.store.deleted_only'),
      if (showDeleted) tr('screen.library.saved.search.store.show_deleted'),
      tr('screen.library.library.screen.sort_value1',
          <String, String>{'value1': sort.label}),
    ];
    return parts.join(' · ');
  }

  static String _join(Set<String> tags) {
    final List<String> sorted = tags.toList()..sort();
    return sorted.join(', ');
  }

  /// Reads one database row. A damaged row returns null.
  static SavedSearch? fromRow(Map<String, Object?> row) {
    final Object? id = row['id'];
    final Object? name = row['name'];
    final Object? raw = row['filter_json'];
    if (id is! int ||
        name is! String ||
        name.trim().isEmpty ||
        raw is! String) {
      return null;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) {
      return null;
    }
    final Map<String, Object?> map = <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in decoded.entries)
        if (entry.key is String) entry.key! as String: entry.value,
    };
    final Set<String> all = _strings(map['allTags']);
    final Set<String> any = <String>{..._strings(map['tags'])}..removeAll(all);
    final Object? matchAll = map['tagMatchAll'];
    final Object? sortName = map['sort'];
    final Object? createdAt = row['created_at'];
    return SavedSearch(
      id: id,
      name: name.trim(),
      createdAt: createdAt is int
          ? DateTime.fromMillisecondsSinceEpoch(createdAt)
          : DateTime.fromMillisecondsSinceEpoch(0),
      allTags: all,
      anyTags: any,
      excludedTags: _strings(map['excludedTags']),
      bookmarkTags: _strings(map['bookmarkTags']),
      excludedBookmarkTags: _strings(map['excludedBookmarkTags']),
      statuses: _enums(map['statuses'], ReadingStatus.values),
      workStatuses: _enums(map['workStatuses'], WorkStatus.values),
      fandoms: _strings(map['fandoms']),
      favoritesOnly: map['favoritesOnly'] == true,
      downloadedOnly: map['downloadedOnly'] == true,
      showDeleted: map['showDeleted'] == true,
      deletedOnly: map['deletedOnly'] == true,
      tagMatchAll: matchAll is bool ? matchAll : true,
      sort: sortName is String
          ? WorkSort.values.firstWhere(
              (WorkSort sort) => sort.name == sortName,
              orElse: () => const WorkQuery().sort,
            )
          : const WorkQuery().sort,
      ascending: map['ascending'] is bool ? map['ascending']! as bool : true,
    );
  }

  static Set<T> _enums<T extends Enum>(Object? value, List<T> values) {
    if (value is! List) {
      return <T>{};
    }
    return <T>{
      for (final Object? item in value)
        if (item is String)
          for (final T v in values)
            if (v.name == item) v,
    };
  }

  static Set<String> _strings(Object? value) {
    if (value is! List) {
      return const <String>{};
    }
    return <String>{
      for (final Object? item in value)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    };
  }
}

/// Reads and writes the `saved_searches` table.
///
/// This version changes no table: the table already exists.
class SavedSearchStore {
  const SavedSearchStore(this._db);

  final Database _db;

  /// Every saved search, newest first. A damaged row is left out.
  Future<List<SavedSearch>> all() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'saved_searches',
      orderBy: tr('screen.library.saved.search.store.created_at_desc_id_desc'),
    );
    return <SavedSearch>[
      for (final Map<String, Object?> row in rows)
        if (SavedSearch.fromRow(row) case final SavedSearch search) search,
    ];
  }

  /// Saves the tags and sort of [query] under [name]. Returns the new id.
  Future<int> add(String name, WorkQuery query) {
    return _db.insert('saved_searches', <String, Object?>{
      'name': name.trim(),
      'filter_json': jsonEncode(<String, Object?>{
        'allTags': query.allTags.toList(),
        'tags': query.tags.toList(),
        'excludedTags': query.excludedTags.toList(),
        'bookmarkTags': query.bookmarkTags.toList(),
        'excludedBookmarkTags': query.excludedBookmarkTags.toList(),
        'statuses': <String>[
          for (final ReadingStatus s in query.statuses) s.name,
        ],
        'workStatuses': <String>[
          for (final WorkStatus s in query.workStatuses) s.name,
        ],
        'fandoms': query.fandoms.toList(),
        'favoritesOnly': query.favoritesOnly,
        'downloadedOnly': query.downloadedOnly,
        'showDeleted': query.showDeleted,
        'deletedOnly': query.deletedOnly,
        'tagMatchAll': query.tagMatchAll,
        'sort': query.sort.name,
        'ascending': query.ascending,
      }),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Removes one saved search. It removes no work.
  Future<void> delete(int id) => _db.delete(
        'saved_searches',
        where: tr('screen.library.saved.search.store.id'),
        whereArgs: <Object?>[id],
      );
}
