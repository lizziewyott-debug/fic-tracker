/// My own tag groups: a name I choose, such as "Angst", over several tags.
///
/// A group is a way to ask for several tags at once. It never changes a tag on
/// a fic: the tags stay exactly as AO3 wrote them, and every list still shows
/// the real tag. A group can be used in a filter, a smart shelf, a search and a
/// count, and I can rename it, change its tags or undo the whole group.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import 'tag_rules.dart';

class TagGroup {
  const TagGroup({
    this.id,
    required this.name,
    required this.tags,
    this.updatedAt,
  });

  final int? id;
  final String name;

  /// The tags in the group, as they are written on my fics.
  final List<String> tags;

  final DateTime? updatedAt;

  /// The name used to compare two groups.
  String get key => TagRules.comparisonKey(name);

  /// True when this group covers [tag], by the same rules as a filter.
  bool covers(String tag) {
    final String want = TagRules.comparisonKey(tag);
    if (want.isEmpty) {
      return false;
    }
    for (final String name in tags) {
      if (TagRules.comparisonKey(name) == want) {
        return true;
      }
      if (TagRules.hasSlash(name) || TagRules.hasAmpersand(name)) {
        if (TagRules.hasSlash(tag) || TagRules.hasAmpersand(tag)) {
          if (TagRules.pairKey(name) == TagRules.pairKey(tag) &&
              TagRules.hasAmpersand(name) == TagRules.hasAmpersand(tag)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  TagGroup copyWith({String? name, List<String>? tags}) => TagGroup(
        id: id,
        name: name ?? this.name,
        tags: tags ?? this.tags,
        updatedAt: DateTime.now(),
      );
}

class TagGroupStore {
  TagGroupStore(Database db)
      : _db = db,
        _app = null;

  TagGroupStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  /// Every group, by name.
  Future<List<TagGroup>> all() async {
    final List<Map<String, Object?>> groups = await _database.query(
      'tag_groups',
      orderBy: 'name COLLATE NOCASE',
    );
    final List<Map<String, Object?>> members = await _database.query(
      'tag_group_tags',
      orderBy: 'position, tag_name COLLATE NOCASE',
    );
    final Map<int, List<String>> tags = <int, List<String>>{};
    for (final Map<String, Object?> row in members) {
      final int? groupId = (row['group_id'] as num?)?.toInt();
      final String name = (row['tag_name'] as String?)?.trim() ?? '';
      if (groupId == null || name.isEmpty) {
        continue;
      }
      tags.putIfAbsent(groupId, () => <String>[]).add(name);
    }
    return <TagGroup>[
      for (final Map<String, Object?> row in groups)
        TagGroup(
          id: (row['id'] as num?)?.toInt(),
          name: (row['name'] as String?) ?? '',
          tags: tags[(row['id'] as num?)?.toInt()] ?? const <String>[],
          updatedAt: _date(row['updated_at']),
        ),
    ];
  }

  /// The groups as "name key -> the tags it covers", for a filter or a search.
  Future<Map<String, List<String>>> map() async {
    final Map<String, List<String>> result = <String, List<String>>{};
    for (final TagGroup group in await all()) {
      result[group.key] = group.tags;
    }
    return result;
  }

  Future<TagGroup?> byName(String name) async {
    final String key = TagRules.comparisonKey(name);
    for (final TagGroup group in await all()) {
      if (group.key == key) {
        return group;
      }
    }
    return null;
  }

  /// Makes a group. A name that is already used is refused, so two groups
  /// cannot quietly cover the same word.
  Future<TagGroup> create(String name, List<String> tags) async {
    final String clean = name.trim();
    if (clean.isEmpty) {
      throw const FormatException('A group needs a name.');
    }
    final List<String> members = _cleanTags(tags);
    if (members.isEmpty) {
      throw const FormatException('A group needs at least one tag.');
    }
    if (await byName(clean) != null) {
      throw FormatException('“$clean” is already a group.');
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    final int id = await _database.insert('tag_groups', <String, Object?>{
      'name': clean,
      'created_at': now,
      'updated_at': now,
    });
    await _writeTags(id, members);
    return TagGroup(id: id, name: clean, tags: members);
  }

  /// Saves the name and the tags of an existing group.
  Future<void> update(
    int id, {
    required String name,
    required List<String> tags,
  }) async {
    final String clean = name.trim();
    if (clean.isEmpty) {
      throw const FormatException('A group needs a name.');
    }
    final List<String> members = _cleanTags(tags);
    if (members.isEmpty) {
      throw const FormatException('A group needs at least one tag.');
    }
    final TagGroup? other = await byName(clean);
    if (other != null && other.id != id) {
      throw FormatException('“$clean” is already a group.');
    }
    await _database.update(
      'tag_groups',
      <String, Object?>{
        'name': clean,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
    await _writeTags(id, members);
  }

  Future<void> remove(int id) async {
    await _database
        .delete('tag_groups', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  /// Puts a group back exactly as it was, for an undo. A new row is made when
  /// the old row is gone.
  Future<void> restore(TagGroup group) async {
    if (group.id == null || await _exists(group.id!)) {
      await update(group.id!, name: group.name, tags: group.tags);
      return;
    }
    await create(group.name, group.tags);
  }

  Future<bool> _exists(int id) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'tag_groups',
      columns: <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> _writeTags(int groupId, List<String> tags) async {
    await _database.transaction<void>((Transaction txn) async {
      await txn.delete(
        'tag_group_tags',
        where: 'group_id = ?',
        whereArgs: <Object?>[groupId],
      );
      for (int i = 0; i < tags.length; i++) {
        await txn.insert('tag_group_tags', <String, Object?>{
          'group_id': groupId,
          'tag_name': tags[i],
          'position': i,
        });
      }
    });
  }

  /// Tags kept once each, in the order I added them.
  static List<String> _cleanTags(List<String> tags) {
    final List<String> result = <String>[];
    final Set<String> seen = <String>{};
    for (final String tag in tags) {
      final String clean = tag.trim();
      final String key = TagRules.comparisonKey(clean);
      if (key.isEmpty || !seen.add(key)) {
        continue;
      }
      result.add(clean);
    }
    return result;
  }

  static DateTime? _date(Object? value) {
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    return null;
  }
}
