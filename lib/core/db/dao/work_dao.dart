/// Reading and writing works in the library.
///
/// There is no delete here on purpose. MASTER_PROMPT.md forbids deleting a
/// bookmark, so the app has no delete path. A work that AO3 removed is flagged
/// with [Work.isDeletedOnAo3] and stays in the library.
library;

import 'package:sqflite/sqflite.dart';

import '../../tags/tag_group_store.dart';
import '../app_database.dart';
import '../../tags/tag_merge_store.dart';
import '../../tags/tag_rules.dart';
import '../../models/author.dart';
import '../../models/enums.dart';
import '../../models/tag.dart';
import '../../models/work.dart';
import '../../models/work_query.dart';

class _Where {
  _Where(this.sql, this.args);

  final String sql;
  final List<Object?> args;
}

class WorkDao {
  WorkDao(Database db)
      : _db = db,
        _app = null;

  /// Reads the handle from [AppDatabase] on every call, so the data objects keep
  /// working after a restore closes and reopens the library.
  WorkDao.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  /// SQLite has a limit on the number of host parameters. Stay well under it.
  static const int _maxInList = 400;

  Future<List<Work>> list(WorkQuery query) async {
    final _Where where = await _buildWhere(query);
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT w.* FROM works w ${where.sql} ORDER BY ${_orderBy(query)} '
      'LIMIT ? OFFSET ?',
      <Object?>[...where.args, query.limit, query.offset],
    );
    return _withRelations(rows);
  }

  /// Every work, including the ones AO3 removed or I hid. Used by an export,
  /// so a sync file always carries the whole library.
  Future<List<Work>> all() async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT w.* FROM works w ORDER BY w.id',
    );
    return _withRelations(rows);
  }

  Future<int> count(WorkQuery query) async {
    final _Where where = await _buildWhere(query);
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT COUNT(*) AS n FROM works w ${where.sql}',
      where.args,
    );
    final Object? value = rows.isEmpty ? null : rows.first['n'];
    return value is int ? value : 0;
  }

  /// Reads many fics by id, with their authors and tags.
  ///
  /// The selection bar uses this: "select all in this list" ticks fics that
  /// are not on screen, so their current values must be read before a dialog
  /// can show them.
  Future<List<Work>> findByIds(List<int> ids) async {
    if (ids.isEmpty) {
      return const <Work>[];
    }
    final Map<int, Work> byId = <int, Work>{};
    for (int start = 0; start < ids.length; start += _maxInList) {
      final List<int> slice = ids.sublist(
        start,
        (start + _maxInList) > ids.length ? ids.length : start + _maxInList,
      );
      final List<Map<String, Object?>> rows = await _database.query(
        'works',
        where: 'id IN (${List<String>.filled(slice.length, '?').join(',')})',
        whereArgs: slice,
      );
      for (final Work work in await _withRelations(rows)) {
        byId[work.id!] = work;
      }
    }
    return <Work>[
      for (final int id in ids)
        if (byId[id] != null) byId[id]!
    ];
  }

  /// Every fic id that matches [query], in the list's own order.
  ///
  /// "Select all in this list" uses this, so it also ticks the fics that are
  /// not on screen. It reads ids only, so 10,000 of them is cheap.
  Future<List<int>> idsFor(WorkQuery query) async {
    final _Where where = await _buildWhere(query);
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT w.id AS id FROM works w ${where.sql} ORDER BY ${_orderBy(query)}',
      where.args,
    );
    return <int>[
      for (final Map<String, Object?> row in rows) (row['id']! as num).toInt(),
    ];
  }

  Future<Work?> findById(int id) async {
    final List<Map<String, Object?>> rows = await _database.query('works',
        where: 'id = ?', whereArgs: <Object?>[id], limit: 1);
    if (rows.isEmpty) {
      return null;
    }
    final List<Work> works = await _withRelations(rows);
    return works.isEmpty ? null : works.first;
  }

  /// Finds the fic that owns a given AO3 bookmark ID, when one exists.
  Future<Work?> findByBookmarkId(String bookmarkId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'works',
      where: 'bookmark_id = ?',
      whereArgs: <Object?>[bookmarkId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final List<Work> works = await _withRelations(rows);
    return works.isEmpty ? null : works.first;
  }

  /// True when this AO3 bookmark ID is already in the library.
  Future<bool> hasBookmarkId(String bookmarkId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'works',
      columns: <String>['id'],
      where: 'bookmark_id = ?',
      whereArgs: <Object?>[bookmarkId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<Work?> findByAo3Id(String ao3Id) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'works',
      where: 'ao3_id = ?',
      whereArgs: <Object?>[ao3Id],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final List<Work> works = await _withRelations(rows);
    return works.isEmpty ? null : works.first;
  }

  Future<int> insert(Work work) {
    return _database.transaction<int>((Transaction txn) async {
      final int id = await _insertRow(txn, work);
      await _saveRelations(txn, id, work);
      return id;
    });
  }

  /// Used by the sample data tool and tests. One transaction keeps it quick.
  Future<void> insertMany(List<Work> works) async {
    if (works.isEmpty) {
      return;
    }
    await _database.transaction<void>((Transaction txn) async {
      // Authors and tags repeat a lot, so look them up once and keep them in
      // memory. This keeps 10,000 works to a few seconds instead of a minute.
      final Map<String, int> authorCache = <String, int>{};
      final Map<String, int> tagCache = <String, int>{};
      for (final Map<String, Object?> row
          in await txn.query('authors', columns: <String>['id', 'name'])) {
        authorCache[(row['name'] as String?) ?? ''] = row['id']! as int;
      }
      for (final Map<String, Object?> row
          in await txn.query('tags', columns: <String>['id', 'name', 'kind'])) {
        tagCache['${row['kind']}\u0000${row['name']}'] = row['id']! as int;
      }
      for (final Work work in works) {
        final int id = await _insertRow(txn, work);
        await _saveRelations(
          txn,
          id,
          work,
          authorCache: authorCache,
          tagCache: tagCache,
        );
      }
    });
  }

  /// Writes the work row and its tags. Links are rewritten from the model, so
  /// the tag order in the model is the order that stays.
  Future<void> update(Work work) async {
    final int? id = work.id;
    if (id == null) {
      throw ArgumentError('Cannot update a work without an id.');
    }
    await _database.transaction<void>((Transaction txn) async {
      final Map<String, Object?> map = work.toMap()
        ..remove('id')
        ..['updated_at'] = DateTime.now().millisecondsSinceEpoch;
      await txn.update('works', map, where: 'id = ?', whereArgs: <Object?>[id]);
      await txn.delete('work_authors',
          where: 'work_id = ?', whereArgs: <Object?>[id]);
      await txn
          .delete('work_tags', where: 'work_id = ?', whereArgs: <Object?>[id]);
      await _saveRelations(txn, id, work);
    });
  }

  /// Small change, for example a new status or a rating.
  Future<void> updateFields(int workId, Map<String, Object?> fields) async {
    if (fields.isEmpty) {
      return;
    }
    await _database.update(
      'works',
      <String, Object?>{
        ...fields,
        'updated_at': DateTime.now().millisecondsSinceEpoch
      },
      where: 'id = ?',
      whereArgs: <Object?>[workId],
    );
  }

  /// Sets the reading status and fills in the start and finish dates once.
  Future<void> setReadingStatus(int workId, ReadingStatus status) async {
    final Map<String, Object?> fields = <String, Object?>{
      'reading_status': status.dbValue,
    };
    final int now = DateTime.now().millisecondsSinceEpoch;
    final List<Map<String, Object?>> rows = await _database.query(
      'works',
      columns: <String>['date_started', 'date_finished'],
      where: 'id = ?',
      whereArgs: <Object?>[workId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final Map<String, Object?> row = rows.first;
      if (row['date_started'] == null &&
          (status == ReadingStatus.reading ||
              status == ReadingStatus.rereading ||
              status == ReadingStatus.read)) {
        fields['date_started'] = now;
      }
      if (row['date_finished'] == null && status == ReadingStatus.read) {
        fields['date_finished'] = now;
      }
    }
    await updateFields(workId, fields);
  }

  /// Tag names I have used, for suggestions. Sorted by how often I use them.
  ///
  /// Tag groups are used here too, so the filter list shows one line for a
  /// group, under its main name. [grouped] turns that off.
  Future<List<String>> tagNames({
    TagKind? kind,
    String? contains,
    int limit = 300,
    bool grouped = true,
  }) async {
    final List<String> clauses = <String>[];
    final List<Object?> args = <Object?>[];
    if (kind != null) {
      clauses.add('t.kind = ?');
      args.add(kind.dbValue);
    }
    if (contains != null && contains.trim().isNotEmpty) {
      clauses.add("t.name LIKE ? ESCAPE '\\'");
      args.add('%${_escapeLike(contains.trim())}%');
    }
    final String where =
        clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    final int read = grouped ? (limit * 4).clamp(limit, 2000) : limit;
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT t.name AS name, COUNT(wt.tag_id) AS uses FROM tags t '
      'LEFT JOIN work_tags wt ON wt.tag_id = t.id $where '
      'GROUP BY t.id ORDER BY uses DESC, t.name COLLATE NOCASE LIMIT ?',
      <Object?>[...args, read],
    );
    if (!grouped) {
      return rows
          .map((Map<String, Object?> r) => (r['name'] as String?) ?? '')
          .toList();
    }
    final Map<String, String> groups = await _tagGroups();
    if (groups.isEmpty) {
      return rows
          .map((Map<String, Object?> r) => (r['name'] as String?) ?? '')
          .toList();
    }
    final Map<String, String> mainNames =
        await TagMergeStore(_database).tagMainNames();
    final Map<String, int> usesByGroup = <String, int>{};
    final Map<String, Map<String, int>> namesByGroup =
        <String, Map<String, int>>{};
    for (final Map<String, Object?> row in rows) {
      final String name = (row['name'] as String?) ?? '';
      final int uses = ((row['uses'] as num?) ?? 0).toInt();
      final String root = _rootOf(TagRules.comparisonKey(name), groups);
      usesByGroup[root] = (usesByGroup[root] ?? 0) + uses;
      namesByGroup.putIfAbsent(root, () => <String, int>{})[name] = uses;
    }
    final List<String> result = <String>[];
    for (final String root in usesByGroup.keys) {
      result.add(mainNames[root] ??
          _mostUsed(namesByGroup[root] ?? const <String, int>{}));
    }
    result.sort((String a, String b) {
      final int byUses =
          (usesByGroup[_rootOf(TagRules.comparisonKey(b), groups)] ?? 0)
              .compareTo(
                  usesByGroup[_rootOf(TagRules.comparisonKey(a), groups)] ?? 0);
      if (byUses != 0) {
        return byUses;
      }
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
    return result.length > limit ? result.sublist(0, limit) : result;
  }

  static String _mostUsed(Map<String, int> uses) {
    String best = '';
    int bestUses = -1;
    for (final MapEntry<String, int> entry in uses.entries) {
      if (entry.value > bestUses) {
        best = entry.key;
        bestUses = entry.value;
      }
    }
    return best;
  }

  static String _rootOf(String key, Map<String, String> groups) {
    final String? next = groups[key];
    return next ?? key;
  }

  /// The tag groups, or an empty map when they cannot be read.
  Future<Map<String, String>> _tagGroups() async {
    try {
      return await TagMergeStore(_database).tagGroupMap();
    } on Object {
      return <String, String>{};
    }
  }

  /// My own tag groups, as "group name key -> the tags it covers".
  Future<Map<String, List<String>>> _umbrellaGroups() async {
    try {
      return await TagGroupStore(_database).map();
    } on Object {
      return <String, List<String>>{};
    }
  }

  /// Every fandom in the library, most used first.
  Future<List<String>> fandomNames({int limit = 100}) {
    return tagNames(kind: TagKind.fandom, limit: limit);
  }

  /// Total works, ignoring filters.
  Future<int> totalCount() async {
    final List<Map<String, Object?>> rows =
        await _database.rawQuery('SELECT COUNT(*) AS n FROM works');
    final Object? value = rows.isEmpty ? null : rows.first['n'];
    return value is int ? value : 0;
  }

  Future<int> _insertRow(DatabaseExecutor executor, Work work) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final Map<String, Object?> map = work.toMap()..remove('id');
    map['created_at'] = work.createdAt?.toUtc().millisecondsSinceEpoch ?? now;
    map['updated_at'] = now;
    return executor.insert('works', map,
        conflictAlgorithm: ConflictAlgorithm.abort);
  }

  Future<void> _saveRelations(
    DatabaseExecutor executor,
    int workId,
    Work work, {
    Map<String, int>? authorCache,
    Map<String, int>? tagCache,
  }) async {
    for (int i = 0; i < work.authors.length; i++) {
      final Author author = work.authors[i];
      final String name = author.name.trim();
      if (name.isEmpty) {
        continue;
      }
      final int authorId =
          await _ensureAuthor(executor, name, author.ao3Url, authorCache);
      await executor.insert(
        'work_authors',
        <String, Object?>{
          'work_id': workId,
          'author_id': authorId,
          'position': i
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    for (int i = 0; i < work.tags.length; i++) {
      final Tag tag = work.tags[i];
      final String name = tag.name.trim();
      if (name.isEmpty) {
        continue;
      }
      final int tagId = await _ensureTag(executor, name, tag.kind, tagCache);
      await executor.insert(
        'work_tags',
        <String, Object?>{'work_id': workId, 'tag_id': tagId, 'position': i},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<int> _ensureAuthor(
    DatabaseExecutor executor,
    String name,
    String? ao3Url,
    Map<String, int>? cache,
  ) async {
    final int? known = cache?[name];
    if (known != null) {
      return known;
    }
    final List<Map<String, Object?>> found = await executor.query(
      'authors',
      columns: <String>['id'],
      where: 'name = ?',
      whereArgs: <Object?>[name],
      limit: 1,
    );
    if (found.isNotEmpty) {
      final int id = found.first['id']! as int;
      cache?[name] = id;
      if (ao3Url != null) {
        await executor.update(
          'authors',
          <String, Object?>{'ao3_url': ao3Url},
          where: 'id = ? AND (ao3_url IS NULL OR ao3_url = \'\')',
          whereArgs: <Object?>[id],
        );
      }
      return id;
    }
    final int created = await executor.insert(
      'authors',
      <String, Object?>{'name': name, 'ao3_url': ao3Url},
    );
    cache?[name] = created;
    return created;
  }

  Future<int> _ensureTag(
    DatabaseExecutor executor,
    String name,
    TagKind kind,
    Map<String, int>? cache,
  ) async {
    final String key = '${kind.dbValue}\u0000$name';
    final int? known = cache?[key];
    if (known != null) {
      return known;
    }
    final List<Map<String, Object?>> found = await executor.query(
      'tags',
      columns: <String>['id'],
      where: 'name = ? AND kind = ?',
      whereArgs: <Object?>[name, kind.dbValue],
      limit: 1,
    );
    if (found.isNotEmpty) {
      final int id = found.first['id']! as int;
      cache?[key] = id;
      return id;
    }
    final int created = await executor.insert(
      'tags',
      <String, Object?>{'name': name, 'kind': kind.dbValue},
    );
    cache?[key] = created;
    return created;
  }

  Future<List<Work>> _withRelations(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) {
      return <Work>[];
    }
    final List<int> ids =
        rows.map((Map<String, Object?> r) => r['id']! as int).toList();
    final Map<int, List<Author>> authors = <int, List<Author>>{};
    final Map<int, List<Tag>> tags = <int, List<Tag>>{};

    for (int start = 0; start < ids.length; start += _maxInList) {
      final List<int> slice = ids.sublist(
        start,
        (start + _maxInList) > ids.length ? ids.length : start + _maxInList,
      );
      final String marks = List<String>.filled(slice.length, '?').join(',');

      final List<Map<String, Object?>> authorRows = await _database.rawQuery(
        'SELECT wa.work_id AS work_id, a.id AS id, a.name AS name, a.ao3_url AS ao3_url '
        'FROM work_authors wa JOIN authors a ON a.id = wa.author_id '
        'WHERE wa.work_id IN ($marks) ORDER BY wa.work_id, wa.position',
        slice,
      );
      for (final Map<String, Object?> row in authorRows) {
        final int workId = row['work_id']! as int;
        authors.putIfAbsent(workId, () => <Author>[]).add(Author.fromMap(row));
      }

      final List<Map<String, Object?>> tagRows = await _database.rawQuery(
        'SELECT wt.work_id AS work_id, t.id AS id, t.name AS name, t.kind AS kind, '
        'wt.position AS position FROM work_tags wt JOIN tags t ON t.id = wt.tag_id '
        'WHERE wt.work_id IN ($marks) ORDER BY wt.work_id, wt.position',
        slice,
      );
      for (final Map<String, Object?> row in tagRows) {
        final int workId = row['work_id']! as int;
        tags.putIfAbsent(workId, () => <Tag>[]).add(Tag.fromMap(row));
      }
    }

    return rows.map((Map<String, Object?> row) {
      final int id = row['id']! as int;
      return Work.fromMap(
        row,
        authors: authors[id] ?? const <Author>[],
        tags: tags[id] ?? const <Tag>[],
      );
    }).toList();
  }

  Future<_Where> _buildWhere(WorkQuery query) async {
    final List<String> parts = <String>[];
    final List<Object?> args = <Object?>[];
    final bool asksTags = query.tags.isNotEmpty ||
        query.allTags.isNotEmpty ||
        query.excludedTags.isNotEmpty ||
        query.bookmarkTags.isNotEmpty ||
        query.excludedBookmarkTags.isNotEmpty;
    final Map<String, String> tagGroups =
        asksTags ? await _tagGroups() : <String, String>{};
    // My own umbrella groups: a group name in a filter means "any of these
    // tags". The tags on a fic never change.
    final Map<String, List<String>> umbrella =
        asksTags ? await _umbrellaGroups() : <String, List<String>>{};

    if (query.deletedOnly) {
      parts.add('w.is_deleted_on_ao3 = 1');
      if (!query.showDeleted) {
        parts.add('w.is_hidden = 0');
      }
    } else if (!query.showDeleted) {
      parts.add('w.is_deleted_on_ao3 = 0');
      parts.add('w.is_hidden = 0');
    }
    // A fic in the trash leaves every list. The row stays, and I can put it
    // back from Settings. Nothing is deleted.
    parts.add('NOT EXISTS (SELECT 1 FROM trash tr WHERE tr.work_id = w.id)');
    // A sample removed on another device carries a synced marker too.
    parts.add('w.sample_removed = 0');
    if (query.workIds.isNotEmpty) {
      final List<int> ids = query.workIds.take(900).toList()..sort();
      parts.add('w.id IN (${List<String>.filled(ids.length, '?').join(',')})');
      args.addAll(ids);
    }
    final String? search = query.search?.trim();
    if (search != null && search.isNotEmpty) {
      final String like = '%${_escapeLike(search)}%';
      parts.add(
        "(w.title LIKE ? ESCAPE '\\' OR IFNULL(w.notes, '') LIKE ? ESCAPE '\\' "
        "OR IFNULL(w.summary, '') LIKE ? ESCAPE '\\' "
        'OR EXISTS(SELECT 1 FROM work_authors wa JOIN authors a ON a.id = wa.author_id '
        "WHERE wa.work_id = w.id AND a.name LIKE ? ESCAPE '\\') "
        'OR EXISTS(SELECT 1 FROM work_tags wt JOIN tags t ON t.id = wt.tag_id '
        "WHERE wt.work_id = w.id AND t.name LIKE ? ESCAPE '\\'))",
      );
      args.addAll(<Object?>[like, like, like, like, like]);
    }
    if (query.statuses.isNotEmpty) {
      parts.add(
        'w.reading_status IN (${List<String>.filled(query.statuses.length, '?').join(',')})',
      );
      args.addAll(query.statuses.map((ReadingStatus s) => s.dbValue));
    }
    if (query.workStatuses.isNotEmpty) {
      parts.add(
        'w.work_status IN (${List<String>.filled(query.workStatuses.length, '?').join(',')})',
      );
      args.addAll(query.workStatuses.map((WorkStatus s) => s.dbValue));
    }
    if (query.fandoms.isNotEmpty) {
      parts.add(
        'EXISTS(SELECT 1 FROM work_tags wt JOIN tags t ON t.id = wt.tag_id '
        "WHERE wt.work_id = w.id AND t.kind = '${TagKind.fandom.dbValue}' "
        'AND t.name IN (${List<String>.filled(query.fandoms.length, '?').join(',')}))',
      );
      args.addAll(query.fandoms);
    }
    // Tag filters. A relationship tag matches in either order, so "A/B" and
    // "B/A" are the same tag here. Case and extra spaces do not matter.
    if (query.tags.isNotEmpty || query.allTags.isNotEmpty) {
      if (query.tagMatchAll) {
        for (final String tag in <String>{...query.tags, ...query.allTags}) {
          final String? sql = _hasTag(tag, args, tagGroups, umbrella);
          if (sql != null) {
            parts.add(sql);
          }
        }
      } else {
        final List<String> or = <String>[];
        for (final String tag in <String>{...query.tags, ...query.allTags}) {
          final String? sql = _hasTag(tag, args, tagGroups, umbrella);
          if (sql != null) {
            or.add(sql);
          }
        }
        if (or.isNotEmpty) {
          parts.add('(${or.join(' OR ')})');
        }
      }
    }
    for (final String tag in query.excludedTags) {
      final String? sql = _hasTag(tag, args, tagGroups, umbrella);
      if (sql != null) {
        parts.add('NOT $sql');
      }
    }
    // My bookmark tags are their own kind, so a filter for a bookmark tag
    // never matches a work tag with the same name, and the other way round.
    for (final String tag in query.bookmarkTags) {
      final String? sql = _hasBookmarkTag(tag, args);
      if (sql != null) {
        parts.add(sql);
      }
    }
    for (final String tag in query.excludedBookmarkTags) {
      final String? sql = _hasBookmarkTag(tag, args);
      if (sql != null) {
        parts.add('NOT $sql');
      }
    }
    if (query.favoritesOnly) {
      parts.add('w.is_favorite = 1');
    }
    if (query.downloadedOnly) {
      parts.add('w.is_downloaded = 1');
    }
    if (query.priority != null) {
      parts.add('w.tbr_priority = ?');
      args.add(query.priority!.dbValue);
    }

    final String sql = parts.isEmpty ? '' : 'WHERE ${parts.join(' AND ')}';
    return _Where(sql, args);
  }

  /// One "this fic has this tag" test, with the A/B and B/A pair rule and the
  /// tag groups. A fic with any name in the group matches.
  String? _hasTag(
    String tag,
    List<Object?> args,
    Map<String, String> groups,
    Map<String, List<String>> umbrella,
  ) {
    final String clean = tag.trim();
    if (clean.isEmpty) {
      return null;
    }
    final Set<String> names = <String>{clean};
    void addPairVariants(String name) {
      if (TagRules.hasSlash(name) || TagRules.hasAmpersand(name)) {
        final List<String> parts = TagRules.pairParts(name);
        if (parts.length == 2) {
          final String joiner = name.contains('/') ? '/' : '&';
          names.add('${parts[1]}$joiner${parts[0]}');
        }
      }
    }

    addPairVariants(clean);
    // An umbrella group name stands for every tag in the group.
    final List<String>? members = umbrella[TagRules.comparisonKey(clean)];
    if (members != null) {
      for (final String name in members) {
        names.add(name);
        addPairVariants(name);
      }
    }
    if (groups.isNotEmpty) {
      final String root = _rootOf(TagRules.comparisonKey(clean), groups);
      names.add(root);
      for (final MapEntry<String, String> entry in groups.entries) {
        if (entry.value == root) {
          names.add(entry.key);
        }
      }
    }
    final String placeholders =
        List<String>.filled(names.length, '?').join(',');
    args.addAll(names.map((String n) => n.trim().toLowerCase()));
    return 'EXISTS(SELECT 1 FROM work_tags wt JOIN tags t ON t.id = wt.tag_id '
        'WHERE wt.work_id = w.id AND t.kind != \'bookmark\' '
        'AND LOWER(TRIM(t.name)) IN ($placeholders))';
  }

  /// One "this fic has this bookmark tag" test. Bookmark tags only match
  /// bookmark tags.
  String? _hasBookmarkTag(String tag, List<Object?> args) {
    final String clean = tag.trim();
    if (clean.isEmpty) {
      return null;
    }
    args.add(clean.toLowerCase());
    return 'EXISTS(SELECT 1 FROM work_tags wt JOIN tags t ON t.id = wt.tag_id '
        'WHERE wt.work_id = w.id AND t.kind = \'bookmark\' '
        'AND LOWER(TRIM(t.name)) = ?)';
  }

  String _orderBy(WorkQuery query) {
    final String direction = query.ascending ? 'ASC' : 'DESC';
    switch (query.sort) {
      case WorkSort.title:
        return 'w.title COLLATE NOCASE $direction';
      case WorkSort.author:
        return '(SELECT a.name FROM work_authors wa JOIN authors a ON a.id = wa.author_id '
            'WHERE wa.work_id = w.id ORDER BY wa.position LIMIT 1) COLLATE NOCASE '
            '$direction, w.title COLLATE NOCASE ASC';
      case WorkSort.words:
        return 'w.word_count IS NULL, w.word_count $direction';
      case WorkSort.updated:
        return 'w.last_updated IS NULL, w.last_updated $direction, '
            'w.title COLLATE NOCASE ASC';
      case WorkSort.added:
        return 'w.created_at $direction, w.title COLLATE NOCASE ASC';
      case WorkSort.rating:
        return 'w.personal_rating IS NULL, w.personal_rating $direction, '
            'w.title COLLATE NOCASE ASC';
      case WorkSort.lastRead:
        // The reader writes this time when it saves my place, so it is the
        // closest thing to "when I last read this". A work never opened has
        // no row here and goes last in both directions.
        return '(SELECT rp.updated_at FROM reading_positions rp '
            'WHERE rp.work_id = w.id) IS NULL, '
            '(SELECT rp.updated_at FROM reading_positions rp '
            'WHERE rp.work_id = w.id) $direction, w.title COLLATE NOCASE ASC';
      case WorkSort.status:
        return "CASE w.reading_status WHEN 'reading' THEN 0 WHEN 'rereading' THEN 1 "
            "WHEN 'toBeRead' THEN 2 WHEN 'unread' THEN 3 WHEN 'onHold' THEN 4 "
            "WHEN 'dropped' THEN 5 ELSE 6 END $direction, w.title COLLATE NOCASE ASC";
    }
  }

  static String _escapeLike(String value) {
    return value
        .replaceAll('\\', '\\\\')
        .replaceAll('%', '\\%')
        .replaceAll('_', '\\_');
  }
}
