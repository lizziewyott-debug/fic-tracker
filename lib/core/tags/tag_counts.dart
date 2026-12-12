/// How many fics carry each tag, read from the library.
///
/// The count is "fics", not "tag rows": one fic adds one, even if AO3 lists the
/// same tag twice on it. My tag groups are used here, so "Fluff" and
/// "Pure Fluff" show as one line with one count. The tags saved on each fic do
/// not change.
library;

import '../db/app_database.dart';
import '../models/enums.dart';
import 'tag_merge_store.dart';
import 'tag_rules.dart';

class TagCounts {
  TagCounts.fromAppDatabase(AppDatabase app) : _app = app;

  final AppDatabase _app;

  /// Every tag of one kind, most used first.
  ///
  /// [grouped] is true by default, so names in one tag group count together
  /// under the main name.
  Future<List<TagCount>> ofKind(
    TagKind kind, {
    int limit = 500,
    bool grouped = true,
  }) async {
    // Read a little more than asked for, because grouping can join rows.
    final int read = grouped ? (limit * 4).clamp(limit, 2000) : limit;
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT t.name AS name, COUNT(DISTINCT wt.work_id) AS uses '
      'FROM tags t LEFT JOIN work_tags wt ON wt.tag_id = t.id '
      'WHERE t.kind = ? GROUP BY t.id ORDER BY uses DESC, t.name COLLATE NOCASE '
      'LIMIT ?',
      <Object?>[kind.dbValue, read],
    );
    final List<TagCount> counts = _toCounts(rows);
    if (!grouped) {
      return counts;
    }
    final TagMergeStore store = TagMergeStore.fromAppDatabase(_app);
    final Map<String, String> groups = await store.tagGroupMap();
    if (groups.isEmpty) {
      return counts;
    }
    final Map<String, String> mainNames = await store.tagMainNames();
    return combineGroups(counts, groups, mainNames, limit: limit);
  }

  /// Every relationship tag, with the two persons put in the same order, so
  /// "A/B" and "B/A" arrive as one entry.
  Future<List<TagCount>> relationshipsCombined() async {
    return TagRules.combineRelationships(await ofKind(TagKind.relationship));
  }

  /// Every character name, with my merges applied.
  Future<List<TagCount>> charactersCombined() async {
    final Map<String, String> merges =
        await TagMergeStore.fromAppDatabase(_app).characterMerges();
    return TagRules.combineCharacters(
      await ofKind(TagKind.character),
      merges,
    );
  }

  /// Joins the counts of names in one group under the group's main name.
  ///
  /// [groups] maps a name key to the key of its group. [mainNames] gives the
  /// name to show for a group. A group without a main name shows the spelling
  /// used by the most fics.
  static List<TagCount> combineGroups(
    List<TagCount> counts,
    Map<String, String> groups,
    Map<String, String> mainNames, {
    int? limit,
  }) {
    final Map<String, Map<String, int>> spellings =
        <String, Map<String, int>>{};
    for (final TagCount tag in counts) {
      if (tag.count <= 0) {
        continue;
      }
      final String key = TagRules.comparisonKey(tag.name);
      final String root = _rootOf(key, groups);
      final Map<String, int> group =
          spellings.putIfAbsent(root, () => <String, int>{});
      group[tag.name] = (group[tag.name] ?? 0) + tag.count;
    }
    final List<TagCount> result = <TagCount>[];
    for (final MapEntry<String, Map<String, int>> entry in spellings.entries) {
      int total = 0;
      for (final int count in entry.value.values) {
        total += count;
      }
      final String? main = mainNames[entry.key];
      result.add(TagCount(main ?? TagRules.shownName(entry.value), total));
    }
    result.sort((TagCount a, TagCount b) {
      final int byCount = b.count.compareTo(a.count);
      if (byCount != 0) {
        return byCount;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    if (limit != null && result.length > limit) {
      return result.sublist(0, limit);
    }
    return result;
  }

  static String _rootOf(String key, Map<String, String> groups) {
    final String? next = groups[key];
    return next ?? key;
  }

  static List<TagCount> _toCounts(List<Map<String, Object?>> rows) {
    return <TagCount>[
      for (final Map<String, Object?> row in rows)
        TagCount(
          (row['name'] as String?) ?? '',
          ((row['uses'] as num?) ?? 0).toInt(),
        ),
    ];
  }
}
