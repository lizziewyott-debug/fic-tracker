/// Reading streaks and small badges, made from the reading calendar.
///
/// A streak counts one day at a time. I can turn all of it off in the badges
/// screen; when it is off the screen shows a line and no figures.
library;

/// How many days in a row I read, and the longest run.
class StreakInfo {
  const StreakInfo({required this.current, required this.longest});

  final int current;
  final int longest;

  static const StreakInfo none = StreakInfo(current: 0, longest: 0);

  /// [days] holds the day keys that have reading, for example '2026-12-11'.
  /// [today] is only needed by a test.
  static StreakInfo fromDays(Iterable<String> days, {DateTime? today}) {
    final Set<String> keys = days.toSet();
    if (keys.isEmpty) {
      return none;
    }
    final List<DateTime> dates = <DateTime>[];
    for (final String key in keys) {
      final DateTime? date = DateTime.tryParse(key);
      if (date != null) {
        dates.add(DateTime(date.year, date.month, date.day));
      }
    }
    if (dates.isEmpty) {
      return none;
    }
    dates.sort();

    int longest = 1;
    int run = 1;
    for (int i = 1; i < dates.length; i++) {
      final int gap = dates[i].difference(dates[i - 1]).inDays;
      run = gap == 1 ? run + 1 : 1;
      if (run > longest) {
        longest = run;
      }
    }

    // The current streak counts back from today. A day with no reading yet
    // today does not break it: yesterday can still carry the streak.
    final DateTime now = today ?? DateTime.now();
    final DateTime startOfToday = DateTime(now.year, now.month, now.day);
    int current = 0;
    DateTime cursor = startOfToday;
    if (!keys.contains(_key(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!keys.contains(_key(cursor))) {
        return StreakInfo(current: 0, longest: longest);
      }
    }
    while (keys.contains(_key(cursor))) {
      current++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return StreakInfo(current: current, longest: longest);
  }

  static String _key(DateTime day) {
    final String month = day.month.toString().padLeft(2, '0');
    final String date = day.day.toString().padLeft(2, '0');
    return '${day.year}-$month-$date';
  }
}

class BadgeInfo {
  const BadgeInfo({
    required this.name,
    required this.detail,
    required this.earned,
  });

  final String name;
  final String detail;
  final bool earned;
}

class Badges {
  /// The whole list, earned or not, so a badge I have not reached yet is
  /// still visible as a goal.
  static List<BadgeInfo> compute({
    required int worksFinished,
    required int wordsInBestMonth,
    required int rereads,
    required int longestStreak,
  }) {
    return <BadgeInfo>[
      BadgeInfo(
        name: 'First finished work',
        detail: 'Finish one work.',
        earned: worksFinished >= 1,
      ),
      BadgeInfo(
        name: 'Ten finished',
        detail: 'Finish ten works.',
        earned: worksFinished >= 10,
      ),
      BadgeInfo(
        name: 'One hundred finished',
        detail: 'Finish one hundred works.',
        earned: worksFinished >= 100,
      ),
      BadgeInfo(
        name: '10,000 words in a month',
        detail: 'Finish works worth 10,000 words or more in one month.',
        earned: wordsInBestMonth >= 10000,
      ),
      BadgeInfo(
        name: 'A reread',
        detail: 'Read a work again and note it.',
        earned: rereads >= 1,
      ),
      BadgeInfo(
        name: 'Seven days in a row',
        detail: 'Read on seven days without a gap.',
        earned: longestStreak >= 7,
      ),
    ];
  }
}
