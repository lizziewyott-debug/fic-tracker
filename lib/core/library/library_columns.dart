/// Which library columns show, their order, and my own extra columns.
///
/// No database change: the choice lives in two settings keys, so it works with
/// every library made before this feature.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
import '../settings/json_map_store.dart';

/// One column in the library table or on the phone card.
class LibraryColumn {
  const LibraryColumn({
    required this.key,
    required this.label,
    this.custom = false,
  });

  /// The stable name kept in settings. It never changes.
  final String key;
  final String label;

  /// True for a column I made myself.
  final bool custom;
}

/// The built-in columns, in their default order.
const List<LibraryColumn> kBuiltInColumns = <LibraryColumn>[
  LibraryColumn(key: 'title', label: 'Title'),
  LibraryColumn(key: 'author', label: 'Author'),
  LibraryColumn(key: 'fandom', label: 'Fandom'),
  LibraryColumn(key: 'relationship', label: 'Pairing'),
  LibraryColumn(key: 'status', label: 'Reading status'),
  LibraryColumn(key: 'workStatus', label: 'Work status'),
  LibraryColumn(key: 'words', label: 'Words'),
  LibraryColumn(key: 'rating', label: 'My rating'),
  LibraryColumn(key: 'priority', label: 'Priority'),
  LibraryColumn(key: 'added', label: 'Date added'),
  LibraryColumn(key: 'updated', label: 'Last updated'),
];

/// The columns that show when nothing has been chosen yet.
const List<String> kDefaultVisibleColumns = <String>[
  'title',
  'author',
  'status',
  'words',
  'rating',
  'updated',
];

/// What I chose: the order of every column, which ones show, and my own ones.
class ColumnConfig {
  const ColumnConfig({
    required this.order,
    required this.visible,
    required this.custom,
  });

  /// Every column key, in the order I put them.
  final List<String> order;

  /// The keys that show.
  final Set<String> visible;

  /// The names of my own columns, in order.
  final List<String> custom;

  static ColumnConfig defaults() => const ColumnConfig(
        order: <String>[
          'title',
          'author',
          'fandom',
          'relationship',
          'status',
          'workStatus',
          'words',
          'rating',
          'priority',
          'added',
          'updated',
        ],
        visible: <String>{
          'title',
          'author',
          'status',
          'words',
          'rating',
          'updated',
        },
        custom: <String>[],
      );

  /// Every column that exists now: built-in and mine.
  List<LibraryColumn> get allColumns => <LibraryColumn>[
        for (final String key in order)
          if (key.startsWith(kCustomPrefix))
            LibraryColumn(
              key: key,
              label: key.substring(kCustomPrefix.length),
              custom: true,
            )
          else
            kBuiltInColumns.firstWhere(
              (LibraryColumn c) => c.key == key,
              orElse: () => LibraryColumn(key: key, label: key),
            ),
      ];

  /// The columns I see, in order.
  List<LibraryColumn> get shownColumns => <LibraryColumn>[
        for (final LibraryColumn c in allColumns)
          if (visible.contains(c.key)) c,
      ];

  ColumnConfig copyWith({
    List<String>? order,
    Set<String>? visible,
    List<String>? custom,
  }) =>
      ColumnConfig(
        order: order ?? this.order,
        visible: visible ?? this.visible,
        custom: custom ?? this.custom,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'order': order,
        'visible': visible.toList(),
        'custom': custom,
      };

  static ColumnConfig fromJson(Object? value) {
    if (value is! Map) {
      return defaults();
    }
    final ColumnConfig base = defaults();
    final List<String> order = <String>[
      for (final Object? key
          in (value['order'] as List<Object?>? ?? <Object?>[]))
        if (key is String) key,
    ];
    final List<String> custom = <String>[
      for (final Object? key
          in (value['custom'] as List<Object?>? ?? <Object?>[]))
        if (key is String && key.trim().isNotEmpty) key.trim(),
    ];
    final Set<String> visible = <String>{
      for (final Object? key
          in (value['visible'] as List<Object?>? ?? <Object?>[]))
        if (key is String) key,
    };
    // A column that no longer exists is dropped, so an old listing cannot break.
    final List<String> kept = <String>[
      for (final String key in order)
        if (key.startsWith(kCustomPrefix)
            ? custom.contains(key.substring(kCustomPrefix.length))
            : kBuiltInColumns.any((LibraryColumn c) => c.key == key))
          key,
    ];
    for (final LibraryColumn c in kBuiltInColumns) {
      if (!kept.contains(c.key)) {
        kept.add(c.key);
      }
    }
    for (final String name in custom) {
      final String key = '$kCustomPrefix$name';
      if (!kept.contains(key)) {
        kept.add(key);
      }
    }
    return ColumnConfig(
      order: kept.isEmpty ? base.order : kept,
      visible: visible.isEmpty
          ? base.visible
          : <String>{
              for (final String key in visible)
                if (kept.contains(key)) key
            },
      custom: custom,
    );
  }
}

