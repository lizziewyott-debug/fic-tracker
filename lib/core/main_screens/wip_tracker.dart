/// How often a work in progress updates, when the next chapter is due, and
/// which days of the month carried an update.
///
/// AO3 gives one update date per work, so the interval is an estimate from the
/// first date I have and the number of chapters posted. The screen says it is
/// an estimate.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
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

/// My own WIP Tracker choices for one work. These never change the work or its
/// AO3 status.
class WipMark {
  const WipMark({
    this.snoozedUntil,
    this.muted = false,
    this.possibleHiatus,
  });

  final DateTime? snoozedUntil;
  final bool muted;

  /// My own choice for "possibly on hiatus": true, false, or null to use the
  /// adjustable day limit.
  final bool? possibleHiatus;

  bool get isEmpty => snoozedUntil == null && !muted && possibleHiatus == null;

  WipMark copyWith({
    DateTime? snoozedUntil,
    bool clearSnooze = false,
    bool? muted,
    bool? possibleHiatus,
    bool clearPossibleHiatus = false,
  }) =>
      WipMark(
        snoozedUntil: clearSnooze ? null : (snoozedUntil ?? this.snoozedUntil),
        muted: muted ?? this.muted,
        possibleHiatus: clearPossibleHiatus
            ? null
            : (possibleHiatus ?? this.possibleHiatus),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (snoozedUntil != null)
          'snoozedUntil': snoozedUntil!.millisecondsSinceEpoch,
        if (muted) 'muted': true,
        if (possibleHiatus != null) 'possibleHiatus': possibleHiatus,
      };

  static WipMark fromJson(Object? value) {
    if (value is! Map) {
      return const WipMark();
    }
    final Object? until = value['snoozedUntil'];
    final Object? hiatus = value['possibleHiatus'];
    return WipMark(
      snoozedUntil: until is num
          ? DateTime.fromMillisecondsSinceEpoch(until.toInt())
          : null,
      muted: value['muted'] == true,
      possibleHiatus: hiatus is bool ? hiatus : null,
    );
  }
}

/// One WIP with its tracker mark worked out.
class WipDisplay {
  const WipDisplay({
    required this.info,
    required this.mark,
    required this.possiblyOnHiatus,
    required this.daysSinceUpdate,
  });

  final WipInfo info;
  final WipMark mark;
  final bool possiblyOnHiatus;
  final int? daysSinceUpdate;
}

class WipArrangement {
  const WipArrangement({
    required this.active,
    required this.snoozed,
    required this.muted,
  });

  final List<WipDisplay> active;
  final List<WipDisplay> snoozed;
  final List<WipDisplay> muted;
}

int? wipDaysSinceUpdate(WipInfo info, DateTime today) {
  final DateTime? last = info.lastUpdate;
  if (last == null) {
    return null;
  }
  final DateTime a = DateTime(last.year, last.month, last.day);
  final DateTime b = DateTime(today.year, today.month, today.day);
  return b.difference(a).inDays;
}

bool _isSnoozed(WipMark mark, DateTime today) {
  final DateTime? until = mark.snoozedUntil;
  if (until == null) {
    return false;
  }
  final DateTime untilDay = DateTime(until.year, until.month, until.day);
  final DateTime nowDay = DateTime(today.year, today.month, today.day);
  return !untilDay.isBefore(nowDay);
}

/// Splits tracked WIPs into active, snoozed and muted groups and works out
/// which active ones look like they may be on hiatus.
WipArrangement arrangeWips(
  List<WipInfo> wips,
  Map<int, WipMark> marks, {
  required DateTime today,
  required int hiatusDays,
}) {
  final List<WipDisplay> active = <WipDisplay>[];
  final List<WipDisplay> snoozed = <WipDisplay>[];
  final List<WipDisplay> muted = <WipDisplay>[];
  for (final WipInfo info in wips) {
    final int? id = info.work.id;
    final WipMark mark =
        id == null ? const WipMark() : (marks[id] ?? const WipMark());
    final int? days = wipDaysSinceUpdate(info, today);
    final bool possibly = mark.possibleHiatus ??
        (info.work.isWip &&
            days != null &&
            days >= hiatusDays &&
            !info.work.isComplete);
    final WipDisplay display = WipDisplay(
      info: info,
      mark: mark,
      possiblyOnHiatus: possibly,
      daysSinceUpdate: days,
    );
    if (mark.muted) {
      muted.add(display);
    } else if (_isSnoozed(mark, today)) {
      snoozed.add(display);
    } else {
      active.add(display);
    }
  }
  return WipArrangement(active: active, snoozed: snoozed, muted: muted);
}

const String kWipFlagsKey = 'wip.flags';
const String kWipHiatusDaysKey = 'wip.hiatusDays';
const int kDefaultWipHiatusDays = 60;
const int kMinWipHiatusDays = 7;
const int kMaxWipHiatusDays = 365;
const List<int> kWipHiatusDayChoices = <int>[14, 30, 45, 60, 90, 120, 180];

/// Reads and writes WIP marks and the adjustable hiatus day limit.
class WipMarkStore {
  WipMarkStore(this._settings);

  final SettingsDao _settings;

  Future<Map<int, WipMark>> loadAll() async {
    final String? raw = await _settings.read(kWipFlagsKey);
    if (raw == null || raw.trim().isEmpty) {
      return <int, WipMark>{};
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        final Map<int, WipMark> out = <int, WipMark>{};
        for (final MapEntry<Object?, Object?> entry in decoded.entries) {
          final int? id = int.tryParse('${entry.key}');
          if (id == null) {
            continue;
          }
          final WipMark mark = WipMark.fromJson(entry.value);
          if (!mark.isEmpty) {
            out[id] = mark;
          }
        }
        return out;
      }
    } on FormatException {
      // Ignore a damaged value.
    }
    return <int, WipMark>{};
  }

  Future<void> saveAll(Map<int, WipMark> marks) async {
    final Map<String, Object?> raw = <String, Object?>{
      for (final MapEntry<int, WipMark> entry in marks.entries)
        if (!entry.value.isEmpty) '${entry.key}': entry.value.toJson(),
    };
    await _settings.write(kWipFlagsKey, jsonEncode(raw));
  }

  Future<void> setMark(int workId, WipMark mark) async {
    final Map<int, WipMark> all = await loadAll();
    if (mark.isEmpty) {
      all.remove(workId);
    } else {
      all[workId] = mark;
    }
    await saveAll(all);
  }

  Future<int> loadHiatusDays() async {
    final String? raw = await _settings.read(kWipHiatusDaysKey);
    final int? value = int.tryParse((raw ?? '').trim());
    if (value == null) {
      return kDefaultWipHiatusDays;
    }
    return value.clamp(kMinWipHiatusDays, kMaxWipHiatusDays);
  }

  Future<void> saveHiatusDays(int days) => _settings.write(
      kWipHiatusDaysKey, '${days.clamp(kMinWipHiatusDays, kMaxWipHiatusDays)}');
}
