/// Saved searches: the tag filter and the sort I saved, read back and applied.
///
/// A row that cannot be read is skipped, so one damaged line never hides the
/// rest of my searches. Nothing here changes a work.
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/models/work_query.dart';

/// One saved search, ready to put on the library.
class SavedSearch {
  const SavedSearch({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.allTags,
    required this.anyTags,
    required this.excludedTags,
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

  final bool tagMatchAll;
  final WorkSort sort;
  final bool ascending;

  /// The query this search stands for, kept on top of [base].
  WorkQuery applyTo(WorkQuery base) => base.copyWith(
        allTags: allTags,
        tags: anyTags,
        excludedTags: excludedTags,
        tagMatchAll: tagMatchAll,
        sort: sort,
        ascending: ascending,
      );

  /// A short plain line, such as "All of these: A, B · Not: C".
  String get summary {
    final List<String> parts = <String>[
      if (allTags.isNotEmpty) 'All of these: ${_join(allTags)}',
      if (anyTags.isNotEmpty) 'Any of these: ${_join(anyTags)}',
      if (excludedTags.isNotEmpty) 'Not: ${_join(excludedTags)}',
      'Sort: ${sort.label}',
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
      orderBy: 'created_at DESC, id DESC',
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
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
}
