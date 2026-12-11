/// How often a work in progress updates, when the next chapter is due, and
/// which days of the month carried an update.
///
/// AO3 gives one update date per work, so the interval is an estimate from the
/// first date I have and the number of chapters posted. The screen says it is
/// an estimate.
library;

import '../models/enums.dart';
import '../models/work.dart';

class WipInfo {
  const WipInfo({
    required this.work,
    required this.lastUpdate,
    required this.gapDays,
    required this.estimated,
    required this.nextExpected,
    required this.daysLate,
    required this.usualWeekday,
  });

  factory WipInfo.of(Work work, {required DateTime today}) {
    final DateTime? last = work.lastUpdated;
    final int posted = work.chaptersPosted ?? 1;
    final DateTime? first = work.dateStarted ?? work.createdAt;
    int gap = 7;
    bool estimated = true;
    if (first != null && posted > 1 && last != null) {
      final int span = last.difference(first).inDays;
      if (span > 0) {
        gap = (span / (posted - 1)).round().clamp(2, 120);
        estimated = false;
      }
    }
    final DateTime? expected = last?.add(Duration(days: gap));
    final int late = expected == null
        ? 0
        : DateTime(today.year, today.month, today.day)
            .difference(DateTime(expected.year, expected.month, expected.day))
            .inDays;
    return WipInfo(
      work: work,
      lastUpdate: last,
      gapDays: gap,
      estimated: estimated,
      nextExpected: expected,
      daysLate: late,
      usualWeekday: last?.weekday,
    );
  }

  final Work work;
  final DateTime? lastUpdate;
  final int gapDays;
  final bool estimated;
  final DateTime? nextExpected;

  /// Days past the expected date. Zero or less means not late.
  final int daysLate;

  /// 1 is Monday, as in DateTime.weekday.
  final int? usualWeekday;

  bool get overdue => daysLate > 0;

  String get weekdayLabel {
    const List<String> names = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final int? day = usualWeekday;
    if (day == null) {
      return 'Unknown day';
    }
    return 'Usually ${names[day - 1]}';
  }
}

/// Works I follow that are not finished: reading, re-reading, to be read with a
/// follow, and not dropped or on hold.
List<WipInfo> trackedWips(List<Work> works, {required DateTime today}) {
  final List<WipInfo> out = <WipInfo>[];
  for (final Work work in works) {
    if (!work.isWip) {
      continue;
    }
    if (work.readingStatus == ReadingStatus.dropped ||
        work.readingStatus == ReadingStatus.onHold ||
        work.readingStatus == ReadingStatus.read) {
      continue;
    }
    out.add(WipInfo.of(work, today: today));
  }
  out.sort((WipInfo a, WipInfo b) {
    if (a.overdue != b.overdue) {
      return a.overdue ? -1 : 1;
    }
    return (b.lastUpdate ?? DateTime(0)).compareTo(a.lastUpdate ?? DateTime(0));
  });
  return out;
}

/// Days in the month that have at least one update.
Set<int> updateDaysInMonth(List<Work> works, int year, int month) {
  final Set<int> days = <int>{};
  for (final Work work in works) {
    final DateTime? last = work.lastUpdated;
    if (last != null && last.year == year && last.month == month) {
      days.add(last.day);
    }
  }
  return days;
}
