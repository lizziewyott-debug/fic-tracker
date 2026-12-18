/// Stage 9 and 10 data: shelves, blocked names, duplicates, series, rereads,
/// a day-by-day reading record, and the tag rules for pairings.
library;

import 'dart:convert';

import '../safety/block_filter.dart';

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../db/dao/work_dao.dart';
import '../models/author.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../tags/tag_group_store.dart';
import '../tags/tag_rules.dart';

/// The rules of a smart shelf. Every field is optional; null means "no rule".
class ShelfRules {
  const ShelfRules({
    this.fandom,
    this.status,
    this.tag,
    this.bookmarkTag = false,
    this.tags = const <String>[],
    this.group,
    this.groups = const <String>[],
    this.minWords,
    this.maxWords,
  });

  final String? fandom;
  final ReadingStatus? status;

  /// One tag, from shelves made before a shelf could hold several.
  final String? tag;

  /// True when [tag] is one of my bookmark tags, not an AO3 work tag.
  final bool bookmarkTag;

  /// Every one of these tags must be on the work.
  final List<String> tags;

  /// One of my own tag groups, from shelves made before a shelf could hold
  /// several. The work must have at least one tag of the group.
  final String? group;

  /// Every one of these groups must be on the work, by at least one tag each.
  final List<String> groups;

  final int? minWords;
  final int? maxWords;

  /// Every group name, kept once each, in order.
  List<String> get allGroups => <String>[
        if (group != null && group!.trim().isNotEmpty) group!.trim(),
        for (final String name in groups)
          if (name.trim().isNotEmpty) name.trim(),
      ];

  /// Every tag in [tag] and [tags], kept once each, in order.
  List<String> get allTags => <String>[
        if (tag != null && tag!.trim().isNotEmpty) tag!.trim(),
        for (final String name in tags)
          if (name.trim().isNotEmpty) name.trim(),
      ];

  bool get isEmpty =>
      fandom == null &&
      status == null &&
      tag == null &&
      tags.isEmpty &&
      group == null &&
      groups.isEmpty &&
      minWords == null &&
      maxWords == null;

  Map<String, Object?> toJson() => <String, Object?>{
        'fandom': fandom,
        'status': status?.name,
        'tag': tag,
        if (bookmarkTag) 'bookmarkTag': true,
        if (tags.isNotEmpty) 'tags': tags,
        'group': group,
        if (groups.isNotEmpty) 'groups': groups,
        'minWords': minWords,
        'maxWords': maxWords,
      };

  static ShelfRules? fromJson(Object? value) {
    if (value == null) {
      return null;
    }
    final Object? decoded = value is String ? jsonDecode(value) : value;
    if (decoded is! Map) {
      return null;
    }
    final Object? status = decoded['status'];
    return ShelfRules(
      fandom: decoded['fandom'] as String?,
      status: status is String
          ? ReadingStatus.values.firstWhere(
              (ReadingStatus s) => s.name == status,
              orElse: () => ReadingStatus.unread,
            )
          : null,
      tag: decoded['tag'] as String?,
      bookmarkTag: decoded['bookmarkTag'] == true,
      tags: _tags(decoded['tags']),
      group: decoded['group'] as String?,
      groups: _tags(decoded['groups']),
      minWords: (decoded['minWords'] as num?)?.toInt(),
      maxWords: (decoded['maxWords'] as num?)?.toInt(),
    );
  }

