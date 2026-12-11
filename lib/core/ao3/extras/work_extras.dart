/// Extra facts about one work: AO3's own numbers, and facts I add by hand.
///
/// No database change: both lists live in two settings keys, which are held in
/// the same library file as everything else, so a backup carries them.
library;

import '../../db/dao/settings_dao.dart';
import '../../settings/json_map_store.dart';

/// AO3's own numbers for a work, read from its page, with the time I read them.
class WorkExtras {
  const WorkExtras({
    this.kudos,
    this.hits,
    this.bookmarks,
    this.comments,
    this.collections,
    this.chaptersPosted,
    this.chaptersTotal,
    this.lastUpdated,
    this.fetchedAt,
  });

  final int? kudos;
  final int? hits;
  final int? bookmarks;
  final int? comments;
  final int? collections;

  /// The chapters AO3 showed at the same time, so a later change is visible.
  final int? chaptersPosted;
  final int? chaptersTotal;
  final DateTime? lastUpdated;

  /// When the app read the work's page.
  final DateTime? fetchedAt;

  /// True when the page gave no number at all.
  bool get isEmpty =>
      kudos == null &&
      hits == null &&
      bookmarks == null &&
      comments == null &&
      collections == null;

  String get chapterLabel {
    final int posted = chaptersPosted ?? 0;
    final int total = chaptersTotal ?? 0;
    if (posted == 0 && total == 0) {
      return '';
    }
    return total == 0 ? '$posted/?' : '$posted/$total';
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'kudos': kudos,
        'hits': hits,
        'bookmarks': bookmarks,
        'comments': comments,
        'collections': collections,
        'chaptersPosted': chaptersPosted,
        'chaptersTotal': chaptersTotal,
        'lastUpdated': lastUpdated?.toUtc().millisecondsSinceEpoch,
        'fetchedAt': fetchedAt?.toUtc().millisecondsSinceEpoch,
      };

  static WorkExtras fromJson(Object? value) {
    if (value is! Map) {
      return const WorkExtras();
    }
    int? number(String key) {
      final Object? raw = value[key];
      if (raw is int) {
        return raw;
      }
      if (raw is num) {
        return raw.toInt();
      }
      if (raw is String) {
        return int.tryParse(raw);
      }
      return null;
    }

    DateTime? date(String key) {
      final Object? raw = value[key];
      if (raw is int) {
        return DateTime.fromMillisecondsSinceEpoch(raw, isUtc: true).toLocal();
      }
      return null;
    }

    return WorkExtras(
      kudos: number('kudos'),
      hits: number('hits'),
      bookmarks: number('bookmarks'),
      comments: number('comments'),
      collections: number('collections'),
      chaptersPosted: number('chaptersPosted'),
      chaptersTotal: number('chaptersTotal'),
      lastUpdated: date('lastUpdated'),
      fetchedAt: date('fetchedAt'),
    );
  }
}

/// One fact I typed myself, for example "Mood" and "Slow and quiet".
class MyFact {
  const MyFact(this.label, this.value);

  final String label;
  final String value;
}

/// Where the AO3 numbers and my own facts are kept.
const String kWorkExtrasKey = 'work.ao3_extras';
const String kMyFactsKey = 'work.my_facts';

/// Reads and writes the extras. The same keys are in every backup.
class WorkExtrasStore {
  WorkExtrasStore(this._settings);

  final SettingsDao _settings;

  late final JsonMapStore _extras = JsonMapStore(_settings, kWorkExtrasKey);
  late final JsonMapStore _facts = JsonMapStore(_settings, kMyFactsKey);

  /// Drops AO3 numbers and my facts for works that are no longer in the
  /// library. No work is deleted here.
  Future<void> prune(Set<int> liveWorkIds) async {
    await _extras.prune(liveWorkIds);
    await _facts.prune(liveWorkIds);
  }

  Future<WorkExtras?> statsFor(int workId) async {
    final Map<String, Object?> all = await _extras.read();
    if (!all.containsKey('$workId')) {
      return null;
    }
    return WorkExtras.fromJson(all['$workId']);
  }

  Future<void> saveStats(int workId, WorkExtras extras) async {
    final Map<String, Object?> all = await _extras.read();
    all['$workId'] = extras.toJson();
    await _extras.write(all);
  }

  /// My own facts, in the order I added them.
  Future<List<MyFact>> factsFor(int workId) async {
    final Map<String, Object?> all = await _facts.read();
    final Object? raw = all['$workId'];
    if (raw is! Map) {
      return const <MyFact>[];
    }
    return <MyFact>[
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.key is String)
          MyFact(entry.key! as String, '${entry.value ?? ''}'),
    ];
  }

  /// Saves one fact. An empty value removes it. A label I already used is
  /// replaced in the same place, so the list keeps my order and the same fact
  /// is never listed twice.
  Future<void> setFact(int workId, String label, String value) async {
    final String cleanLabel = label.trim();
    final String cleanValue = value.trim();
    if (cleanLabel.isEmpty) {
      return;
    }
    final String lower = cleanLabel.toLowerCase();
    final Map<String, Object?> all = await _facts.read();
    final Map<String, Object?> forWork = <String, Object?>{};
    bool replaced = false;
    if (all['$workId'] is Map) {
      for (final MapEntry<Object?, Object?> entry
          in (all['$workId'] as Map).entries) {
        if (entry.key is! String) {
          continue;
        }
        final String key = entry.key! as String;
        if (key.toLowerCase() == lower) {
          replaced = true;
          if (cleanValue.isNotEmpty) {
            forWork[cleanLabel] = cleanValue;
          }
          continue;
        }
        forWork[key] = entry.value;
      }
    }
    if (!replaced && cleanValue.isNotEmpty) {
      forWork[cleanLabel] = cleanValue;
    }
    if (forWork.isEmpty) {
      all.remove('$workId');
    } else {
      all['$workId'] = forWork;
    }
    await _facts.write(all);
  }

  Future<void> removeFact(int workId, String label) =>
      setFact(workId, label, '');
}
