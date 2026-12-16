/// One search box for the whole library.
///
/// It looks in the titles, the authors, the tags, my notes, my highlights and
/// quotes, my reviews and the words of the stories saved on this device. Every
/// hit names the story and the place it matched, so the screen can open the
/// right spot.
///
/// The rules:
/// - blocked authors and tags stay hidden, unless "Show the works I hid" is on;
/// - a story I hid, or one AO3 no longer shows, stays out unless asked for;
/// - spoiler control hides a tag on a story I have not started;
/// - it only reads. It never writes, never sends anything, and never changes a
///   story or a bookmark.
library;

import '../db/app_database.dart';
import '../db/dao/settings_dao.dart';
import '../db/dao/work_dao.dart';
import '../models/enums.dart';
import '../org/org_store.dart';
import '../reviews/work_review.dart';
import '../tags/tag_group_store.dart';
import '../tags/tag_rules.dart';
import 'text_index.dart';

/// Where a hit was found.
enum SearchKind {
  title('Title'),
  author('Author'),
  tag('Tag'),
  note('My notes'),
  quote('Highlights and quotes'),
  review('My review'),
  fileText('Saved story text'),
  tagGroup('My tag group');

  const SearchKind(this.label);

  /// The words on the filter chip.
  final String label;
}

/// One place the search matched.
class SearchHit {
  const SearchHit({
    required this.kind,
    required this.workId,
    required this.ficTitle,
    this.authorName = '',
    this.matchText = '',
    this.markId,
    this.chapter,
  });

  final SearchKind kind;

  /// The story to open.
  final int workId;

  final String ficTitle;
  final String authorName;

  /// A short piece of text around the match, for the list.
  final String matchText;

  /// The highlight or quote to jump to, when the hit is a quote.
  final int? markId;

  /// The chapter name for a quote, when known.
  final String? chapter;
}

/// Runs one search across every kind of place.
class GlobalSearch {
  GlobalSearch(this._app);

  final AppDatabase _app;

  /// The words the search box shows when nothing is typed.
  static const Set<SearchKind> allKinds = <SearchKind>{
    SearchKind.title,
    SearchKind.author,
    SearchKind.tag,
    SearchKind.note,
    SearchKind.quote,
    SearchKind.review,
    SearchKind.fileText,
    SearchKind.tagGroup,
  };

  /// Looks for [query] in every kind in [kinds].
  ///
  /// [includeHidden] also looks in stories I hid or AO3 removed. A phrase with
  /// no letters or numbers gives an empty list.
  Future<List<SearchHit>> search(
    String query, {
    Set<SearchKind> kinds = allKinds,
    bool includeHidden = false,
    int limit = 200,
  }) async {
    final String needle = query.trim();
    if (needle.isEmpty || limit <= 0) {
      return const <SearchHit>[];
    }
    final _Scope scope = await _readScope(includeHidden: includeHidden);
    final List<SearchHit> hits = <SearchHit>[];

    if (kinds.contains(SearchKind.title)) {
      await _addTitleHits(needle, scope, limit, hits);
    }
    if (kinds.contains(SearchKind.author)) {
      await _addAuthorHits(needle, scope, limit, hits);
    }
    if (kinds.contains(SearchKind.tag)) {
      await _addTagHits(needle, scope, limit, hits);
    }
    if (kinds.contains(SearchKind.note)) {
      await _addNoteHits(needle, scope, limit, hits);
    }
    if (kinds.contains(SearchKind.quote)) {
      await _addQuoteHits(needle, scope, limit, hits);
    }
    if (kinds.contains(SearchKind.review)) {
      await _addReviewHits(needle, scope, limit, hits);
    }
    if (kinds.contains(SearchKind.fileText)) {
      await _addFileTextHits(needle, scope, limit, hits);
    }
    if (kinds.contains(SearchKind.tagGroup)) {
      await _addGroupHits(needle, scope, limit, hits);
    }

    hits.sort((SearchHit a, SearchHit b) {
      final int byKind = a.kind.index.compareTo(b.kind.index);
      if (byKind != 0) {
        return byKind;
      }
      return a.ficTitle.toLowerCase().compareTo(b.ficTitle.toLowerCase());
    });
    return hits.length > limit ? hits.sublist(0, limit) : hits;
  }

  // ------------------------------------------------------------------ the scope