  /// Reads a list of tag names, and leaves out anything that is not text.
  static List<String> _tags(Object? value) {
    if (value is! List) {
      return const <String>[];
    }
    return <String>[
      for (final Object? item in value)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }

  /// True when [work] matches every rule that is set.
  ///
  /// [tagGroups] maps a group name key to the tags it covers. A group rule is
  /// met when the work has at least one tag of the group. Without the map, a
  /// group rule matches nothing, so a shelf never shows an invented list.
  bool matches(Work work, {Map<String, List<String>> tagGroups = const {}}) {
    if (fandom != null) {
      final String want = fandom!.toLowerCase().trim();
      final bool found = work.tags.any((Tag tag) =>
          tag.kind == TagKind.fandom && tag.name.toLowerCase().trim() == want);
      if (!found) {
        return false;
      }
    }
    if (status != null && work.readingStatus != status) {
      return false;
    }
    if (tag != null) {
      final String want = tag!.toLowerCase().trim();
      final bool found = work.tags.any((Tag t) =>
          t.name.toLowerCase().trim() == want &&
          (bookmarkTag ? t.kind == TagKind.bookmark : t.kind.isWorkTag));
      if (!found) {
        return false;
      }
    }
    for (final String name in tags) {
      final String want = name.toLowerCase().trim();
      final bool found = work.tags.any(
          (Tag t) => t.kind.isWorkTag && t.name.toLowerCase().trim() == want);
      if (!found) {
        return false;
      }
    }
    // A group rule: the work must have at least one tag from the group.
    for (final String name in allGroups) {
      final List<String>? members = tagGroups[TagRules.comparisonKey(name)];
      if (members == null || members.isEmpty) {
        return false;
      }
      if (!_hasAnyTag(work, members)) {
        return false;
      }
    }
    final int words = work.wordCount ?? 0;
    if (minWords != null && words > 0 && words < minWords!) {
      return false;
    }
    if (maxWords != null && words > maxWords!) {
      return false;
    }
    return true;
  }

  /// True when [work] has one of [names], by the comparison and pair rules.
  static bool _hasAnyTag(Work work, List<String> names) {
    for (final String name in names) {
      final String want = TagRules.comparisonKey(name);
      for (final Tag tag in work.tags) {
        if (!tag.kind.isWorkTag) {
          continue;
        }
        if (TagRules.comparisonKey(tag.name) == want) {
          return true;
        }
        if (TagRules.hasSlash(name) || TagRules.hasAmpersand(name)) {
          if (TagRules.hasSlash(tag.name) || TagRules.hasAmpersand(tag.name)) {
            if (TagRules.pairKey(tag.name) == TagRules.pairKey(name) &&
                TagRules.hasAmpersand(tag.name) ==
                    TagRules.hasAmpersand(name)) {
              return true;
            }
          }
        }
      }
    }
    return false;
  }

  String describe() {
    final List<String> parts = <String>[
      if (fandom != null) fandom!,
      if (status != null) status!.label,
      if (tag != null) tag!,
      if (tags.isNotEmpty) tags.join(' and '),
      if (allGroups.isNotEmpty)
        allGroups.length == 1 ? allGroups.first : allGroups.join(' and '),
      if (minWords != null || maxWords != null) _words(minWords ?? 0, maxWords),
    ];
    return parts.isEmpty ? 'Every work' : parts.join(' · ');
  }

  static String _words(int min, int? max) {
    if (max == null) {
      return 'over $min words';
    }
    return '$min to $max words';
  }
}

/// One shelf, plain or smart.
class Shelf {
  const Shelf({
    required this.id,
    required this.name,
    required this.position,
    this.rules,
    this.count = 0,
  });

  final int id;
  final String name;
  final int position;

  /// Rules for a smart shelf. Null for a plain shelf.
  final ShelfRules? rules;
  final int count;

  bool get isSmart => rules != null;
}

/// One day on the reading calendar.
class ReadingDay {
  const ReadingDay({required this.day, this.works = 0, this.finished = 0});

  final DateTime day;

  /// Works I read or moved forward that day.
  final int works;

  /// Works I finished that day.
  final int finished;
}

/// A series and the works of it that are in the library.
class SeriesGroup {
  const SeriesGroup({
    required this.name,
    required this.works,
    required this.missing,
  });

  final String name;

  /// In reading order, by the series position AO3 gives.
  final List<Work> works;

  /// Positions between 1 and the highest one that are not in the library.
  final List<int> missing;

