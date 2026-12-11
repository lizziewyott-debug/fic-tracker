/// Words I want the reader to show differently, for example a name I always
/// misread. A rule can belong to one work or to every work.
///
/// The reader asks for the rules when it opens a story. Nothing here changes a
/// downloaded file: the change is only on the screen.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

class WordReplacement {
  const WordReplacement({
    this.id,
    required this.from,
    required this.to,
    this.workId,
  });

  final int? id;
  final String from;
  final String to;

  /// Null means every work.
  final int? workId;

  bool get isEverywhere => workId == null;
}

class WordReplacementStore {
  WordReplacementStore(Database db)
      : _db = db,
        _app = null;

  WordReplacementStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  /// A rule with nothing to find is refused, and the same word for the same
  /// work replaces the earlier rule instead of adding a second one.
  Future<int?> add(WordReplacement rule) async {
    final String from = rule.from.trim();
    final String to = rule.to.trim();
    if (from.isEmpty || from == to) {
      return null;
    }
    // A NULL host value is refused by SQLite here, so the two cases are asked
    // for apart.
    if (rule.workId == null) {
      await _database.delete(
        'word_replacements',
        where: 'from_text = ? AND work_id IS NULL',
        whereArgs: <Object?>[from],
      );
    } else {
      await _database.delete(
        'word_replacements',
        where: 'from_text = ? AND work_id = ?',
        whereArgs: <Object?>[from, rule.workId],
      );
    }
    return _database.insert('word_replacements', <String, Object?>{
      'work_id': rule.workId,
      'from_text': from,
      'to_text': to,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> remove(int id) async {
    await _database
        .delete('word_replacements', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<List<WordReplacement>> all() async {
    final List<Map<String, Object?>> rows =
        await _database.query('word_replacements', orderBy: 'from_text');
    return rows.map(_row).toList();
  }

  /// The rules that apply to one work: its own rules and the ones for every
  /// work. A rule for the work wins over a rule for every work.
  Future<List<WordReplacement>> forWork(int workId) async {
    final List<WordReplacement> rules = await all();
    final List<WordReplacement> mine = rules
        .where((WordReplacement r) => r.workId == workId || r.workId == null)
        .toList();
    final Set<String> owned = <String>{
      for (final WordReplacement r in mine)
        if (r.workId != null) r.from.toLowerCase(),
    };
    return mine
        .where((WordReplacement r) =>
            r.workId != null || !owned.contains(r.from.toLowerCase()))
        .toList();
  }

  /// The text with the rules applied. The longest word goes first, so a short
  /// word does not break a longer one.
  static String apply(String text, List<WordReplacement> rules) {
    if (text.isEmpty || rules.isEmpty) {
      return text;
    }
    final List<WordReplacement> sorted = rules.toList()
      ..sort((WordReplacement a, WordReplacement b) =>
          b.from.length.compareTo(a.from.length));
    String result = text;
    for (final WordReplacement rule in sorted) {
      result = result.replaceAll(rule.from, rule.to);
    }
    return result;
  }

  static WordReplacement _row(Map<String, Object?> row) {
    return WordReplacement(
      id: row['id'] as int?,
      from: (row['from_text'] as String?) ?? '',
      to: (row['to_text'] as String?) ?? '',
      workId: row['work_id'] as int?,
    );
  }
}
