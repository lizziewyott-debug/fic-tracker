/// The numbers on the Dashboard, worked out from the library alone.
///
/// The maths lives here so a test can check it without a screen. Every figure
/// says how many works it is based on.
library;

import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';

/// The year I count as the year a work was read.
DateTime? finishedOn(Work work) {
  if (work.dateFinished != null) {
    return work.dateFinished;
  }
  if (work.readingStatus.countsAsFinished) {
    return work.updatedAt;
  }
  return null;
}

class MonthWords {
  const MonthWords(this.month, this.words);

  /// 1 for January.
  final int month;

  final int words;
}

class StatusCount {
  const StatusCount(this.status, this.count);

  final ReadingStatus status;
  final int count;
}

/// A work that is due a new chapter in the next seven days.
class DueUpdate {
  const DueUpdate(this.work, this.expected, this.overdue);

  final Work work;
  final DateTime expected;
  final bool overdue;
}

class DashboardFigures {
  const DashboardFigures({
    required this.year,
    required this.finished,
    required this.wordsRead,
    required this.chaptersRead,
    required this.currentlyReading,
    required this.wipsFollowed,
    required this.goalWords,
    required this.months,
    required this.statuses,
    required this.fandoms,
    required this.dueThisWeek,
  });

  factory DashboardFigures.of(
    List<Work> works, {
    required int year,
    required int goalWords,
    required DateTime today,
  }) {
    int finished = 0;
    int words = 0;
    int chapters = 0;
    final Map<int, int> byMonth = <int, int>{};
    final Set<String> fandoms = <String>{};
    final Map<ReadingStatus, int> statuses = <ReadingStatus, int>{};
    int reading = 0;
    int wips = 0;

    for (final Work work in works) {
      statuses.update(work.readingStatus, (int n) => n + 1, ifAbsent: () => 1);
      if (work.readingStatus == ReadingStatus.reading ||
          work.readingStatus == ReadingStatus.rereading) {
        reading++;
        chapters += work.currentChapter ?? 0;
      }
      if (work.isWip &&
          work.readingStatus != ReadingStatus.dropped &&
          work.readingStatus != ReadingStatus.unread) {
        wips++;
      }
      final DateTime? when = finishedOn(work);
      if (when == null || when.year != year) {
        continue;
      }
      finished++;
      words += work.wordCount ?? 0;
      chapters += work.chaptersPosted ?? 0;
      byMonth.update(when.month, (int n) => n + (work.wordCount ?? 0),
          ifAbsent: () => work.wordCount ?? 0);
      for (final String fandom in _fandomNames(work)) {
        fandoms.add(fandom);
      }
    }

    return DashboardFigures(
      year: year,
      finished: finished,
      wordsRead: words,
      chaptersRead: chapters,
      currentlyReading: reading,
      wipsFollowed: wips,
      goalWords: goalWords,
      months: <MonthWords>[
        for (int m = 1; m <= 12; m++) MonthWords(m, byMonth[m] ?? 0),
      ],
      statuses: <StatusCount>[
        for (final ReadingStatus status in ReadingStatus.values)
          if ((statuses[status] ?? 0) > 0)
            StatusCount(status, statuses[status]!),
      ],
      fandoms: fandoms.toList()..sort(),
      dueThisWeek: _dueThisWeek(works, today),
    );
  }

  final int year;
  final int finished;
  final int wordsRead;
  final int chaptersRead;
  final int currentlyReading;
  final int wipsFollowed;
  final int goalWords;

  /// One entry each month, in order.
  final List<MonthWords> months;
  final List<StatusCount> statuses;
  final List<String> fandoms;
  final List<DueUpdate> dueThisWeek;

  double get goalFraction {
    if (goalWords <= 0) {
      return 0;
    }
    return wordsRead / goalWords;
  }

  List<String> get monthLabels => const <String>[
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
}

List<String> _fandomNames(Work work) {
  return <String>[for (final Tag tag in work.fandoms) tag.name];
}

/// Works whose next chapter is expected within the next seven days, from the
/// same estimate the WIP Tracker uses.
List<DueUpdate> _dueThisWeek(List<Work> works, DateTime today) {
  final List<DueUpdate> out = <DueUpdate>[];
  for (final Work work in works) {
    if (work.readingStatus == ReadingStatus.unread ||
        work.readingStatus == ReadingStatus.dropped ||
        work.readingStatus == ReadingStatus.onHold ||
        !work.isWip) {
      continue;
    }
    final DateTime? last = work.lastUpdated;
    if (last == null) {
      continue;
    }
    final int posted = work.chaptersPosted ?? 1;
    final DateTime? first = work.dateStarted ?? work.createdAt;
    int gapDays = 7;
    if (first != null && posted > 1) {
      final int span = last.difference(first).inDays;
      if (span > 0) {
        gapDays = (span / (posted - 1)).round().clamp(2, 90);
      }
    }
    final DateTime expected = last.add(Duration(days: gapDays));
    final int days = expected
        .difference(DateTime(today.year, today.month, today.day))
        .inDays;
    if (days <= 7) {
      out.add(DueUpdate(work, expected, days < 0));
    }
  }
  out.sort((DueUpdate a, DueUpdate b) => a.expected.compareTo(b.expected));
  return out;
}
