/// The fics I keep out of the random pick.
///
/// The list is one settings key, so a backup carries it and the database does
/// not change. A fic on this list stays in every other place: it is only left
/// out when a random fic is picked.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';

class PickHideStore {
  PickHideStore(this._settings);

  /// The settings table key. One line of JSON, so a backup keeps it.
  static const String key = 'library.hidden_from_picks';

  final SettingsDao _settings;

  Future<Set<int>> ids() async {
    final String? text = await _settings.read(key);
    if (text == null || text.trim().isEmpty) {
      return <int>{};
    }
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is! List) {
        return <int>{};
      }
      return <int>{
        for (final Object? value in decoded)
          if (value is num) value.toInt(),
      };
    } on FormatException {
      return <int>{};
    }
  }

  Future<void> save(Set<int> ids) async {
    final List<int> sorted = ids.toList()..sort();
    if (sorted.isEmpty) {
      await _settings.remove(key);
      return;
    }
    await _settings.write(key, jsonEncode(sorted));
  }

  /// Hides or shows these fics. Returns the ids that changed.
  Future<Set<int>> setHidden(
    Iterable<int> ids, {
    required bool hidden,
  }) async {
    final Set<int> current = await this.ids();
    final Set<int> changed = <int>{};
    for (final int id in ids) {
      if (hidden && current.add(id)) {
        changed.add(id);
      }
      if (!hidden && current.remove(id)) {
        changed.add(id);
      }
    }
    if (changed.isNotEmpty) {
      await save(current);
    }
    return changed;
  }
}
