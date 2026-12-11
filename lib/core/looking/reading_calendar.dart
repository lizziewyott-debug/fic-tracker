/// What I read on each day, for the reading calendar.
///
/// Three sources feed one day:
/// - a work I started (its start date),
/// - a work I finished (its finish date),
/// - a reread (its own finish date),
/// - and a reading event, written when the reader moves on.
///
/// A work appears once per day, so a day that saw its start and its finish
/// counts as one work.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/work.dart';
import 'reread_store.dart';

/// The day as the app stores it: 'yyyy-mm-dd' in local time.
String dayKey(DateTime day) {
  final String month = day.month.toString().padLeft(2, '0');
  final String date = day.day.toString().padLeft(2, '0');
  return '${day.year}-$month-$date';
}

class CalendarEntry {
  const CalendarEntry({
    required this.workId,
    required this.title,
    required this.source,
  });

  final int workId;
  final String title;

  /// 'started', 'finished', 'reread' or 'reading'.
  final String source;

  String get sourceLabel {
    switch (source) {
      case 'started':
        return 'Started';
      case 'finished':
        return 'Finished';
      case 'reread':
        return 'Reread';
      default:
        return 'Reading';
    }
  }
}

/// One reading event, written when the reader moves to a new chapter.
class ReadingEvent {
  const ReadingEvent({
    this.id,
    required this.workId,
    required this.day,
    required this.at,
    this.chapters = 0,
    this.words = 0,
  });

  final int? id;
  final int workId;

  /// 'yyyy-mm-dd', local.
  final String day;

  final DateTime at;
  final int chapters;
  final int words;
}

class ReadingEventStore {
  ReadingEventStore(Database db)
      : _db = db,
        _app = null;

  ReadingEventStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  /// Notes that I read something today. The same work on the same day is one
  /// row, so a long evening does not fill the calendar.
  Future<void> record({
    required int workId,
    DateTime? at,
    int chapters = 0,
    int words = 0,
  }) async {
    final DateTime when = at ?? DateTime.now();
    final String day = dayKey(when);
    final List<Map<String, Object?>> existing = await _database.query(
      'reading_events',
      where: 'work_id = ? AND day = ?',
      whereArgs: <Object?>[workId, day],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      await _database.update(
        'reading_events',
        <String, Object?>{
          'at': when.millisecondsSinceEpoch,
          'chapters': chapters,
          'words': words,
        },
        where: 'id = ?',
        whereArgs: <Object?>[existing.first['id']],
      );
      return;
    }
    await _database.insert('reading_events', <String, Object?>{
      'work_id': workId,
      'day': day,
      'at': when.millisecondsSinceEpoch,
      'chapters': chapters,
      'words': words,
    });
  }

  Future<List<ReadingEvent>> all() async {
    final List<Map<String, Object?>> rows =
        await _database.query('reading_events', orderBy: 'at DESC');
    return rows.map((Map<String, Object?> row) {
      return ReadingEvent(
        id: row['id'] as int?,
        workId: (row['work_id'] as int?) ?? 0,
        day: (row['day'] as String?) ?? '',
        at: DateTime.fromMillisecondsSinceEpoch((row['at'] as int?) ?? 0),
        chapters: (row['chapters'] as int?) ?? 0,
        words: (row['words'] as int?) ?? 0,
      );
    }).toList();
  }
}

/// The reading calendar: day key to the works I read that day.
class ReadingCalendar {
  const ReadingCalendar(this.days);

  /// Key: 'yyyy-mm-dd'. Value: one entry per work, in the order added.
  final Map<String, List<CalendarEntry>> days;

  static ReadingCalendar build({
    required List<Work> works,
    List<Reread> rereads = const <Reread>[],
    List<ReadingEvent> events = const <ReadingEvent>[],
  }) {
    final Map<String, List<CalendarEntry>> days =
        <String, List<CalendarEntry>>{};

    void add(DateTime? day, Work work, String source) {
      if (day == null || work.id == null) {
        return;
      }
      final String key = dayKey(day);
      final List<CalendarEntry> list =
          days.putIfAbsent(key, () => <CalendarEntry>[]);
      final int at = list.indexWhere((CalendarEntry e) => e.workId == work.id);
      if (at >= 0) {
        return;
      }
      list.add(CalendarEntry(
        workId: work.id!,
        title: work.title,
        source: source,
      ));
    }

    for (final Work work in works) {
      add(work.dateStarted, work, 'started');
      add(work.dateFinished, work, 'finished');
    }
    final Map<int, Work> byId = <int, Work>{
      for (final Work work in works)
        if (work.id != null) work.id!: work,
    };
    for (final Reread reread in rereads) {
      final Work? work = byId[reread.workId];
      if (work == null) {
        continue;
      }
      add(reread.finishedAt ?? reread.startedAt, work, 'reread');
    }
    for (final ReadingEvent event in events) {
      final Work? work = byId[event.workId];
      if (work == null) {
        continue;
      }
      final List<CalendarEntry> list =
          days.putIfAbsent(event.day, () => <CalendarEntry>[]);
      if (list.any((CalendarEntry e) => e.workId == work.id)) {
        continue;
      }
      list.add(CalendarEntry(
        workId: work.id!,
        title: work.title,
        source: 'reading',
      ));
    }
    return ReadingCalendar(days);
  }

  List<CalendarEntry> on(DateTime day) =>
      days[dayKey(day)] ?? const <CalendarEntry>[];

  int countOn(DateTime day) => on(day).length;

  /// Every day in the month that has at least one work.
  Map<DateTime, List<CalendarEntry>> month(int year, int month) {
    final Map<DateTime, List<CalendarEntry>> result =
        <DateTime, List<CalendarEntry>>{};
    days.forEach((String key, List<CalendarEntry> entries) {
      final DateTime? date = DateTime.tryParse(key);
      if (date == null || date.year != year || date.month != month) {
        return;
      }
      result[DateTime(date.year, date.month, date.day)] = entries;
    });
    return result;
  }

  int dayCount(int year, int monthNumber) => month(year, monthNumber).length;

  /// Every day key, newest first.
  List<String> get allDayKeys =>
      days.keys.toList()..sort((String a, String b) => b.compareTo(a));
}
