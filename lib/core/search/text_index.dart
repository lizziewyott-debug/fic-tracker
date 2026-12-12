/// The plain text of the stories saved on this device, kept in the library.
///
/// The search box can look inside a downloaded story only when the words are in
/// a table. This class reads each saved file once and stores its words in
/// `file_text`. The words already belong to me: the file is only read, never
/// changed, and nothing leaves the device.
///
/// The table is a copy, not a new truth. If it is lost, the next search reads
/// the files again. That is why a sync file does not carry it.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/enums.dart';
import '../reader/book.dart';
import '../reader/book_opener.dart';

/// What one build did.
class TextIndexReport {
  const TextIndexReport({
    this.indexed = 0,
    this.skipped = 0,
    this.problems = const <String>[],
    this.stopped = false,
  });

  /// How many stories now have their words in the table.
  final int indexed;

  /// How many files could not be read.
  final int skipped;

  /// One short line for each file that was skipped, in plain words.
  final List<String> problems;

  /// True when the build was stopped before it finished.
  final bool stopped;
}

class TextIndex {
  TextIndex(this._app);

  final AppDatabase _app;

  /// How many saved stories have a file but no words in the table yet.
  Future<int> unindexedFileCount() async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT COUNT(DISTINCT d.work_id) AS n FROM downloads d '
      'LEFT JOIN file_text f ON f.work_id = d.work_id '
      'WHERE d.is_current = 1 AND f.work_id IS NULL',
    );
    return _number(rows.isEmpty ? null : rows.first['n']);
  }

  /// True when this story's words are in the table.
  Future<bool> isIndexed(int workId) async {
    final List<Map<String, Object?>> rows = await _app.db.query(
      'file_text',
      columns: <String>['work_id'],
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Reads every saved story that has no words in the table yet.
  ///
  /// One file that will not open is skipped and written into the report. It
  /// never stops the rest, and it never changes the file.
  Future<TextIndexReport> buildMissing({
    void Function(int done, int total)? onProgress,
    bool Function()? stop,
  }) async {
    final List<int> workIds = await _workIdsWithoutText();
    final int total = workIds.length;
    int done = 0;
    int indexed = 0;
    int skipped = 0;
    final List<String> problems = <String>[];

    for (final int workId in workIds) {
      if (stop != null && stop()) {
        return TextIndexReport(
          indexed: indexed,
          skipped: skipped,
          problems: problems,
          stopped: true,
        );
      }
      final String? text = await _readText(workId, problems);
      if (text == null) {
        skipped++;
      } else {
        await _app.db.insert(
          'file_text',
          <String, Object?>{
            'work_id': workId,
            'text': text,
            'letter_count': text.length,
            'built_at': DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        indexed++;
      }
      done++;
      if (onProgress != null) {
        onProgress(done, total);
      }
    }
    return TextIndexReport(
      indexed: indexed,
      skipped: skipped,
      problems: problems,
    );
  }

  /// The stories that have a current file and no words in the table.
  Future<List<int>> _workIdsWithoutText() async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT DISTINCT d.work_id AS work_id FROM downloads d '
      'LEFT JOIN file_text f ON f.work_id = d.work_id '
      'WHERE d.is_current = 1 AND f.work_id IS NULL '
      'ORDER BY d.work_id',
    );
    return <int>[
      for (final Map<String, Object?> row in rows)
        if (row['work_id'] is int) row['work_id']! as int,
    ];
  }

  /// The words of one story, or null when no file could be read.
  Future<String?> _readText(int workId, List<String> problems) async {
    final List<Map<String, Object?>> rows = await _app.db.query(
      'downloads',
      columns: <String>['file_path', 'format'],
      where: 'work_id = ? AND is_current = 1',
      whereArgs: <Object?>[workId],
      orderBy: 'downloaded_at DESC',
    );
    if (rows.isEmpty) {
      problems.add('Story $workId: there is no saved file any more.');
      return null;
    }
    for (final Map<String, Object?> row in rows) {
      final String path = (row['file_path'] as String?) ?? '';
      if (path.isEmpty) {
        continue;
      }
      try {
        final BookDocument book = await const BookOpener().openFile(
          path,
          format: DownloadFormat.fromDb(row['format']),
        );
        final String text = book.chapters
            .map((BookChapter chapter) => chapter.text)
            .where((String part) => part.trim().isNotEmpty)
            .join('\n\n');
        if (text.trim().length < 20) {
          problems.add('Story $workId: the file holds no readable words.');
          continue;
        }
        return text;
      } on BookOpenException catch (error) {
        problems.add('Story $workId: ${error.message}');
      } on Object catch (error) {
        problems.add('Story $workId: the file could not be read ($error).');
      }
    }
    return null;
  }

  static int _number(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;
}
