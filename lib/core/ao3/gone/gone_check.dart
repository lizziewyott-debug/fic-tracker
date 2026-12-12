/// Whether AO3 still shows a work, and when the app last looked.
///
/// A work is never deleted from the library. The app only records what it saw:
/// the work is still there, AO3 no longer shows it, or the check could not be
/// made. The record lives in one settings key, so a backup carries it and the
/// database does not change.
library;

import '../../db/dao/settings_dao.dart';
import '../../models/work.dart';
import '../../settings/json_map_store.dart';

/// What the last check found.
enum GoneStatus {
  stillThere('Still on AO3'),
  gone('Gone from AO3'),
  couldNotCheck('Could not check');

  const GoneStatus(this.label);

  final String label;

  static GoneStatus fromName(Object? value) {
    final String text = value?.toString() ?? '';
    for (final GoneStatus status in GoneStatus.values) {
      if (status.name == text) {
        return status;
      }
    }
    return GoneStatus.couldNotCheck;
  }
}

/// One check: what the app saw, when, and a plain reason when it could not.
class GoneCheck {
  const GoneCheck({
    required this.status,
    required this.checkedAt,
    this.reason,
  });

  final GoneStatus status;
  final DateTime checkedAt;

  /// A plain sentence for the screen. Only set for [GoneStatus.couldNotCheck].
  final String? reason;

  bool get isGone => status == GoneStatus.gone;

  Map<String, Object?> toJson() => <String, Object?>{
        'status': status.name,
        'checkedAt': checkedAt.toUtc().millisecondsSinceEpoch,
        'reason': reason,
      };

  static GoneCheck? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final Object? at = value['checkedAt'];
    if (at is! int) {
      return null;
    }
    final Object? reason = value['reason'];
    return GoneCheck(
      status: GoneStatus.fromName(value['status']),
      checkedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toLocal(),
      reason: reason is String && reason.trim().isNotEmpty ? reason : null,
    );
  }
}

/// Where the last check of each work is kept.
const String kGoneCheckKey = 'ao3.gone_check';

class GoneCheckStore {
  GoneCheckStore(SettingsDao settings)
      : _map = JsonMapStore(settings, kGoneCheckKey);

  final JsonMapStore _map;

  Future<Map<int, GoneCheck>> all() async {
    final Map<String, Object?> data = await _map.read();
    final Map<int, GoneCheck> result = <int, GoneCheck>{};
    for (final MapEntry<String, Object?> entry in data.entries) {
      final int? id = int.tryParse(entry.key);
      final GoneCheck? check = GoneCheck.fromJson(entry.value);
      if (id != null && check != null) {
        result[id] = check;
      }
    }
    return result;
  }

  Future<GoneCheck?> forWork(int workId) async => (await all())[workId];

  Future<void> save(int workId, GoneCheck check) async {
    final Map<String, Object?> raw = <String, Object?>{
      for (final MapEntry<int, GoneCheck> entry in (await all()).entries)
        '${entry.key}': entry.value.toJson(),
      '$workId': check.toJson(),
    };
    await _map.write(raw);
  }

  /// Drops the record for these fics, so no badge shows and the next check is
  /// a fresh one. Only the record goes: the fic stays in the library.
  Future<Map<int, GoneCheck>> clear(Iterable<int> ids) async {
    final Map<int, GoneCheck> all = await this.all();
    final Map<int, GoneCheck> removed = <int, GoneCheck>{};
    for (final int id in ids) {
      final GoneCheck? check = all[id];
      if (check != null) {
        removed[id] = check;
      }
    }
    if (removed.isEmpty) {
      return removed;
    }
    await _map.write(<String, Object?>{
      for (final MapEntry<int, GoneCheck> entry in all.entries)
        if (!removed.containsKey(entry.key))
          '${entry.key}': entry.value.toJson(),
    });
    return removed;
  }

  /// Puts records back, for Undo.
  Future<void> restore(Map<int, GoneCheck> checks) async {
    if (checks.isEmpty) {
      return;
    }
    final Map<int, GoneCheck> all = await this.all();
    all.addAll(checks);
    await _map.write(<String, Object?>{
      for (final MapEntry<int, GoneCheck> entry in all.entries)
        '${entry.key}': entry.value.toJson(),
    });
  }

  /// Drops checks for works that are no longer in the library, so the key does
  /// not grow for ever. A check is only a record; no work is deleted here.
  Future<void> prune(Set<int> liveWorkIds) => _map.prune(liveWorkIds);
}

/// The works to check, oldest checked first, with a name for each.
///
/// Works with no AO3 link are left out: there is no page to read for them.
/// A work never checked comes before one checked long ago.
class GoneCheckPlan {
  const GoneCheckPlan(this.works);

  final List<Work> works;

  static GoneCheckPlan build(
    List<Work> works,
    Map<int, GoneCheck> checks, {
    Set<int> skip = const <int>{},
  }) {
    bool hasId(Work work) =>
        work.id != null && (work.ao3Id ?? '').trim().isNotEmpty;

    final List<Work> ready = <Work>[
      for (final Work work in works)
        if (hasId(work) && !skip.contains(work.id)) work,
    ];
    ready.sort((Work a, Work b) {
      final DateTime? left = checks[a.id]?.checkedAt;
      final DateTime? right = checks[b.id]?.checkedAt;
      if (left == null && right == null) {
        return (a.title).toLowerCase().compareTo(b.title.toLowerCase());
      }
      if (left == null) {
        return -1;
      }
      if (right == null) {
        return 1;
      }
      return left.compareTo(right);
    });
    return GoneCheckPlan(ready);
  }

  int get length => works.length;

  bool get isEmpty => works.isEmpty;
}
