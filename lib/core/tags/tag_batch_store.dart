/// Stores for Stage 3 tag tools: saved tag presets and the history of tag
/// changes made in the app only, with the old tags kept so they can be undone.
///
/// Both live in this profile's settings table as JSON. A backup carries them
/// with the library. Presets also travel in sync files. Nothing here deletes a
/// bookmark or touches AO3.
library;

import 'dart:convert';
import 'dart:math';

import '../db/app_database.dart';
import '../db/dao/settings_dao.dart';
import 'tag_workshop.dart';

/// Saved tag presets, kept under one settings key.
class TagPresetStore {
  TagPresetStore(this._settings);

  TagPresetStore.fromAppDatabase(AppDatabase app)
      : _settings = SettingsDao.fromAppDatabase(app);

  final SettingsDao _settings;

  /// The settings key. One JSON object, so a backup and a sync file carry it.
  static const String settingsKey = 'tag.presets';

  Future<List<TagPreset>> list() async {
    final String? text = await _settings.read(settingsKey);
    if (text == null || text.trim().isEmpty) {
      return <TagPreset>[];
    }
    try {
      final Object? data = jsonDecode(text);
      final Object? raw =
          data is Map ? data['presets'] : (data is List ? data : null);
      if (raw is! List) {
        return <TagPreset>[];
      }
      final List<TagPreset> presets = <TagPreset>[];
      for (final Object? item in raw) {
        final TagPreset? preset = TagPreset.fromJson(item);
        if (preset != null) {
          presets.add(preset);
        }
      }
      presets.sort((TagPreset a, TagPreset b) =>
          a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return presets;
    } on FormatException {
      // A damaged entry gives an empty list, never a broken screen.
      return <TagPreset>[];
    }
  }

  /// Saves a preset, replacing the one with the same id when it exists.
  Future<TagPreset> save({
    String? id,
    required String name,
    required List<String> tags,
  }) async {
    final String cleanName = cleanTagName(name);
    if (cleanName.isEmpty) {
      throw const FormatException('A preset needs a name.');
    }
    final List<String> cleanTags = <String>[];
    final Set<String> seen = <String>{};
    for (final String raw in tags) {
      final String tag = cleanTagName(raw);
      if (tag.isNotEmpty && seen.add(tagWorkshopKey(tag))) {
        cleanTags.add(tag);
      }
    }
    final List<TagPreset> all = await list();
    final String presetId = id ??
        '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
    final TagPreset preset = TagPreset(
      id: presetId,
      name: cleanName,
      tags: List<String>.unmodifiable(cleanTags),
    );
    final List<TagPreset> next = <TagPreset>[
      for (final TagPreset item in all)
        if (item.id != presetId) item,
      preset,
    ];
    await _write(next);
    return preset;
  }

  Future<void> delete(String id) async {
    final List<TagPreset> all = await list();
    final List<TagPreset> next =
        all.where((TagPreset preset) => preset.id != id).toList();
    if (next.length != all.length) {
      await _write(next);
    }
  }

  /// Every tag name in any preset, for the "Never used" list.
  Future<List<String>> allTags() async {
    final List<String> names = <String>[];
    for (final TagPreset preset in await list()) {
      names.addAll(preset.tags);
    }
    return names;
  }

  Future<void> _write(List<TagPreset> presets) async {
    await _settings.write(
      settingsKey,
      jsonEncode(<String, Object?>{
        'version': 1,
        'presets': <Object?>[
          for (final TagPreset preset in presets) preset.toJson(),
        ],
      }),
    );
  }
}

/// One fic's change made in the app only, with the old tags kept for Undo.
class TagLocalHistoryEntry {
  const TagLocalHistoryEntry({
    required this.id,
    required this.batchId,
    required this.at,
    required this.workId,
    required this.bookmarkId,
    required this.workTitle,
    required this.before,
    required this.after,
    required this.action,
    this.undone = false,
  });

  final String id;
  final String batchId;
  final DateTime at;
  final int? workId;
  final String bookmarkId;
  final String workTitle;
  final List<String> before;
  final List<String> after;
  final String action;
  final bool undone;

