/// Library display choices: row size, grouping and saved column layouts.
///
/// Everything lives in settings keys, so old libraries need no database
/// change. A damaged value falls back to the defaults.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
import '../i18n/strings.dart';
import '../models/work.dart';
import 'library_columns.dart';

/// How tall each row or card is.
enum LibraryRowSize {
  compact('compact'),
  roomy('roomy');

  const LibraryRowSize(this.key);

  final String key;

  static LibraryRowSize fromKey(Object? value) =>
      LibraryRowSize.values.firstWhere((LibraryRowSize s) => s.key == value,
          orElse: () => LibraryRowSize.roomy);
}

/// How the library shows fics: as a list or as a grid of covers.
enum LibraryView {
  list('list'),
  grid('grid');

  const LibraryView(this.key);

  final String key;

  static LibraryView fromKey(Object? value) =>
      LibraryView.values.firstWhere((LibraryView v) => v.key == value,
          orElse: () => LibraryView.list);
}

/// How the library list is split into groups.
enum LibraryGroupBy {
  none('none'),
  fandom('fandom'),
  author('author'),
  series('series');

  const LibraryGroupBy(this.key);

  final String key;

  static LibraryGroupBy fromKey(Object? value) =>
      LibraryGroupBy.values.firstWhere((LibraryGroupBy g) => g.key == value,
          orElse: () => LibraryGroupBy.none);
}

/// One heading and the works under it.
class LibraryGroup {
  const LibraryGroup(this.label, this.works);

  final String label;
  final List<Work> works;
}

/// Groups [works] by the first fandom, first author or series name.
List<LibraryGroup> groupLibraryWorks(
  List<Work> works,
  LibraryGroupBy groupBy,
) {
  if (groupBy == LibraryGroupBy.none) {
    return <LibraryGroup>[];
  }
  final Map<String, List<Work>> map = <String, List<Work>>{};
  for (final Work work in works) {
    final String label;
    switch (groupBy) {
      case LibraryGroupBy.none:
        return <LibraryGroup>[];
      case LibraryGroupBy.fandom:
        label = work.fandoms.isEmpty || work.fandoms.first.name.trim().isEmpty
            ? tr('library.group.unknown_fandom')
            : work.fandoms.first.name.trim();
      case LibraryGroupBy.author:
        label = work.authors.isEmpty || work.authors.first.name.trim().isEmpty
            ? tr('library.group.unknown_author')
            : work.authors.first.name.trim();
      case LibraryGroupBy.series:
        final String? series = work.seriesName?.trim();
        label = series == null || series.isEmpty
            ? tr('library.group.no_series')
            : series;
    }
    map.putIfAbsent(label, () => <Work>[]).add(work);
  }
  final List<String> labels = map.keys.toList()
    ..sort((String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return <LibraryGroup>[
    for (final String label in labels) LibraryGroup(label, map[label]!),
  ];
}

/// The current view, row size and grouping choice.
class LibraryDisplay {
  const LibraryDisplay({
    this.view = LibraryView.list,
    this.rowSize = LibraryRowSize.roomy,
    this.groupBy = LibraryGroupBy.none,
  });

  final LibraryView view;
  final LibraryRowSize rowSize;
  final LibraryGroupBy groupBy;

  LibraryDisplay copyWith({
    LibraryView? view,
    LibraryRowSize? rowSize,
    LibraryGroupBy? groupBy,
  }) =>
      LibraryDisplay(
        view: view ?? this.view,
        rowSize: rowSize ?? this.rowSize,
        groupBy: groupBy ?? this.groupBy,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'view': view.key,
        'rowSize': rowSize.key,
        'groupBy': groupBy.key,
      };

  static LibraryDisplay fromJson(Object? value) {
    if (value is! Map) {
      return const LibraryDisplay();
    }
    return LibraryDisplay(
      view: LibraryView.fromKey(value['view']),
      rowSize: LibraryRowSize.fromKey(value['rowSize']),
      groupBy: LibraryGroupBy.fromKey(value['groupBy']),
    );
  }
}

/// A named layout: columns, view, row size and grouping together.
class SavedLibraryLayout {
  const SavedLibraryLayout({
    required this.id,
    required this.name,
    required this.columns,
    required this.rowSize,
    required this.groupBy,
    this.view = LibraryView.list,
  });

  final String id;
  final String name;
  final ColumnConfig columns;
  final LibraryRowSize rowSize;
  final LibraryGroupBy groupBy;
  final LibraryView view;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'columns': columns.toJson(),
        'view': view.key,
        'rowSize': rowSize.key,
        'groupBy': groupBy.key,
      };

  static SavedLibraryLayout? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = (value['id'] ?? '').toString().trim();
    final String name = (value['name'] ?? '').toString().trim();
    if (id.isEmpty || name.isEmpty) {
      return null;
    }
    return SavedLibraryLayout(
      id: id,
      name: name,
      columns: ColumnConfig.fromJson(value['columns']),
      view: LibraryView.fromKey(value['view']),
      rowSize: LibraryRowSize.fromKey(value['rowSize']),
      groupBy: LibraryGroupBy.fromKey(value['groupBy']),
    );
  }
}

const String kLibraryDisplayKey = 'library.display';
const String kLibraryLayoutsKey = 'library.layouts';

/// Reads and writes display choices and saved layouts.
class LibraryDisplayStore {
  LibraryDisplayStore(this._settings);

  final SettingsDao _settings;

  Future<LibraryDisplay> loadDisplay() async {
    final String? text = await _settings.read(kLibraryDisplayKey);
    if (text == null || text.trim().isEmpty) {
      return const LibraryDisplay();
    }
    try {
      return LibraryDisplay.fromJson(jsonDecode(text));
    } on FormatException {
      return const LibraryDisplay();
    }
  }

  Future<void> saveDisplay(LibraryDisplay display) =>
      _settings.write(kLibraryDisplayKey, jsonEncode(display.toJson()));

  Future<List<SavedLibraryLayout>> loadLayouts() async {
    final String? text = await _settings.read(kLibraryLayoutsKey);
    if (text == null || text.trim().isEmpty) {
      return const <SavedLibraryLayout>[];
    }
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is! List) {
        return const <SavedLibraryLayout>[];
      }
      return <SavedLibraryLayout>[
        for (final Object? item in decoded)
          if (SavedLibraryLayout.fromJson(item) case final SavedLibraryLayout l)
            l,
      ];
    } on FormatException {
      return const <SavedLibraryLayout>[];
    }
  }

  Future<void> saveLayouts(List<SavedLibraryLayout> layouts) => _settings.write(
        kLibraryLayoutsKey,
        jsonEncode(
            <Object?>[for (final SavedLibraryLayout l in layouts) l.toJson()]),
      );
}
