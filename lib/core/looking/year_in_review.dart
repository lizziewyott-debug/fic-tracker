/// My year in numbers: what I finished, what I read most and what I loved.
///
/// The maths lives here so a test can check it without a screen. The screen
/// shows a block only when I have not hidden it.
library;

import '../models/tag.dart';
import '../models/work.dart';
import 'reread_store.dart';

/// The keys a hidden block uses.
class ReviewBlocks {
  static const String finished = 'finished';
  static const String words = 'words';
  static const String longest = 'longest';
  static const String fandoms = 'fandoms';
  static const String ships = 'ships';
  static const String authors = 'authors';
  static const String rereads = 'rereads';
  static const String month = 'month';

  static const List<String> all = <String>[
    finished,
    words,
    longest,
    fandoms,
    ships,
    authors,
    rereads,
    month,
  ];

  static String label(String key) {
    switch (key) {
      case finished:
        return 'Works finished';
      case words:
        return 'Words read';
      case longest:
        return 'Longest work';
      case fandoms:
        return 'Top fandoms';
      case ships:
        return 'Top ships';
      case authors:
        return 'Top authors';
      case rereads:
        return 'Rereads';
      case month:
        return 'Best month';
      default:
        return key;
    }
  }
}

class ReviewCount {
  const ReviewCount(this.name, this.count);

  final String name;
  final int count;
}

class YearReview {
  const YearReview({
    required this.year,
    required this.worksFinished,
    required this.wordsRead,
    required this.longestTitle,
    required this.longestWords,
    required this.fandoms,
    required this.ships,
    required this.authors,
    required this.rereads,
    required this.bestMonth,
    required this.daysRead,
    required this.hidden,
  });

  final int year;
  final int worksFinished;
  final int wordsRead;
  final String? longestTitle;
  final int longestWords;
  final List<ReviewCount> fandoms;
  final List<ReviewCount> ships;
  final List<ReviewCount> authors;
  final int rereads;
  final String? bestMonth;

  /// Days in the year with at least one start, finish or reread.
  final int daysRead;

  final Set<String> hidden;

  bool shows(String block) => !hidden.contains(block);

  bool get isEmpty => worksFinished == 0 && rereads == 0 && daysRead == 0;

  static const List<String> monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  /// Works finished in [year] are the base: words, fandoms, ships and authors
  /// all count those works once.
  static YearReview compute({
    required int year,
    required List<Work> works,
    List<Reread> rereads = const <Reread>[],
    Set<String> hidden = const <String>{},
  }) {
    final List<Work> finished = works
        .where((Work work) =>
            work.dateFinished != null && work.dateFinished!.year == year)
        .toList();

    int words = 0;
    Work? longest;
    final Map<String, int> fandomCounts = <String, int>{};
    final Map<String, int> shipCounts = <String, int>{};
    final Map<String, int> authorCounts = <String, int>{};
    final Map<int, int> monthCounts = <int, int>{};
    final Set<String> days = <String>{};

    for (final Work work in finished) {
      final int count = work.wordCount ?? 0;
      words += count;
      if (longest == null || count > (longest.wordCount ?? 0)) {
        longest = work;
      }
      for (final Tag tag in work.fandoms) {
        fandomCounts.update(tag.name, (int v) => v + 1, ifAbsent: () => 1);
      }
      for (final Tag tag in work.relationships) {
        shipCounts.update(tag.name, (int v) => v + 1, ifAbsent: () => 1);
      }
      for (final String author in work.authors.map((a) => a.name)) {
        if (author.trim().isEmpty) {
          continue;
        }
        authorCounts.update(author, (int v) => v + 1, ifAbsent: () => 1);
      }
      final DateTime at = work.dateFinished!;
      monthCounts.update(at.month, (int v) => v + 1, ifAbsent: () => 1);
      days.add(_key(at));
      if (work.dateStarted != null && work.dateStarted!.year == year) {
        days.add(_key(work.dateStarted!));
      }
    }

    int rereadCount = 0;
    for (final Reread reread in rereads) {
      final DateTime? at = reread.finishedAt ?? reread.startedAt;
      if (at == null || at.year != year) {
        continue;
      }
      rereadCount++;
      days.add(_key(at));
    }

    String? bestMonth;
    int bestMonthCount = 0;
    monthCounts.forEach((int month, int count) {
      if (count > bestMonthCount) {
        bestMonthCount = count;
        bestMonth = monthNames[month - 1];
      }
    });

    return YearReview(
      year: year,
      worksFinished:
          hidden.contains(ReviewBlocks.finished) ? 0 : finished.length,
      wordsRead: hidden.contains(ReviewBlocks.words) ? 0 : words,
      longestTitle:
          hidden.contains(ReviewBlocks.longest) ? null : longest?.title,
      longestWords:
          hidden.contains(ReviewBlocks.longest) ? 0 : (longest?.wordCount ?? 0),
      fandoms: hidden.contains(ReviewBlocks.fandoms)
          ? const <ReviewCount>[]
          : _top(fandomCounts),
      ships: hidden.contains(ReviewBlocks.ships)
          ? const <ReviewCount>[]
          : _top(shipCounts),
      authors: hidden.contains(ReviewBlocks.authors)
          ? const <ReviewCount>[]
          : _top(authorCounts),
      rereads: hidden.contains(ReviewBlocks.rereads) ? 0 : rereadCount,
      bestMonth: hidden.contains(ReviewBlocks.month) ? null : bestMonth,
      daysRead: days.length,
      hidden: hidden,
    );
  }

  /// The names seen most, at most five, with ties in plain name order.
  static List<ReviewCount> _top(Map<String, int> counts, {int take = 5}) {
    final List<MapEntry<String, int>> list = counts.entries.toList()
      ..sort((MapEntry<String, int> a, MapEntry<String, int> b) {
        final int byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return list
        .take(take)
        .map((MapEntry<String, int> e) => ReviewCount(e.key, e.value))
        .toList();
  }

  static String _key(DateTime day) {
    final String month = day.month.toString().padLeft(2, '0');
    final String date = day.day.toString().padLeft(2, '0');
    return '${day.year}-$month-$date';
  }
}
