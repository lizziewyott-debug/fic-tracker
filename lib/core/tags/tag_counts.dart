/// How many works carry each tag, read from the library.
///
/// The count is "works", not "tag rows": one work adds one, even if AO3 lists
/// the same tag twice on it.
library;

import '../db/app_database.dart';
import '../models/enums.dart';
import 'tag_rules.dart';

class TagCounts {
  TagCounts.fromAppDatabase(AppDatabase app) : _app = app;

  final AppDatabase _app;

  /// Every tag of one kind, most used first.
  Future<List<TagCount>> ofKind(TagKind kind, {int limit = 500}) async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT t.name AS name, COUNT(DISTINCT wt.work_id) AS uses '
      'FROM tags t LEFT JOIN work_tags wt ON wt.tag_id = t.id '
      'WHERE t.kind = ? GROUP BY t.id ORDER BY uses DESC, t.name COLLATE NOCASE '
      'LIMIT ?',
      <Object?>[kind.dbValue, limit],
    );
    return _toCounts(rows);
  }

  /// Every relationship tag, with the two persons put in the same order, so
  /// "A/B" and "B/A" arrive as one entry.
  Future<List<TagCount>> relationshipsCombined() async {
    return TagRules.combineRelationships(await ofKind(TagKind.relationship));
  }

  /// Every character name, with my merges applied.
  Future<List<TagCount>> charactersCombined() async {
    final List<Map<String, Object?>> rows = await _app.db.query(
      'tag_merges',
      columns: <String>['from_name', 'to_name'],
      where: 'kind = ?',
      whereArgs: <Object?>['character'],
    );
    final Map<String, String> merges = <String, String>{
      for (final Map<String, Object?> row in rows)
        TagRules.comparisonKey((row['from_name'] as String?) ?? ''):
            TagRules.comparisonKey((row['to_name'] as String?) ?? ''),
    };
    return TagRules.combineCharacters(
      await ofKind(TagKind.character),
      merges,
    );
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