  Work? get nextToRead {
    for (final Work work in works) {
      if (work.readingStatus == ReadingStatus.unread ||
          work.readingStatus == ReadingStatus.toBeRead ||
          work.readingStatus == ReadingStatus.reading) {
        return work;
      }
    }
    return null;
  }
}

/// Stage 9 and 10 storage. One class keeps the schema in one place.
class OrgStore {
  OrgStore(this._app, this._works);

  final AppDatabase _app;
  final WorkDao _works;

  Database get _db => _app.db;

  static const String showBlockedKey = 'org.show_blocked';
  static const String spoilersKey = 'org.spoiler_control';
  static const String badgesKey = 'org.badges_on';

  // ---------------------------------------------------------------- shelves

  Future<List<Shelf>> shelves() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('''
      SELECT s.*, (SELECT COUNT(*) FROM shelf_works w WHERE w.shelf_id = s.id)
        AS work_count
      FROM shelves s ORDER BY s.position, s.id
    ''');
    return rows.map(_shelf).toList();
  }

  Shelf _shelf(Map<String, Object?> row) => Shelf(
        id: row['id']! as int,
        name: row['name']! as String,
        position: (row['position'] as int?) ?? 0,
        rules: ShelfRules.fromJson(row['filter_json']),
        count: (row['work_count'] as int?) ?? 0,
      );

