/// Where a stopped sync got to, so the next step continues from the same page.
///
/// Bookmark pages use [BookmarkImportProgress] (the page number is already
/// saved after each finished page). This file keeps the phase and the fic
/// pages still to read. It lives in the settings table, so a backup keeps it.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';

class SyncCheckpoint {
  const SyncCheckpoint({
    this.phase = 'bookmarks',
    this.workAo3Ids = const <String>[],
    this.workIndex = 0,
  });

  /// 'bookmarks' or 'works'.
  final String phase;

  /// Fic pages chosen for this run, in order.
  final List<String> workAo3Ids;

  /// How many of [workAo3Ids] are already read.
  final int workIndex;

  bool get isWorks => phase == 'works';

  SyncCheckpoint copyWith({
    String? phase,
    List<String>? workAo3Ids,
    int? workIndex,
  }) {
    return SyncCheckpoint(
      phase: phase ?? this.phase,
      workAo3Ids: workAo3Ids ?? this.workAo3Ids,
      workIndex: workIndex ?? this.workIndex,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'phase': phase,
        'workAo3Ids': workAo3Ids,
        'workIndex': workIndex,
      };

  static SyncCheckpoint? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final String phase = (raw['phase'] as String?) ?? 'bookmarks';
    if (phase != 'bookmarks' && phase != 'works') {
      return null;
    }
    return SyncCheckpoint(
      phase: phase,
      workAo3Ids: <String>[
        if (raw['workAo3Ids'] is List)
          for (final Object? item in raw['workAo3Ids']! as List)
            if (item is String && item.trim().isNotEmpty) item,
      ],
      workIndex: (raw['workIndex'] as num?)?.toInt() ?? 0,
    );
  }

  String encode() => jsonEncode(toJson());
}

class SyncCheckpointStore {
  SyncCheckpointStore(this._settings);

  final SettingsDao _settings;

  static const String key = 'sync.checkpoint';

  Future<SyncCheckpoint?> load() async {
    try {
      final String? raw = await _settings.read(key);
      if (raw == null || raw.trim().isEmpty) {
        return null;
      }
      return SyncCheckpoint.fromJson(jsonDecode(raw));
    } on Object {
      return null;
    }
  }

  Future<void> save(SyncCheckpoint value) =>
      _settings.write(key, value.encode());

  Future<void> clear() => _settings.remove(key);
}