  /// Everything a query must respect, read once.
  Future<_Scope> _readScope({required bool includeHidden}) async {
    final OrgStore org = OrgStore(_app, WorkDao.fromAppDatabase(_app));
    final bool showBlocked = await org.showBlocked();
    final bool spoilers = await org.spoilersOn();
    final List<String> blockedAuthors =
        showBlocked ? const <String>[] : await org.blocked('author');
    final List<String> blockedTags =
        showBlocked ? const <String>[] : await org.blocked('tag');
    final List<String> blockedBookmarkTags =
        showBlocked ? const <String>[] : await org.blocked('bookmark_tag');

    final List<String> clauses = <String>[];
    final List<Object?> args = <Object?>[];
    if (!includeHidden) {
      clauses.add('w.is_hidden = 0');
      clauses.add('w.is_deleted_on_ao3 = 0');
    }
    if (blockedAuthors.isNotEmpty) {
      clauses.add(
        'w.id NOT IN (SELECT wa.work_id FROM work_authors wa '
        'JOIN authors a ON a.id = wa.author_id '
        'WHERE LOWER(a.name) IN (${_marks(blockedAuthors.length)}))',
      );
      args.addAll(blockedAuthors.map((String n) => n.trim().toLowerCase()));
    }
    if (blockedTags.isNotEmpty) {
      clauses.add(
        'w.id NOT IN (SELECT wt.work_id FROM work_tags wt '
        'JOIN tags t ON t.id = wt.tag_id '
        "WHERE t.kind != 'bookmark' "
        'AND LOWER(t.name) IN (${_marks(blockedTags.length)}))',
      );
      args.addAll(blockedTags.map((String n) => n.trim().toLowerCase()));
    }
    if (blockedBookmarkTags.isNotEmpty) {
      clauses.add(
        'w.id NOT IN (SELECT wt.work_id FROM work_tags wt '
        'JOIN tags t ON t.id = wt.tag_id '
        "WHERE t.kind = 'bookmark' "
        'AND LOWER(t.name) IN (${_marks(blockedBookmarkTags.length)}))',
      );
      args.addAll(
          blockedBookmarkTags.map((String n) => n.trim().toLowerCase()));
    }

    final Map<int, _WorkMeta> works = await _readWorks();
    if (blockedAuthors.isNotEmpty ||
        blockedTags.isNotEmpty ||
        blockedBookmarkTags.isNotEmpty) {
      final Set<int> blocked = await _blockedWorkIds(
        authors: blockedAuthors,
        tags: blockedTags,
        bookmarkTags: blockedBookmarkTags,
      );
      if (blocked.isNotEmpty) {
        works.removeWhere((int id, _WorkMeta _) => blocked.contains(id));
      }
    }
    if (!includeHidden) {
      works.removeWhere(
        (int _, _WorkMeta meta) => meta.hidden || meta.gone,
      );
    }

    return _Scope(
      works: works,
      clause: clauses.isEmpty ? '1 = 1' : clauses.join(' AND '),
      args: args,
      spoilers: spoilers,
    );
  }

