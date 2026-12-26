/// Remembers the sort and filters I used on each library screen.
///
/// The prefs live in one settings key as a map from screen id to query data.
/// Search text, explicit work ids and paging are never saved. A damaged entry
/// is ignored.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
import '../models/enums.dart';
import '../models/work_query.dart';

const String kLibraryScreenPrefsKey = 'library.screenPrefs';

Map<String, Object?> libraryQueryToJson(WorkQuery query) => <String, Object?>{
      'statuses': <String>[
        for (final ReadingStatus s in query.statuses) s.name,
      ],
      'workStatuses': <String>[
        for (final WorkStatus s in query.workStatuses) s.name,
      ],
      'fandoms': query.fandoms.toList(),
      'tags': query.tags.toList(),
      'allTags': query.allTags.toList(),
      'excludedTags': query.excludedTags.toList(),
      'bookmarkTags': query.bookmarkTags.toList(),
      'excludedBookmarkTags': query.excludedBookmarkTags.toList(),
      'tagMatchAll': query.tagMatchAll,
      'favoritesOnly': query.favoritesOnly,
      'downloadedOnly': query.downloadedOnly,
      'showDeleted': query.showDeleted,
      'deletedOnly': query.deletedOnly,
      'priority': query.priority?.name,
      'sort': query.sort.name,
      'ascending': query.ascending,
    };

WorkQuery? libraryQueryFromJson(Object? value) {
  if (value is! Map) {
    return null;
  }
  Set<String> strings(Object? raw) => <String>{
        if (raw is List)
          for (final Object? item in raw)
            if (item is String && item.trim().isNotEmpty) item.trim(),
      };
  Set<T> enums<T extends Enum>(Object? raw, List<T> values) => <T>{
        if (raw is List)
          for (final Object? item in raw)
            if (item is String)
              for (final T v in values)
                if (v.name == item) v,
      };
  T? one<T extends Enum>(Object? raw, List<T> values) {
    if (raw is! String) {
      return null;
    }
    for (final T v in values) {
      if (v.name == raw) {
        return v;
      }
    }
    return null;
  }

  bool flag(Object? raw) => raw == true;
  final WorkSort sort =
      one<WorkSort>(value['sort'], WorkSort.values) ?? const WorkQuery().sort;
  return WorkQuery(
    statuses: enums<ReadingStatus>(value['statuses'], ReadingStatus.values),
    workStatuses: enums<WorkStatus>(value['workStatuses'], WorkStatus.values),
    fandoms: strings(value['fandoms']),
    tags: strings(value['tags']),
    allTags: strings(value['allTags']),
    excludedTags: strings(value['excludedTags']),
    bookmarkTags: strings(value['bookmarkTags']),
    excludedBookmarkTags: strings(value['excludedBookmarkTags']),
    tagMatchAll:
        value['tagMatchAll'] is bool ? value['tagMatchAll'] as bool : true,
    favoritesOnly: flag(value['favoritesOnly']),
    downloadedOnly: flag(value['downloadedOnly']),
    showDeleted: flag(value['showDeleted']),
    deletedOnly: flag(value['deletedOnly']),
    priority: one<Priority>(value['priority'], Priority.values),
    sort: sort,
    ascending: value['ascending'] is bool ? value['ascending'] as bool : false,
  );
}

class LibraryScreenPrefsStore {
  LibraryScreenPrefsStore(this._settings);

  final SettingsDao _settings;

  Future<Map<String, Object?>> _readAll() async {
    final String? text = await _settings.read(kLibraryScreenPrefsKey);
    if (text == null || text.trim().isEmpty) {
      return <String, Object?>{};
    }
    try {
      final Object? data = jsonDecode(text);
      if (data is Map) {
        return <String, Object?>{
          for (final MapEntry<Object?, Object?> e in data.entries)
            if (e.key is String) e.key! as String: e.value,
        };
      }
    } on FormatException {
      // Ignore a damaged value.
    }
    return <String, Object?>{};
  }

  Future<WorkQuery?> load(String screenId) async {
    final Map<String, Object?> all = await _readAll();
    return libraryQueryFromJson(all[screenId]);
  }

  Future<void> save(String screenId, WorkQuery query) async {
    final Map<String, Object?> all = await _readAll();
    all[screenId] = libraryQueryToJson(query);
    await _settings.write(kLibraryScreenPrefsKey, jsonEncode(all));
  }
}
