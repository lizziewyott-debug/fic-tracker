/// The names I marked as the same person or the same tag, and the main pairing
/// I picked.
///
/// Merges are held in the `tag_merges` table. Character names use the kind
/// `character`; tag groups use the kind `tag`. Nothing on AO3 changes: a merge
/// only changes how my library counts and shows a name, and I can undo it.
/// The chosen main pairing is one setting, because it is about the work I am
/// looking at, not about AO3.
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

  /// \"character\" or \"tag\".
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

  bool get isTagGroup => kind == 'tag';
}

class TagMergeStore {
  TagMergeStore(Database db)
      : _db = db,
        _app = null;

  TagMergeStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  static const String mainPairingKey = 'tag_rules.main_pairing_override';

  /// The kind used for tag groups.
  static const String tagKind = 'tag';

  /// The kind used for character names, which came first.
  static const String characterKind = 'character';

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

  /// Every tag group, newest first.
  Future<List<TagMerge>> tagMerges() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'tag_merges',
      where: 'kind = ?',
      whereArgs: <Object?>[tagKind],
      orderBy: 'created_at DESC',
    );
    return rows.map(TagMerge.fromMap).toList(growable: false);
  }

  /// Merges as \"from key -> to key\", ready for [TagRules.combineCharacters].
  Future<Map<String, String>> characterMerges() async {
    return _mergesOfKind(characterKind);
  }

  /// Every name in a tag group, as \"key -> key it becomes\", with chains
  /// followed to the end.
  ///
  /// A name that is not in any group is not in the map. The main name of a
  /// group points to itself, so every member can be found.
  Future<Map<String, String>> tagGroupMap() async {
    final Map<String, String> merges = await _mergesOfKind(tagKind);
    final Map<String, String> result = <String, String>{};
    for (final String key in merges.keys) {
      result[key] = _rootOf(key, merges);
    }
    return result;
  }

  /// The main name I typed for each group, as \"main key -> name\".
  Future<Map<String, String>> tagMainNames() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'tag_merges',
      columns: <String>['from_name', 'to_name'],
      where: 'kind = ?',
      whereArgs: <Object?>[tagKind],
    );
    final Map<String, String> merges = <String, String>{};
    for (final Map<String, Object?> row in rows) {
      merges[TagRules.comparisonKey((row['from_name'] as String?) ?? '')] =
          TagRules.comparisonKey((row['to_name'] as String?) ?? '');
    }
    final Map<String, String> names = <String, String>{};
    for (final Map<String, Object?> row in rows) {
      final String toName = (row['to_name'] as String?) ?? '';
      final String toKey = TagRules.comparisonKey(toName);
      names[_rootOf(toKey, merges)] = toName;
    }
    return names;
  }

  Future<Map<String, String>> _mergesOfKind(String kind) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'tag_merges',
      columns: <String>['from_name', 'to_name'],
      where: 'kind = ?',
      whereArgs: <Object?>[kind],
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
  Future<void> mergeCharacters(String fromName, String toName) {
    return _merge(characterKind, fromName, toName);
  }

  /// Puts two tag names in one group. The second name is the main name.
  ///
  /// The tags saved on each fic never change. Only the lists, filters and
  /// counts use the main name. \"Undo\" takes the group away again.
  Future<void> mergeTag(String fromName, String toName) {
    return _merge(tagKind, fromName, toName);
  }

  Future<void> _merge(String kind, String fromName, String toName) async {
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
    final Map<String, String> merges = await _mergesOfKind(kind);
    // Walk the chain that would start at the main name. If it ends at the
    // other name, the merge would make a loop.
    if (_rootOf(toKey, merges) == fromKey) {
      throw const FormatException(
        'These two names are already linked the other way.',
      );
    }
    await _database.insert(
      'tag_merges',
      <String, Object?>{
        'kind': kind,
        'from_name': from,
        'to_name': to,
        'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Removes a character merge, by the name that was going away.
  Future<void> unmerge(String fromName) {
    return _unmergeKind(characterKind, fromName);
  }

  /// Removes a tag group, by the name that was going away.
  Future<void> unmergeTag(String fromName) {
    return _unmergeKind(tagKind, fromName);
  }

  Future<void> _unmergeKind(String kind, String fromName) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'tag_merges',
      columns: <String>['id', 'from_name'],
      where: 'kind = ?',
      whereArgs: <Object?>[kind],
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

  /// Follows a chain of merges to its end. A loop stops at its first step.
  static String _rootOf(String key, Map<String, String> merges) {
    String current = key;
    final Set<String> seen = <String>{current};
    while (true) {
      final String? next = merges[current];
      if (next == null || next == current || !seen.add(next)) {
        return current;
      }
      current = next;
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
