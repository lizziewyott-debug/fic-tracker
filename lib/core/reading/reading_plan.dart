/// A reading plan for one fic: the day I want to finish it, and the pace that
/// day asks for.
///
/// The tables hold only the date and the pause switch. Every number here is
/// worked out from the fic, so a plan follows a new chapter or a new place in
/// the story without a stored copy going stale.
///
/// Nothing here leaves the device and nothing is sent to AO3.
library;

import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../db/dao/work_dao.dart';
import '../models/work.dart';

/// One plan.
class ReadingPlan {
  const ReadingPlan({
    required this.workId,
    required this.targetDate,
    this.paused = false,
  });

  final int workId;

  /// The day I want to finish the fic. Only the date part matters.
  final DateTime targetDate;

  /// A paused plan is kept but never called behind.
  final bool paused;

  ReadingPlan copyWith({DateTime? targetDate, bool? paused}) => ReadingPlan(
        workId: workId,
        targetDate: targetDate ?? this.targetDate,
        paused: paused ?? this.paused,
      );
}

/// What the plan asks for, worked out from the fic.
class PlanPace {
  const PlanPace({
    required this.chaptersLeft,
    required this.wordsLeft,
    required this.daysLeft,
    required this.chaptersPerDay,
    required this.wordsPerDay,
    required this.behind,
    required this.progress,
  });

  /// Chapters still to read. Zero for a finished fic.
  final int chaptersLeft;

  /// Words still to read, as a fair share of the fic.
  final int wordsLeft;

  /// Whole days from today to the finish day. Negative after that day.
  final int daysLeft;

  /// The pace the plan asks for, a chapter or a word at a time.
  final double chaptersPerDay;
  final double wordsPerDay;

  /// True when the finish day is here or gone and chapters are left.
  final bool behind;

  /// How far through the fic I am, from 0 to 1.
  final double progress;

  int get wholeChaptersPerDay => chaptersPerDay.ceil();

  /// One plain sentence for the screen and the screen reader.
  String get sentence {
    if (chaptersLeft <= 0) {
      return 'Done. Nothing is left to read.';
    }
    final String days = daysLeft < 0
        ? 'the day has passed'
        : daysLeft == 0
            ? 'today is the last day'
            : daysLeft == 1
                ? 'one day left'
                : '$daysLeft days left';
    return 'About $wholeChaptersPerDay chapter(s) a day, or '
        '${_thousands(wordsPerDay.round())} words a day, with $days.';
  }

  static String _thousands(int value) {
    final String text = value.toString();
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      if (i > 0 && (text.length - i) % 3 == 0) {
        out.write(',');
      }
      out.write(text[i]);
    }
    return out.toString();
  }
}

/// Reads and writes plans.
class ReadingPlanStore {
  ReadingPlanStore(this._database, this._works);

  final AppDatabase _database;
  final WorkDao _works;

  Database get _db => _database.db;

  Future<ReadingPlan?> forWork(int workId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'reading_plans',
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
      limit: 1,
    );
    return rows.isEmpty ? null : _fromMap(rows.first);
  }

  Future<Map<int, ReadingPlan>> all() async {
    final List<Map<String, Object?>> rows = await _db.query('reading_plans');
    return <int, ReadingPlan>{
      for (final Map<String, Object?> row in rows)
        (_fromMap(row)).workId: _fromMap(row),
    };
  }

  /// Saves a plan. A new date on an old plan replaces the old date.
  Future<void> save(ReadingPlan plan) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.insert(
      'reading_plans',
      <String, Object?>{
        'work_id': plan.workId,
        'target_date': _dayMillis(plan.targetDate),
        'paused': plan.paused ? 1 : 0,
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> pause(int workId, bool paused) async {
    await _db.update(
      'reading_plans',
      <String, Object?>{
        'paused': paused ? 1 : 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
    );
  }

  Future<void> remove(int workId) async {
    await _db.delete(
      'reading_plans',
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
    );
  }

  /// The pace for one fic, worked out from its own chapters and words.
  PlanPace paceFor(Work work, ReadingPlan plan, {DateTime? now}) {
    final DateTime today = _dateOnly(now ?? DateTime.now());
    final DateTime target = _dateOnly(plan.targetDate);
    final int daysLeft = target.difference(today).inDays;

    final int total = (work.chaptersTotal ?? 0) > 0
        ? work.chaptersTotal!
        : (work.chaptersPosted ?? 0);
    final int at = work.currentChapter ?? 0;
    final int chaptersLeft = math.max(0, total - at);
    final int words = work.wordCount ?? 0;
    final double wordsPerChapter =
        total <= 0 ? words.toDouble() : words / total;
    final int wordsLeft = total <= 0
        ? words
        : math.max(0, (wordsPerChapter * chaptersLeft).round());

    final int days = daysLeft < 1 ? 1 : daysLeft;
    final double chaptersPerDay = chaptersLeft / days;
    final double wordsPerDay = wordsLeft / days;
    final bool behind = !plan.paused && chaptersLeft > 0 && daysLeft <= 0;

    return PlanPace(
      chaptersLeft: chaptersLeft,
      wordsLeft: wordsLeft,
      daysLeft: daysLeft,
      chaptersPerDay: chaptersPerDay,
      wordsPerDay: wordsPerDay,
      behind: behind,
      progress: work.progress,
    );
  }

  /// Every plan that is due or late, newest finish day first.
  ///
  /// Paused plans are left out: a paused plan cannot fall behind.
  Future<List<(Work, ReadingPlan, PlanPace)>> behind() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT p.* FROM reading_plans p JOIN works w ON w.id = p.work_id '
      'WHERE p.paused = 0 ORDER BY p.target_date ASC',
    );
    final List<(Work, ReadingPlan, PlanPace)> out =
        <(Work, ReadingPlan, PlanPace)>[];
    for (final Map<String, Object?> row in rows) {
      final ReadingPlan plan = _fromMap(row);
      final Work? work = await _works.findById(plan.workId);
      if (work == null) {
        continue;
      }
      final PlanPace pace = paceFor(work, plan);
      if (pace.behind) {
        out.add((work, plan, pace));
      }
    }
    return out;
  }

  static ReadingPlan _fromMap(Map<String, Object?> row) {
    final int millis = (row['target_date'] as num?)?.toInt() ?? 0;
    return ReadingPlan(
      workId: (row['work_id']! as num).toInt(),
      targetDate: DateTime.fromMillisecondsSinceEpoch(millis),
      paused: ((row['paused'] as num?)?.toInt() ?? 0) == 1,
    );
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static int _dayMillis(DateTime value) =>
      _dateOnly(value).millisecondsSinceEpoch;
}