  TagLocalHistoryEntry copyWith({bool? undone}) => TagLocalHistoryEntry(
        id: id,
        batchId: batchId,
        at: at,
        workId: workId,
        bookmarkId: bookmarkId,
        workTitle: workTitle,
        before: before,
        after: after,
        action: action,
        undone: undone ?? this.undone,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'batch': batchId,
        'at': at.toUtc().toIso8601String(),
        if (workId != null) 'work': workId,
        'bookmark': bookmarkId,
        'title': workTitle,
        'before': before,
        'after': after,
        'action': action,
        'undone': undone,
      };

  static TagLocalHistoryEntry? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = '${value['id'] ?? ''}'.trim();
    if (id.isEmpty) {
      return null;
    }
    List<String> names(Object? raw) => <String>[
          if (raw is List)
            for (final Object? item in raw)
              if (item is String && item.trim().isNotEmpty) item.trim(),
        ];
    return TagLocalHistoryEntry(
      id: id,
      batchId: '${value['batch'] ?? id}',
      at: DateTime.tryParse('${value['at'] ?? ''}')?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
      workId: value['work'] is int ? value['work']! as int : null,
      bookmarkId: '${value['bookmark'] ?? ''}',
      workTitle: '${value['title'] ?? ''}',
      before: names(value['before']),
      after: names(value['after']),
      action: '${value['action'] ?? ''}',
      undone: value['undone'] == true,
    );
  }
}

/// The history of tag changes made in the app only.
class TagLocalHistoryStore {
  TagLocalHistoryStore(this._settings);

  TagLocalHistoryStore.fromAppDatabase(AppDatabase app)
      : _settings = SettingsDao.fromAppDatabase(app);

  final SettingsDao _settings;

  /// The settings key. A backup carries it with the library.
  static const String settingsKey = 'tag.localHistory';

  static const int keep = 500;

  Future<List<TagLocalHistoryEntry>> history({int limit = 100}) async {
    final List<TagLocalHistoryEntry> all = await _all();
    all.sort((TagLocalHistoryEntry a, TagLocalHistoryEntry b) =>
        b.at.compareTo(a.at));
    if (limit > 0 && all.length > limit) {
      return all.sublist(0, limit);
    }
    return all;
  }

  Future<void> addAll(List<TagLocalHistoryEntry> entries) async {
    if (entries.isEmpty) {
      return;
    }
    final List<TagLocalHistoryEntry> all = await _all();
    all.addAll(entries);
    all.sort((TagLocalHistoryEntry a, TagLocalHistoryEntry b) =>
        b.at.compareTo(a.at));
    final List<TagLocalHistoryEntry> kept =
        all.length > keep ? all.sublist(0, keep) : all;
    await _write(kept);
  }

  Future<void> markBatchUndone(String batchId) async {
    final List<TagLocalHistoryEntry> all = await _all();
    bool changed = false;
    final List<TagLocalHistoryEntry> next = <TagLocalHistoryEntry>[
      for (final TagLocalHistoryEntry entry in all)
        if (entry.batchId == batchId && !entry.undone)
          () {
            changed = true;
            return entry.copyWith(undone: true);
          }()
        else
          entry,
    ];
    if (changed) {
      await _write(next);
    }
  }

  /// Every tag name in the history, so a tag that was removed everywhere can
  /// still show under "Never used".
  Future<List<String>> knownTagNames() async {
    final List<String> names = <String>[];
    for (final TagLocalHistoryEntry entry in await _all()) {
      names.addAll(entry.before);
      names.addAll(entry.after);
    }
    return names;
  }

  Future<List<TagLocalHistoryEntry>> _all() async {
    final String? text = await _settings.read(settingsKey);
    if (text == null || text.trim().isEmpty) {
      return <TagLocalHistoryEntry>[];
    }
    try {
      final Object? data = jsonDecode(text);
      if (data is! List) {
        return <TagLocalHistoryEntry>[];
      }
      final List<TagLocalHistoryEntry> entries = <TagLocalHistoryEntry>[];
      for (final Object? item in data) {
        final TagLocalHistoryEntry? entry = TagLocalHistoryEntry.fromJson(item);
        if (entry != null) {
          entries.add(entry);
        }
      }
      return entries;
    } on FormatException {
      return <TagLocalHistoryEntry>[];
    }
  }

  Future<void> _write(List<TagLocalHistoryEntry> entries) async {
    await _settings.write(
      settingsKey,
      jsonEncode(<Object?>[
        for (final TagLocalHistoryEntry entry in entries) entry.toJson(),
      ]),
    );
  }
}
