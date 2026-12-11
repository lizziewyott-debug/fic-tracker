/// The names I marked as the same person, and the main pairing I picked.
///
/// Merges are held in the `tag_merges` table. The chosen main pairing is one
/// setting, because it is about the work I am looking at, not about AO3.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../db/dao/settings_dao.dart';
import 'tag_rules.dart';

/// One row of `tag_merges`.
class TagMerge {
  const TagMerge({
    this.id,
    required this.kind,
    required this.fromName,
    required this.toName,
  });

  final int? id;

  /// "character" today. The column exists so other kinds can follow.
  final String kind;

  /// The name that goes away, as I typed it.
  final String fromName;

  /// The name that stays, as I typed it.
  final String toName;

  static TagMerge fromMap(Map<String, Object?> map) {
    return TagMerge(
      id: map['id'] as int?,
      kind: (map['kind'] as String?) ?? 'character',
      fromName: (map['from_name'] as String?) ?? '',
      toName: (map['to_name'] as String?) ?? '',
    );
  }

  String get fromKey => TagRules.comparisonKey(fromName);
  String get toKey => TagRules.comparisonKey(toName);
}

class TagMergeStore {
  TagMergeStore(Database db)
      : _db = db,
        _app = null;

  TagMergeStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  static const String mainPairingKey = 'tag_rules.main_pairing_override';

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  SettingsDao get _settings => SettingsDao(_database);

  /// Every merge, newest first.
  Future<List<TagMerge>> all() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'tag_merges',
      orderBy: 'created_at DESC',
    );
    return rows.map(TagMerge.fromMap).toList(growable: false);
  }

  /// Merges as "from key -> to key", ready for [TagRules.combineCharacters].
  Future<Map<String, String>> characterMerges() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'tag_merges',
      columns: <String>['from_name', 'to_name'],
      where: 'kind = ?',
      whereArgs: <Object?>['character'],
    );
    return <String, String>{
      for (final Map<String, Object?> row in rows)
        TagRules.comparisonKey((row['from_name'] as String?) ?? ''):
            TagRules.comparisonKey((row['to_name'] as String?) ?? ''),
    };
  }

  /// Marks two names as the same person.
  ///
  /// Nothing on AO3 changes and no tag is deleted: the merge only changes how
  /// the library counts and shows the name. A name cannot be merged into
  /// itself, and a merge that would make a loop is refused.
  Future<void> mergeCharacters(String fromName, String toName) async {
    final String from = fromName.trim();
    final String to = toName.trim();
    if (from.isEmpty || to.isEmpty) {
      throw const FormatException('Both names are needed.');
    }
    final String fromKey = TagRules.comparisonKey(from);
    final String toKey = TagRules.comparisonKey(to);
    if (fromKey == toKey) {
      throw const FormatException('Those are the same name.');
    }
    final Map<String, String> merges = await characterMerges();
    // Walk the chain that would start at `to`. If it ends at `from`, the merge
    // would make a loop.
    String current = toKey;
    final Set<String> seen = <String>{current};
    while (merges.containsKey(current)) {
      final String next = merges[current]!;
      if (!seen.add(next)) {
        break;
      }
      current = next;
    }
    if (current == fromKey) {
      throw const FormatException(
        'These two names are already linked the other way.',
      );
    }
    await _database.insert(
      'tag_merges',
      <String, Object?>{
        'kind': 'character',
        'from_name': from,
        'to_name': to,
        'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Removes a merge, by the name that was going away.
  Future<void> unmerge(String fromName) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'tag_merges',
      columns: <String>['id', 'from_name'],
      where: 'kind = ?',
      whereArgs: <Object?>['character'],
    );
    final String key = TagRules.comparisonKey(fromName);
    for (final Map<String, Object?> row in rows) {
      if (TagRules.comparisonKey((row['from_name'] as String?) ?? '') == key) {
        await _database.delete(
          'tag_merges',
          where: 'id = ?',
          whereArgs: <Object?>[row['id']],
        );
      }
    }
  }

  Future<String?> mainPairingOverride() async {
    final String? value = await _settings.read(mainPairingKey);
    final String text = (value ?? '').trim();
    return text.isEmpty ? null : text;
  }

  /// Picks the main pairing. An empty name puts the first AO3 tag back.
  Future<void> setMainPairingOverride(String? name) async {
    final String text = (name ?? '').trim();
    if (text.isEmpty) {
      await _settings.remove(mainPairingKey);
    } else {
      await _settings.write(mainPairingKey, text);
    }
  }
}
