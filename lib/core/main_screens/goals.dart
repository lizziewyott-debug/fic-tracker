/// My yearly reading goal and how far ahead or behind I am.
library;

import '../db/dao/settings_dao.dart';
import '../models/work.dart';
import 'dashboard_stats.dart';

class GoalsStore {
  GoalsStore(this._settings);

  final SettingsDao _settings;

  /// The master prompt's default.
  static const int defaultYearWords = 1200000;
  static const String yearWordsKey = 'goals.year_words';

  Future<int> yearWords() async {
    final String? raw = await _settings.read(yearWordsKey);
    final int? value = int.tryParse(raw ?? '');
    if (value == null || value <= 0) {
      return defaultYearWords;
    }
    return value;
  }

  Future<void> setYearWords(int words) async {
    await _settings.write(
        yearWordsKey, (words < 1000 ? 1000 : words).toString());
  }
}

class MonthlyWords {
  const MonthlyWords(this.month, this.words);

  final int month;
  final int words;
}

class GoalProgress {
  const GoalProgress({
    required this.year,
    required this.goalWords,
    required this.wordsRead,
    required this.months,
    required this.expectedByNow,
    required this.daysLeft,
  });

  factory GoalProgress.of(
    List<Work> works, {
    required int year,
    required int goalWords,
    required DateTime today,
  }) {
    final Map<int, int> byMonth = <int, int>{};
    int total = 0;
    for (final Work work in works) {
      final DateTime? when = finishedOn(work);
      if (when == null || when.year != year) {
        continue;
      }
      final int words = work.wordCount ?? 0;
      total += words;
      byMonth.update(when.month, (int n) => n + words, ifAbsent: () => words);
    }
    final int daysInYear =
        DateTime(year, 12, 31).difference(DateTime(year, 1, 1)).inDays + 1;
    final int dayOfYear = today.year == year
        ? today.difference(DateTime(year, 1, 1)).inDays + 1
        : (today.isBefore(DateTime(year, 1, 1)) ? 0 : daysInYear);
    final double share = dayOfYear / daysInYear;
    return GoalProgress(
      year: year,
      goalWords: goalWords,
      wordsRead: total,
      months: <MonthlyWords>[
        for (int m = 1; m <= 12; m++) MonthlyWords(m, byMonth[m] ?? 0),
      ],
      expectedByNow: (goalWords * share).round(),
      daysLeft: daysInYear - dayOfYear,
    );
  }

  final int year;
  final int goalWords;
  final int wordsRead;
  final List<MonthlyWords> months;

  /// The figure I should be near on today's date to stay on plan.
  final int expectedByNow;
  final int daysLeft;

  int get difference => wordsRead - expectedByNow;

  bool get ahead => difference >= 0;

  double get fraction {
    if (goalWords <= 0) {
      return 0;
    }
    return (wordsRead / goalWords).clamp(0, 1.5);
  }
}
