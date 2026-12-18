/// Remembers which fics have already had a status choice after a sync.
///
/// A fic whose AO3 bookmark has no status tag is offered until I choose a
/// status or keep Pending. After that it is not offered again until its AO3
/// bookmark gains and then loses a status tag.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';

class StatusChoiceStore {
  StatusChoiceStore(this._settings);

  /// The settings table key. One line of JSON, so a backup keeps it too.
  static const String key = 'status.choiceAnswered';

  final SettingsDao _settings;

  Future<Set<int>> answered() async {
    final String? raw = await _settings.read(key);
    if (raw == null || raw.isEmpty) {
      return <int>{};
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List<Object?>) {
        return <int>{};
      }
      return decoded.whereType<num>().map((num value) => value.toInt()).toSet();
    } on Object {
      return <int>{};
    }
  }

  Future<void> remember(Iterable<int> ids) async {
    final Set<int> current = await answered();
    final int before = current.length;
    current.addAll(ids);
    if (current.length == before) {
      return;
    }
    await _settings.write(key, jsonEncode(current.toList()..sort()));
  }

  Future<void> forget(Iterable<int> ids) async {
    final Set<int> current = await answered();
    bool changed = false;
    for (final int id in ids) {
      if (current.remove(id)) {
        changed = true;
      }
    }
    if (!changed) {
      return;
    }
    await _settings.write(key, jsonEncode(current.toList()..sort()));
  }
}

/// Remembers a status change made by hand, so a later sync keeps it and does
/// not offer the fic in the chooser again.
Future<void> rememberManualChoice(
  SettingsDao settings,
  Iterable<int> ids,
) async {
  try {
    await StatusChoiceStore(settings).remember(ids);
  } on Object {
    // The status is saved. A missing marker only means a sync may ask again.
  }
}