/// The start of a key that means "my own column". Kept out of the way of the
/// built-in keys, which have no colon.
const String kCustomPrefix = 'custom:';

/// Where the column choice and my own values are kept.
const String kColumnSettingsKey = 'library.columns';
const String kCustomValuesKey = 'library.custom_values';

/// Reads and writes the column choice and my own column values.
class LibraryColumnStore {
  LibraryColumnStore(this._settings);

  final SettingsDao _settings;

  Future<ColumnConfig> load() async {
    final String? text = await _settings.read(kColumnSettingsKey);
    if (text == null || text.isEmpty) {
      return ColumnConfig.defaults();
    }
    try {
      return ColumnConfig.fromJson(jsonDecode(text));
    } on FormatException {
      return ColumnConfig.defaults();
    }
  }

  Future<void> save(ColumnConfig config) =>
      _settings.write(kColumnSettingsKey, jsonEncode(config.toJson()));

  late final JsonMapStore _values = JsonMapStore(_settings, kCustomValuesKey);

  /// Every custom value: work id, then column name, then the words I typed.
  Future<Map<String, Map<String, String>>> allValues() async {
    final Map<String, Object?> data = await _values.read();
    return <String, Map<String, String>>{
      for (final MapEntry<String, Object?> work in data.entries)
        work.key: <String, String>{
          for (final MapEntry<Object?, Object?> field
              in (work.value is Map ? work.value as Map : <String, Object?>{})
                  .entries)
            if (field.key is String)
              field.key! as String: '${field.value ?? ''}',
        },
    };
  }

  Future<void> _writeValues(Map<String, Map<String, String>> all) async {
    final Map<String, Object?> raw = <String, Object?>{
      for (final MapEntry<String, Map<String, String>> work in all.entries)
        work.key: work.value,
    };
    await _values.write(raw);
  }

  /// Drops my column words for works that are no longer in the library. No
  /// work is deleted here.
  Future<void> pruneValues(Set<int> liveWorkIds) => _values.prune(liveWorkIds);

  Future<Map<String, String>> valuesFor(int workId) async =>
      (await allValues())['$workId'] ?? <String, String>{};

  /// Sets one value. An empty value removes the key, so nothing blank is kept.
  Future<void> setValue(int workId, String column, String value) async {
    final Map<String, Map<String, String>> all = await allValues();
    final Map<String, String> forWork =
        Map<String, String>.from(all['$workId'] ?? <String, String>{});
    final String clean = value.trim();
    if (clean.isEmpty) {
      forWork.remove(column);
    } else {
      forWork[column] = clean;
    }
    if (forWork.isEmpty) {
      all.remove('$workId');
    } else {
      all['$workId'] = forWork;
    }
    await _writeValues(all);
  }

  /// Leaves the column out of the order and forgets its values. The works are
  /// not touched, and nothing is deleted from the library.
  Future<void> deleteColumn(ColumnConfig config, String name) async {
    final Map<String, Map<String, String>> all = await allValues();
    for (final Map<String, String> forWork in all.values) {
      forWork.remove(name);
    }
    all.removeWhere((_, Map<String, String> forWork) => forWork.isEmpty);
    await _writeValues(all);
    final String key = '$kCustomPrefix$name';
    await save(ColumnConfig(
      order: <String>[
        for (final String k in config.order)
          if (k != key) k
      ],
      visible: <String>{
        for (final String k in config.visible)
          if (k != key) k
      },
      custom: <String>[
        for (final String n in config.custom)
          if (n != name) n
      ],
    ));
  }

  Future<void> renameColumn(ColumnConfig config, String from, String to) async {
    final String clean = to.trim();
    if (clean.isEmpty || clean == from) {
      return;
    }
    final Map<String, Map<String, String>> all = await allValues();
    for (final Map<String, String> forWork in all.values) {
      if (forWork.containsKey(from)) {
        forWork[clean] = forWork.remove(from)!;
      }
    }
    await _writeValues(all);
    await save(ColumnConfig(
      order: <String>[
        for (final String k in config.order)
          if (k == '$kCustomPrefix$from') '$kCustomPrefix$clean' else k
      ],
      visible: <String>{
        for (final String k in config.visible)
          if (k == '$kCustomPrefix$from') '$kCustomPrefix$clean' else k
      },
      custom: <String>[
        for (final String n in config.custom)
          if (n == from) clean else n
      ],
    ));
  }
}
