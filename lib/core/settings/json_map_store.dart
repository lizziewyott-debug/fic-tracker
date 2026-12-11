/// One settings key that holds a JSON map, read and written in one place.
///
/// Several small stores keep their entries as `{"<work id>": {...}}` in a
/// settings key. This helper holds that pattern once:
/// - a damaged line gives an empty map and never throws;
/// - a write that changes nothing is skipped, so the file is not touched;
/// - entries for works that are no longer in the library can be removed.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';

class JsonMapStore {
  JsonMapStore(this._settings, this.key);

  final SettingsDao _settings;

  /// The settings key this map lives in.
  final String key;

  /// Every entry. A damaged line gives an empty map.
  Future<Map<String, Object?>> read() async {
    final String? text = await _settings.read(key);
    if (text == null || text.isEmpty) {
      return <String, Object?>{};
    }
    try {
      final Object? data = jsonDecode(text);
      if (data is Map) {
        return <String, Object?>{
          for (final MapEntry<Object?, Object?> entry in data.entries)
            if (entry.key is String) entry.key! as String: entry.value,
        };
      }
    } on FormatException {
      // A damaged line must never stop a screen from opening.
    }
    return <String, Object?>{};
  }

  /// Writes the whole map. A write that changes nothing is skipped.
  Future<void> write(Map<String, Object?> values) async {
    final String text = jsonEncode(values);
    final String? current = await _settings.read(key);
    if (current == text) {
      return;
    }
    await _settings.write(key, text);
  }

  /// Saves one entry.
  Future<void> put(String id, Object? value) async {
    final Map<String, Object?> all = await read();
    all[id] = value;
    await write(all);
  }

  /// Removes one entry.
  Future<void> remove(String id) async {
    final Map<String, Object?> all = await read();
    if (all.remove(id) != null) {
      await write(all);
    }
  }

  /// Drops entries whose id is not in [liveIds]. Only entries with a number as
  /// their key can be checked; any other key is kept.
  Future<void> prune(Set<int> liveIds) async {
    final Map<String, Object?> all = await read();
    final Map<String, Object?> kept = <String, Object?>{};
    bool removed = false;
    for (final MapEntry<String, Object?> entry in all.entries) {
      final int? id = int.tryParse(entry.key);
      if (id != null && !liveIds.contains(id)) {
        removed = true;
        continue;
      }
      kept[entry.key] = entry.value;
    }
    if (removed) {
      await write(kept);
    }
  }
}