  Future<int> createShelf(String name, {ShelfRules? rules}) async {
    final int position = ((await _db.rawQuery(
                    'SELECT COALESCE(MAX(position), -1) + 1 AS next FROM shelves'))
                .first['next'] as num?)
            ?.toInt() ??
        0;
    final int now = DateTime.now().millisecondsSinceEpoch;
    return _db.insert('shelves', <String, Object?>{
      'name': name.trim(),
      'position': position,
      'filter_json': rules == null ? null : jsonEncode(rules.toJson()),
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> renameShelf(int id, String name) => _db.update(
        'shelves',
        <String, Object?>{'name': name.trim(), 'updated_at': _now},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );

  /// Removes the shelf only. Works and bookmarks stay in the library.
  Future<void> deleteShelf(int id) async {
    await _db
        .delete('shelf_works', where: 'shelf_id = ?', whereArgs: <Object?>[id]);
    await _db.delete('shelves', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  /// Moves a shelf one place up or down.
  Future<void> moveShelf(int id, int delta) async {
    final List<Shelf> list = await shelves();
    final int index = list.indexWhere((Shelf s) => s.id == id);
    final int target = index + delta;
    if (index < 0 || target < 0 || target >= list.length) {
      return;
    }
    final Shelf moved = list.removeAt(index);
    list.insert(target, moved);
    await _saveOrder(list);
  }

  Future<void> _saveOrder(List<Shelf> list) async {
    final Batch batch = _db.batch();
    for (int i = 0; i < list.length; i++) {
      batch.update(
        'shelves',
        <String, Object?>{'position': i},
        where: 'id = ?',
        whereArgs: <Object?>[list[i].id],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<Work>> worksInShelf(int shelfId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'shelf_works',
      columns: <String>['work_id'],
      where: 'shelf_id = ?',
      whereArgs: <Object?>[shelfId],
      orderBy: 'position, added_at',
    );
    final List<Work> all = await _works.all();
    final Map<int, Work> byId = <int, Work>{
      for (final Work work in all)
        if (work.id != null) work.id!: work,
    };
    return <Work>[
      for (final Map<String, Object?> row in rows)
        if (byId[row['work_id']] != null) byId[row['work_id']]!,
    ];
  }

  /// Works a smart shelf holds right now.
  Future<List<Work>> worksForRules(ShelfRules rules) async {
    final List<Work> all = await _works.all();
    final Map<String, List<String>> groups = rules.allGroups.isEmpty
        ? const <String, List<String>>{}
        : await TagGroupStore.fromAppDatabase(_app).map();
    return all
        .where((Work work) =>
            !work.isHidden && rules.matches(work, tagGroups: groups))
        .toList();
  }

  Future<void> addToShelf(int shelfId, int workId) async {
    final int position = ((await _db.rawQuery(
          'SELECT COALESCE(MAX(position), -1) + 1 AS next '
          'FROM shelf_works WHERE shelf_id = ?',
          <Object?>[shelfId],
        ))
                .first['next'] as num?)
            ?.toInt() ??
        0;
    await _db.insert(
      'shelf_works',
      <String, Object?>{
        'shelf_id': shelfId,
        'work_id': workId,
        'position': position,
        'added_at': _now,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeFromShelf(int shelfId, int workId) => _db.delete(
        'shelf_works',
        where: 'shelf_id = ? AND work_id = ?',
        whereArgs: <Object?>[shelfId, workId],
      );

  Future<void> moveInShelf(int shelfId, int workId, int delta) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'shelf_works',
      columns: <String>['work_id'],
      where: 'shelf_id = ?',
      whereArgs: <Object?>[shelfId],
      orderBy: 'position, added_at',
    );
    final List<int> ids = <int>[
      for (final Map<String, Object?> row in rows) row['work_id']! as int,
    ];
    final int index = ids.indexOf(workId);
    final int target = index + delta;
    if (index < 0 || target < 0 || target >= ids.length) {
      return;
    }
    ids.removeAt(index);
    ids.insert(target, workId);
    final Batch batch = _db.batch();
    for (int i = 0; i < ids.length; i++) {
      batch.update(
        'shelf_works',
        <String, Object?>{'position': i},
        where: 'shelf_id = ? AND work_id = ?',
        whereArgs: <Object?>[shelfId, ids[i]],
      );
    }
    await batch.commit(noResult: true);
  }

  // ------------------------------------------------------------- switches

  Future<bool> _settingOn(String key) async {
    final List<Map<String, Object?>> rows = await _db.query('settings',
        columns: <String>['value'],
        where: 'key = ?',
        whereArgs: <Object?>[key],
        limit: 1);
    return rows.isNotEmpty && rows.first['value'] == 'true';
  }

  Future<void> _setSwitch(String key, bool on) async {
    await _db.insert(
      'settings',
      <String, Object?>{'key': key, 'value': on ? 'true' : 'false'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<bool> showBlocked() => _settingOn(showBlockedKey);

  Future<void> setShowBlocked(bool on) => _setSwitch(showBlockedKey, on);

  Future<bool> spoilersOn() => _settingOn(spoilersKey);

  Future<void> setSpoilers(bool on) => _setSwitch(spoilersKey, on);

  /// Everything the library list needs to hide works in one read.
  Future<BlockFilter> blockFilter() async => BlockFilter(
        authors: (await blocked('author')).toSet(),
        tags: (await blocked('tag')).toSet(),
        bookmarkTags: (await blocked('bookmark_tag')).toSet(),
        showBlocked: await showBlocked(),
      );

  // ---------------------------------------------------------- blocked names

  Future<List<String>> blocked(String kind) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'blocked_terms',
      columns: <String>['name'],
      where: 'kind = ?',
      whereArgs: <Object?>[kind],
      orderBy: 'name COLLATE NOCASE',
    );
    return <String>[
      for (final Map<String, Object?> row in rows) row['name']! as String
    ];
  }

  Future<void> block(String kind, String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) {
      return;
    }
    await _db.insert(
      'blocked_terms',
      <String, Object?>{'kind': kind, 'name': clean, 'created_at': _now},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> unblock(String kind, String name) => _db.delete(
        'blocked_terms',
        where: 'kind = ? AND name = ?',
        whereArgs: <Object?>[kind, name.trim()],
      );

  /// True when the work has a blocked author or a blocked tag. It only hides.
  bool isBlocked(
    Work work, {
    Set<String> authors = const <String>{},
    Set<String> tags = const <String>{},
    Set<String> bookmarkTags = const <String>{},
  }) {
    final Set<String> authorsLower = authors.map(_lower).toSet();
    final Set<String> tagsLower = tags.map(_lower).toSet();
    final Set<String> bookmarkLower = bookmarkTags.map(_lower).toSet();
    for (final String name in authorsLower) {
      if (work.authors.any((Author author) => _lower(author.name) == name)) {
        return true;
      }
    }
    for (final String name in tagsLower) {
      if (work.tags
          .any((Tag tag) => tag.kind.isWorkTag && _lower(tag.name) == name)) {
        return true;
      }
    }
    for (final String name in bookmarkLower) {
      if (work.tags.any((Tag tag) =>
          tag.kind == TagKind.bookmark && _lower(tag.name) == name)) {
        return true;
      }
    }
    return false;
  }

  // ------------------------------------------------------------- author note

  Future<String?> authorNote(int authorId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'author_notes',
      columns: <String>['note'],
      where: 'author_id = ?',
      whereArgs: <Object?>[authorId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['note'] as String?;
  }

  Future<void> saveAuthorNote(int authorId, String note) async {
    final String clean = note.trim();
    if (clean.isEmpty) {
      await _db.delete('author_notes',
          where: 'author_id = ?', whereArgs: <Object?>[authorId]);
      return;
    }
    await _db.insert(
      'author_notes',
      <String, Object?>{
        'author_id': authorId,
        'note': clean,
        'updated_at': _now
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ------------------------------------------------------- picks and clean up

  /// A random pick from works I have not started.
  ///
  /// [skip] holds the fics I keep out of the pick. They stay in every list.
  Future<Work?> pickNextRead({
    ShelfRules? rules,
    Set<int> skip = const <int>{},
  }) async {
    final List<Work> all = await _works.all();
    final List<Work> pool = all
        .where((Work work) =>
            !work.isHidden &&
            !skip.contains(work.id) &&
            (work.readingStatus == ReadingStatus.unread ||
                work.readingStatus == ReadingStatus.toBeRead) &&
            (rules == null || rules.matches(work)))
        .toList();
    if (pool.isEmpty) {
      return null;
    }
    pool.shuffle();
    return pool.first;
  }

  /// Works unread for longer than [months], oldest first. Review only.
  Future<List<Work>> sittingUnread({int months = 12}) async {
    final DateTime line = _monthsAgo(months);
    final List<Work> all = await _works.all();
    final List<Work> out = all
        .where((Work work) =>
            work.readingStatus == ReadingStatus.unread &&
            (work.createdAt ?? DateTime.now()).isBefore(line))
        .toList()
      ..sort((Work a, Work b) => (a.createdAt ?? DateTime(2000))
          .compareTo(b.createdAt ?? DateTime(2000)));
    return out;
  }

  /// Works in progress with no AO3 update for longer than [months].
  Future<List<Work>> staleInProgress({int months = 6}) async {
    final DateTime line = _monthsAgo(months);
    final List<Work> all = await _works.all();
    return <Work>[
      for (final Work work in all)
        if (work.readingStatus == ReadingStatus.reading &&
            work.workStatus == WorkStatus.wip &&
            (work.lastUpdated ?? work.createdAt ?? DateTime(2000))
                .isBefore(line))
          work,
    ];
  }

  static DateTime _monthsAgo(int months) {
    final DateTime now = DateTime.now();
    return DateTime(now.year, now.month - months, now.day);
  }

  // ------------------------------------------------------------ duplicates

  /// Groups of works that look like the same work: the same AO3 id, or the
  /// same title and author with no AO3 id at all.
  Future<List<List<Work>>> duplicates() async {
    final List<Work> all = await _works.all();
    final Map<String, List<Work>> groups = <String, List<Work>>{};
    for (final Work work in all) {
      final String key;
      if (work.ao3Id != null && work.ao3Id!.isNotEmpty) {
        key = 'ao3:${work.ao3Id}';
      } else {
        final List<String> names =
            work.authors.map((Author a) => _lower(a.name)).toList()..sort();
        final String author = names.join(',');
        key = 'title:${_lower(work.title)}|$author';
      }
      groups.putIfAbsent(key, () => <Work>[]).add(work);
    }
    return <List<Work>>[
      for (final List<Work> list in groups.values)
        if (list.length > 1) list,
    ];
  }

  /// Folds [drop] into [keep]: notes are joined, the further reading place
  /// wins, and a personal rating is kept. Nothing is deleted: the other entry
  /// is put in the hidden list so I can restore it.
  Future<void> mergeDuplicates(Work keep, Work drop) async {
    if (keep.id == null || drop.id == null) {
      return;
    }
    final String notes = <String>[
      if ((keep.notes ?? '').trim().isNotEmpty) keep.notes!.trim(),
      if ((drop.notes ?? '').trim().isNotEmpty) drop.notes!.trim(),
    ].join('\n\n');
    final int keepPlace = keep.currentChapter ?? 0;
    final int dropPlace = drop.currentChapter ?? 0;
    final Work further = dropPlace > keepPlace ? drop : keep;
    await _works.update(keep.copyWith(
      notes: notes.isEmpty ? null : notes,
      currentChapter: further.currentChapter,
      readingStatus: _furtherStatus(keep, drop),
      personalRating: keep.personalRating ?? drop.personalRating,
      timesRead:
          keep.timesRead > drop.timesRead ? keep.timesRead : drop.timesRead,
      dateStarted: _earliest(keep.dateStarted, drop.dateStarted),
      dateFinished: _latest(keep.dateFinished, drop.dateFinished),
    ));
    await _works.update(drop.copyWith(isHidden: true));
  }

  static ReadingStatus _furtherStatus(Work a, Work b) {
    int rank(ReadingStatus s) => switch (s) {
          ReadingStatus.unread => 0,
          ReadingStatus.pending => 0,
          ReadingStatus.toBeRead => 1,
          ReadingStatus.reading => 2,
          ReadingStatus.read => 3,
          ReadingStatus.rereading => 4,
          ReadingStatus.onHold => 5,
          ReadingStatus.dropped => 6,
        };
    return rank(a.readingStatus) >= rank(b.readingStatus)
        ? a.readingStatus
        : b.readingStatus;
  }

  static DateTime? _earliest(DateTime? a, DateTime? b) {
    if (a == null) {
      return b;
    }
    if (b == null) {
      return a;
    }
    return a.isBefore(b) ? a : b;
  }

  static DateTime? _latest(DateTime? a, DateTime? b) {
    if (a == null) {
      return b;
    }
    if (b == null) {
      return a;
    }
    return a.isAfter(b) ? a : b;
  }

  // ---------------------------------------------------------------- series

  Future<List<SeriesGroup>> series() async {
    final List<Work> all = await _works.all();
    final Map<String, List<Work>> byName = <String, List<Work>>{};
    for (final Work work in all) {
      final String name = (work.seriesName ?? '').trim();
      if (name.isEmpty || work.isHidden) {
        continue;
      }
      byName.putIfAbsent(_lower(name), () => <Work>[]).add(work);
    }
    final List<SeriesGroup> out = <SeriesGroup>[];
    for (final List<Work> list in byName.values) {
      list.sort((Work a, Work b) =>
          (a.seriesPosition ?? 999).compareTo(b.seriesPosition ?? 999));
      final int highest = list.fold<int>(0, (int best, Work work) {
        final int pos = work.seriesPosition ?? 0;
        return pos > best ? pos : best;
      });
      final Set<int> have = <int>{
        for (final Work work in list)
          if ((work.seriesPosition ?? 0) > 0) work.seriesPosition!,
      };
      out.add(SeriesGroup(
        name: list.first.seriesName ?? '',
        works: list,
        missing: <int>[
          for (int i = 1; i <= highest; i++)
            if (!have.contains(i)) i,
        ],
      ));
    }
    out.sort((SeriesGroup a, SeriesGroup b) =>
        _lower(a.name).compareTo(_lower(b.name)));
    return out;
  }

  // -------------------------------------------------------------- tag rules

  /// The key of a relationship tag, with the two names in a fixed order and
  /// with case and spacing ignored. `/` and `&` stay different.
  static String? pairingKey(String name) {
    final String text = name.trim();
    final String? mark = text.contains('/')
        ? '/'
        : text.contains('&')
            ? '&'
            : null;
    if (mark == null) {
      return null;
    }
    final int at = text.indexOf(mark);
    final String left = _lower(text.substring(0, at));
    final String right = _lower(text.substring(at + 1));
    if (left.isEmpty || right.isEmpty) {
      return null;
    }
    final List<String> names = <String>[left, right]..sort();
    return '${names[0]} $mark ${names[1]}';
  }

  /// The main pairing: the first relationship tag AO3 gives, unless I set one.
  static String? mainPairing(List<Tag> tags) {
    for (final Tag tag in tags) {
      if (tag.kind == TagKind.relationship) {
        return tag.name;
      }
    }
    return null;
  }

  /// One entry per pairing, counting each work once and showing the spelling
  /// AO3 uses most often.
  static List<({String name, int works})> combinedPairings(List<Work> works) {
    final Map<String, int> counts = <String, int>{};
    final Map<String, Map<String, int>> spellings =
        <String, Map<String, int>>{};
    for (final Work work in works) {
      final Set<String> keys = <String>{};
      for (final Tag tag in work.tags) {
        if (tag.kind != TagKind.relationship) {
          continue;
        }
        final String? key = pairingKey(tag.name);
        if (key == null || !keys.add(key)) {
          continue;
        }
        spellings
            .putIfAbsent(key, () => <String, int>{})
            .update(tag.name.trim(), (int v) => v + 1, ifAbsent: () => 1);
      }
      for (final String key in keys) {
        counts.update(key, (int v) => v + 1, ifAbsent: () => 1);
      }
    }
    final List<({String name, int works})> out = <({String name, int works})>[];
    counts.forEach((String key, int count) {
      final Map<String, int> options = spellings[key] ?? <String, int>{};
      final List<String> names = options.keys.toList()
        ..sort((String a, String b) => options[b]!.compareTo(options[a]!));
      out.add((name: names.isEmpty ? key : names.first, works: count));
    });
    out.sort((({String name, int works}) a, ({String name, int works}) b) =>
        b.works.compareTo(a.works));
    return out;
  }

  // -------------------------------------------------------------- rereads

  Future<List<Map<String, Object?>>> rereads({int? workId}) => _db.query(
        'rereads',
        where: workId == null ? null : 'work_id = ?',
        whereArgs: workId == null ? null : <Object?>[workId],
        orderBy: 'COALESCE(finished_at, started_at, created_at) DESC',
      );

  Future<int> addReread(
    int workId, {
    DateTime? startedAt,
    DateTime? finishedAt,
    int? rating,
    String? thoughts,
  }) {
    return _db.insert('rereads', <String, Object?>{
      'work_id': workId,
      'started_at': startedAt?.millisecondsSinceEpoch,
      'finished_at': finishedAt?.millisecondsSinceEpoch,
      'personal_rating': rating,
      'thoughts': (thoughts ?? '').trim().isEmpty ? null : thoughts!.trim(),
      'created_at': _now,
    });
  }

  Future<void> deleteReread(int id) =>
      _db.delete('rereads', where: 'id = ?', whereArgs: <Object?>[id]);

  // -------------------------------------------------------- reading record

  /// Days with reading, newest first, built from my dates and my rereads.
  Future<Map<DateTime, ReadingDay>> readingDays({int months = 12}) async {
    final DateTime from = _monthsAgo(months);
    final List<Work> all = await _works.all();
    final List<Map<String, Object?>> logs = await _db.query('rereads');
    final Map<DateTime, ReadingDay> days = <DateTime, ReadingDay>{};
    void mark(DateTime? when, {bool finished = false}) {
      if (when == null || when.isBefore(from)) {
        return;
      }
      final DateTime day = DateTime(when.year, when.month, when.day);
      final ReadingDay now = days[day] ?? ReadingDay(day: day);
      days[day] = ReadingDay(
        day: day,
        works: finished ? now.works : now.works + 1,
        finished: finished ? now.finished + 1 : now.finished,
      );
    }

    for (final Work work in all) {
      mark(work.dateStarted);
      mark(work.dateFinished, finished: true);
    }
    for (final Map<String, Object?> row in logs) {
      mark(_time(row['started_at']));
      mark(_time(row['finished_at']), finished: true);
    }
    return days;
  }

  /// How many days in a row I have read, ending today or yesterday.
  Future<int> streak() async {
    final Map<DateTime, ReadingDay> days = await readingDays(months: 24);
    if (days.isEmpty) {
      return 0;
    }
    DateTime cursor = DateTime.now();
    final DateTime today = DateTime(cursor.year, cursor.month, cursor.day);
    if (!days.containsKey(today)) {
      final DateTime yesterday = today.subtract(const Duration(days: 1));
      if (!days.containsKey(yesterday)) {
        return 0;
      }
      cursor = yesterday;
    } else {
      cursor = today;
    }
    int count = 0;
    while (days.containsKey(cursor)) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  /// Everything the year in review needs for [year].
  Future<YearReview> review(int year) async {
    final List<Work> all = await _works.all();
    final List<Work> read = <Work>[
      for (final Work work in all)
        if (work.dateFinished?.year == year) work,
    ];
    final Map<String, int> fandoms = <String, int>{};
    final Map<String, int> pairings = <String, int>{};
    final Map<String, int> authors = <String, int>{};
    int words = 0;
    int longest = 0;
    String longestTitle = '';
    for (final Work work in read) {
      words += work.wordCount ?? 0;
      if ((work.wordCount ?? 0) > longest) {
        longest = work.wordCount ?? 0;
        longestTitle = work.title;
      }
      final Set<String> seen = <String>{};
      for (final Tag tag in work.tags) {
        if (tag.kind == TagKind.fandom && seen.add('f:${_lower(tag.name)}')) {
          fandoms.update(tag.name, (int v) => v + 1, ifAbsent: () => 1);
        }
        if (tag.kind == TagKind.relationship &&
            seen.add('p:${_lower(tag.name)}')) {
          pairings.update(tag.name, (int v) => v + 1, ifAbsent: () => 1);
        }
      }
      for (final Author author in work.authors) {
        authors.update(author.name, (int v) => v + 1, ifAbsent: () => 1);
      }
    }
    final int rereadsThisYear = (await _db.query(
      'rereads',
      where: 'finished_at >= ? AND finished_at < ?',
      whereArgs: <Object?>[
        DateTime(year).millisecondsSinceEpoch,
        DateTime(year + 1).millisecondsSinceEpoch,
      ],
    ))
        .length;
    return YearReview(
      year: year,
      finished: read.length,
      words: words,
      longestWords: longest,
      longestTitle: longestTitle,
      rereads: rereadsThisYear,
      topFandoms: _top(fandoms),
      topPairings: _top(pairings),
      topAuthors: _top(authors),
      daysRead: (await readingDays(months: 24))
          .values
          .where((ReadingDay day) => day.day.year == year)
          .length,
    );
  }

  static List<MapEntry<String, int>> _top(Map<String, int> map,
      {int limit = 5}) {
    final List<MapEntry<String, int>> list = map.entries.toList()
      ..sort((MapEntry<String, int> a, MapEntry<String, int> b) =>
          b.value.compareTo(a.value));
    return list.take(limit).toList();
  }

  static DateTime? _time(Object? value) =>
      value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;

  static String _lower(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  static int get _now => DateTime.now().millisecondsSinceEpoch;
}

/// The numbers of one year, for the year in review.
class YearReview {
  const YearReview({
    required this.year,
    required this.finished,
    required this.words,
    required this.longestWords,
    required this.longestTitle,
    required this.rereads,
    required this.daysRead,
    required this.topFandoms,
    required this.topPairings,
    required this.topAuthors,
  });

  final int year;
  final int finished;
  final int words;
  final int longestWords;
  final String longestTitle;
  final int rereads;
  final int daysRead;
  final List<MapEntry<String, int>> topFandoms;
  final List<MapEntry<String, int>> topPairings;
  final List<MapEntry<String, int>> topAuthors;

  bool get isEmpty => finished == 0 && rereads == 0 && daysRead == 0;
}