  Future<Map<int, _WorkMeta>> _readWorks() async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT id, title, is_hidden, is_deleted_on_ao3, reading_status, '
      'current_chapter FROM works',
    );
    final List<Map<String, Object?>> authorRows = await _app.db.rawQuery(
      'SELECT wa.work_id AS work_id, a.name AS name FROM work_authors wa '
      'JOIN authors a ON a.id = wa.author_id '
      'ORDER BY wa.work_id, wa.position',
    );
    final Map<int, List<String>> authors = <int, List<String>>{};
    for (final Map<String, Object?> row in authorRows) {
      final int? workId = _int(row['work_id']);
      final String name = (row['name'] as String?)?.trim() ?? '';
      if (workId == null || name.isEmpty) {
        continue;
      }
      authors.putIfAbsent(workId, () => <String>[]).add(name);
    }
    final Map<int, _WorkMeta> works = <int, _WorkMeta>{};
    for (final Map<String, Object?> row in rows) {
      final int? id = _int(row['id']);
      if (id == null) {
        continue;
      }
      works[id] = _WorkMeta(
        id: id,
        title: (row['title'] as String?) ?? '',
        author: (authors[id] ?? const <String>[]).join(', '),
        status: ReadingStatus.fromDb(row['reading_status']),
        currentChapter: _int(row['current_chapter']),
        hidden: row['is_hidden'] == 1,
        gone: row['is_deleted_on_ao3'] == 1,
      );
    }
    return works;
  }

  /// The stories a blocked author or a blocked tag hides.
  Future<Set<int>> _blockedWorkIds({
    required List<String> authors,
    required List<String> tags,
    required List<String> bookmarkTags,
  }) async {
    final Set<int> ids = <int>{};
    if (authors.isNotEmpty) {
      final List<Map<String, Object?>> rows = await _app.db.rawQuery(
        'SELECT DISTINCT wa.work_id AS work_id FROM work_authors wa '
        'JOIN authors a ON a.id = wa.author_id '
        'WHERE LOWER(a.name) IN (${_marks(authors.length)})',
        <Object?>[for (final String name in authors) name.trim().toLowerCase()],
      );
      ids.addAll(rows
          .map((Map<String, Object?> row) => _int(row['work_id']))
          .whereType<int>());
    }
    if (tags.isNotEmpty) {
      final List<Map<String, Object?>> rows = await _app.db.rawQuery(
        'SELECT DISTINCT wt.work_id AS work_id FROM work_tags wt '
        'JOIN tags t ON t.id = wt.tag_id '
        "WHERE t.kind != 'bookmark' "
        'AND LOWER(t.name) IN (${_marks(tags.length)})',
        <Object?>[for (final String name in tags) name.trim().toLowerCase()],
      );
      ids.addAll(rows
          .map((Map<String, Object?> row) => _int(row['work_id']))
          .whereType<int>());
    }
    if (bookmarkTags.isNotEmpty) {
      final List<Map<String, Object?>> rows = await _app.db.rawQuery(
        'SELECT DISTINCT wt.work_id AS work_id FROM work_tags wt '
        'JOIN tags t ON t.id = wt.tag_id '
        "WHERE t.kind = 'bookmark' "
        'AND LOWER(t.name) IN (${_marks(bookmarkTags.length)})',
        <Object?>[
          for (final String name in bookmarkTags) name.trim().toLowerCase()
        ],
      );
      ids.addAll(rows
          .map((Map<String, Object?> row) => _int(row['work_id']))
          .whereType<int>());
    }
    return ids;
  }

  // -------------------------------------------------------------------- kinds

  Future<void> _addTitleHits(
    String needle,
    _Scope scope,
    int limit,
    List<SearchHit> hits,
  ) async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT w.id AS id, w.title AS title FROM works w '
      'WHERE ${scope.clause} AND LOWER(w.title) LIKE ? ESCAPE \'\\\' LIMIT ?',
      <Object?>[...scope.args, _like(needle), limit],
    );
    for (final Map<String, Object?> row in rows) {
      final _WorkMeta? meta = scope.works[_int(row['id'])];
      if (meta == null) {
        continue;
      }
      hits.add(_hit(SearchKind.title, meta, (row['title'] as String?) ?? ''));
    }
  }

  Future<void> _addAuthorHits(
    String needle,
    _Scope scope,
    int limit,
    List<SearchHit> hits,
  ) async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT DISTINCT w.id AS id, a.name AS name FROM works w '
      'JOIN work_authors wa ON wa.work_id = w.id '
      'JOIN authors a ON a.id = wa.author_id '
      'WHERE ${scope.clause} AND LOWER(a.name) LIKE ? ESCAPE \'\\\' LIMIT ?',
      <Object?>[...scope.args, _like(needle), limit],
    );
    for (final Map<String, Object?> row in rows) {
      final _WorkMeta? meta = scope.works[_int(row['id'])];
      if (meta == null) {
        continue;
      }
      hits.add(
        _hit(SearchKind.author, meta, 'by ${(row['name'] as String?) ?? ''}'),
      );
    }
  }

  Future<void> _addTagHits(
    String needle,
    _Scope scope,
    int limit,
    List<SearchHit> hits,
  ) async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT DISTINCT w.id AS id, t.name AS name, w.reading_status AS status, '
      'w.current_chapter AS current_chapter FROM works w '
      'JOIN work_tags wt ON wt.work_id = w.id '
      'JOIN tags t ON t.id = wt.tag_id '
      'WHERE ${scope.clause} AND LOWER(t.name) LIKE ? ESCAPE \'\\\' LIMIT ?',
      <Object?>[...scope.args, _like(needle), limit],
    );
    for (final Map<String, Object?> row in rows) {
      final _WorkMeta? meta = scope.works[_int(row['id'])];
      if (meta == null) {
        continue;
      }
      final String name = (row['name'] as String?) ?? '';
      final bool unstarted = meta.currentChapter == null &&
          (meta.status == ReadingStatus.unread ||
              meta.status == ReadingStatus.toBeRead);
      // Spoiler control: the hit stays, but the tag name does not show.
      final String text =
          scope.spoilers && unstarted ? 'Hidden by spoiler control' : name;
      hits.add(_hit(SearchKind.tag, meta, text));
    }
  }

  Future<void> _addNoteHits(
    String needle,
    _Scope scope,
    int limit,
    List<SearchHit> hits,
  ) async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT w.id AS id, w.notes AS notes FROM works w '
      'WHERE ${scope.clause} AND IFNULL(w.notes, \'\') != \'\' '
      'AND LOWER(w.notes) LIKE ? ESCAPE \'\\\' LIMIT ?',
      <Object?>[...scope.args, _like(needle), limit],
    );
    for (final Map<String, Object?> row in rows) {
      final _WorkMeta? meta = scope.works[_int(row['id'])];
      if (meta == null) {
        continue;
      }
      hits.add(_hit(
        SearchKind.note,
        meta,
        snippet((row['notes'] as String?) ?? '', needle),
      ));
    }
  }

  Future<void> _addQuoteHits(
    String needle,
    _Scope scope,
    int limit,
    List<SearchHit> hits,
  ) async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT m.id AS id, m.work_id AS work_id, m.chapter_index AS chapter_index, '
      'm.text AS text, m.note AS note FROM reader_marks m '
      'JOIN works w ON w.id = m.work_id '
      'WHERE ${scope.clause} AND m.kind = \'highlight\' '
      'AND (LOWER(m.text) LIKE ? ESCAPE \'\\\' '
      'OR LOWER(IFNULL(m.note, \'\')) LIKE ? ESCAPE \'\\\') LIMIT ?',
      <Object?>[...scope.args, _like(needle), _like(needle), limit],
    );
    for (final Map<String, Object?> row in rows) {
      final int? workId = _int(row['work_id']);
      final _WorkMeta? meta = workId == null ? null : scope.works[workId];
      if (meta == null) {
        continue;
      }
      final String text = '${row['text'] ?? ''} ${row['note'] ?? ''}'.trim();
      final int chapterIndex = _int(row['chapter_index']) ?? 0;
      hits.add(SearchHit(
        kind: SearchKind.quote,
        workId: workId!,
        ficTitle: meta.title,
        authorName: meta.author,
        matchText: snippet(text, needle),
        markId: _int(row['id']),
        chapter: 'Chapter ${chapterIndex + 1}',
      ));
    }
  }

  /// Reviews live in one settings key, so they are read here and matched in
  /// Dart. A review is only my own words; nothing is sent anywhere.
  Future<void> _addReviewHits(
    String needle,
    _Scope scope,
    int limit,
    List<SearchHit> hits,
  ) async {
    final Map<int, WorkReview> reviews =
        await ReviewStore(SettingsDao.fromAppDatabase(_app)).all();
    final String find = needle.toLowerCase();
    for (final MapEntry<int, WorkReview> entry in reviews.entries) {
      final _WorkMeta? meta = scope.works[entry.key];
      if (meta == null) {
        continue;
      }
      final WorkReview review = entry.value;
      final String liked = review.liked;
      final String notWorked = review.notWorked;
      final String verdict = review.verdict?.label ?? '';
      if (!liked.toLowerCase().contains(find) &&
          !notWorked.toLowerCase().contains(find) &&
          !verdict.toLowerCase().contains(find)) {
        continue;
      }
      final String text = liked.trim().isNotEmpty
          ? liked
          : (notWorked.trim().isNotEmpty ? notWorked : verdict);
      hits.add(_hit(SearchKind.review, meta, snippet(text, needle)));
    }
  }

  /// Saved story text comes from the table. A story whose file has no words
  /// there yet is read once, so the first search can be slow on a big library.
  Future<void> _addFileTextHits(
    String needle,
    _Scope scope,
    int limit,
    List<SearchHit> hits,
  ) async {
    final TextIndex index = TextIndex(_app);
    if (await index.unindexedFileCount() > 0) {
      await index.buildMissing();
    }
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT f.work_id AS work_id, f.text AS text FROM file_text f '
      'JOIN works w ON w.id = f.work_id '
      'WHERE ${scope.clause} AND LOWER(f.text) LIKE ? ESCAPE \'\\\' LIMIT ?',
      <Object?>[...scope.args, _like(needle), limit],
    );
    for (final Map<String, Object?> row in rows) {
      final int? workId = _int(row['work_id']);
      final _WorkMeta? meta = workId == null ? null : scope.works[workId];
      if (meta == null) {
        continue;
      }
      hits.add(
        _hit(SearchKind.fileText, meta,
            snippet((row['text'] as String?) ?? '', needle)),
      );
    }
  }

  /// A search for the name of one of my tag groups finds every fic that has
  /// at least one tag of the group. The tags on the fics are not changed.
  Future<void> _addGroupHits(
    String needle,
    _Scope scope,
    int limit,
    List<SearchHit> hits,
  ) async {
    final List<TagGroup> groups =
        await TagGroupStore.fromAppDatabase(_app).all();
    final String find = needle.toLowerCase();
    for (final TagGroup group in groups) {
      if (!group.name.toLowerCase().contains(find) || group.tags.isEmpty) {
        continue;
      }
      final List<String> names = <String>[];
      for (final String tag in group.tags) {
        names.add(tag.trim().toLowerCase());
        if (TagRules.hasSlash(tag) || TagRules.hasAmpersand(tag)) {
          final List<String> parts = TagRules.pairParts(tag);
          if (parts.length == 2) {
            names.add(
              '${parts[1]}${tag.contains('/') ? '/' : '&'}${parts[0]}'
                  .toLowerCase(),
            );
          }
        }
      }
      final String placeholders =
          List<String>.filled(names.length, '?').join(',');
      final List<Map<String, Object?>> rows = await _app.db.rawQuery(
        'SELECT DISTINCT w.id AS id FROM works w '
        'JOIN work_tags wt ON wt.work_id = w.id '
        'JOIN tags t ON t.id = wt.tag_id '
        'WHERE ${scope.clause} '
        'AND LOWER(TRIM(t.name)) IN ($placeholders) LIMIT ?',
        <Object?>[...scope.args, ...names, limit],
      );
      for (final Map<String, Object?> row in rows) {
        final _WorkMeta? meta = scope.works[_int(row['id'])];
        if (meta == null) {
          continue;
        }
        hits.add(SearchHit(
          kind: SearchKind.tagGroup,
          workId: meta.id,
          ficTitle: meta.title,
          authorName: meta.author,
          matchText: 'Group “${group.name}” · ${group.tags.length} tags',
        ));
      }
    }
  }

  // ------------------------------------------------------------------ helpers

  static SearchHit _hit(SearchKind kind, _WorkMeta meta, String text) {
    return SearchHit(
      kind: kind,
      workId: meta.id,
      ficTitle: meta.title,
      authorName: meta.author,
      matchText: text,
    );
  }

  /// A short piece of [text] around the first match, with the match in
  /// brackets. New lines become spaces, so a row stays one line.
  static String snippet(String text, String needle, {int radius = 45}) {
    final String flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.isEmpty) {
      return '';
    }
    final String find = needle.toLowerCase();
    final int at = flat.toLowerCase().indexOf(find);
    if (at < 0) {
      return flat.length <= 120 ? flat : '${flat.substring(0, 119)}…';
    }
    final int from = at - radius < 0 ? 0 : at - radius;
    final int end = at + find.length;
    final int to = end + radius > flat.length ? flat.length : end + radius;
    final String before = flat.substring(from, at);
    final String match = flat.substring(at, end);
    final String after = flat.substring(end, to);
    return '${from > 0 ? '…' : ''}$before[$match]$after'
        '${to < flat.length ? '…' : ''}';
  }

  /// A `LIKE` pattern that treats %, _ and \ as plain letters.
  static String _like(String text) {
    final String escaped = text.replaceAllMapped(
      RegExp(r'[\\%_]'),
      (Match match) => '\\${match[0]}',
    );
    return '%$escaped%';
  }

  static String _marks(int count) => List<String>.filled(count, '?').join(', ');

  static int? _int(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }
}

/// The hidden and blocked rules for one search, and the stories it may show.
class _Scope {
  const _Scope({
    required this.works,
    required this.clause,
    required this.args,
    required this.spoilers,
  });

  final Map<int, _WorkMeta> works;
  final String clause;
  final List<Object?> args;
  final bool spoilers;
}

/// What a search result needs to know about one story.
class _WorkMeta {
  const _WorkMeta({
    required this.id,
    required this.title,
    required this.author,
    required this.status,
    required this.currentChapter,
    required this.hidden,
    required this.gone,
  });

  final int id;
  final String title;
  final String author;
  final ReadingStatus status;
  final int? currentChapter;
  final bool hidden;
  final bool gone;
}
