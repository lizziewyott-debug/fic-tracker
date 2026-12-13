/// Two lists the Dashboard shows: the fics AO3 no longer shows, and the fics I
/// finished on this day in an earlier year.
///
/// Nothing is deleted here. A fic AO3 removed stays in my library with its
/// notes, highlights, reading place and saved file. The maths lives in this
/// file so a test can check it without a screen.
library;

import '../models/enums.dart';
import '../models/work.dart';
import 'dashboard_stats.dart';

/// One fic AO3 no longer shows.
class RemovedFic {
  const RemovedFic({
    required this.work,
    this.removedAt,
    this.highlights = 0,
  });

  final Work work;

  /// When the app last found the fic gone from AO3.
  final DateTime? removedAt;

  /// How many highlights and quotes I saved in it.
  final int highlights;

  /// True when I wrote a note on the fic itself.
  bool get hasNote => (work.notes ?? '').trim().isNotEmpty;

  /// My place, as "chapter 3 of 12" or an empty string.
  String get place {
    final int? at = work.currentChapter;
    if (at == null || at <= 0) {
      return '';
    }
    final int? total = work.chaptersTotal;
    return total == null || total <= 0
        ? 'Stopped at chapter $at'
        : 'Stopped at chapter $at of $total';
  }
}

/// The fics AO3 removed, newest news first.
class RemovedFics {
  const RemovedFics._();

  /// Reads the list from my library. [highlights] is the number of saved
  /// highlights per work id, when the caller knows it.
  static List<RemovedFic> of(
    List<Work> works, {
    Map<int, int> highlights = const <int, int>{},
  }) {
    final List<RemovedFic> list = <RemovedFic>[
      for (final Work work in works)
        if (work.isDeletedOnAo3)
          RemovedFic(
            work: work,
            removedAt: work.hiddenAt,
            highlights: work.id == null ? 0 : (highlights[work.id] ?? 0),
          ),
    ];
    list.sort((RemovedFic a, RemovedFic b) {
      final DateTime? left = a.removedAt;
      final DateTime? right = b.removedAt;
      if (left != null && right != null) {
        final int byDate = right.compareTo(left);
        if (byDate != 0) {
          return byDate;
        }
      } else if (left != null) {
        return -1;
      } else if (right != null) {
        return 1;
      }
      return a.work.title.toLowerCase().compareTo(b.work.title.toLowerCase());
    });
    return list;
  }
}

/// A fic I finished on this day in an earlier year.
class DayMemory {
  const DayMemory({
    required this.work,
    required this.finished,
    required this.yearsAgo,
  });

  final Work work;
  final DateTime finished;
  final int yearsAgo;

  /// "Last year", "3 years ago".
  String get whenLabel => yearsAgo == 1 ? 'Last year' : '$yearsAgo years ago';
}

/// The fics I finished on the same month and day in an earlier year.
///
/// Today's fics are left out: this is about looking back. A work with no
/// finished date is left out too, so the list never guesses.
List<DayMemory> onThisDay(
  List<Work> works,
  DateTime today, {
  int limit = 10,
}) {
  final List<DayMemory> found = <DayMemory>[];
  for (final Work work in works) {
    final DateTime? when = finishedOn(work);
    if (when == null || when.year >= today.year) {
      continue;
    }
    if (when.month != today.month || when.day != today.day) {
      continue;
    }
    found.add(DayMemory(
      work: work,
      finished: when,
      yearsAgo: today.year - when.year,
    ));
  }
  found.sort((DayMemory a, DayMemory b) => b.finished.compareTo(a.finished));
  return found.take(limit).toList();
}

/// The fics I am reading now, the one I touched last first.
List<Work> readingNow(List<Work> works, {int limit = 5}) {
  final List<Work> found = <Work>[
    for (final Work work in works)
      if (work.readingStatus == ReadingStatus.reading ||
          work.readingStatus == ReadingStatus.rereading)
        work,
  ];
  found.sort((Work a, Work b) {
    final DateTime? left = a.updatedAt;
    final DateTime? right = b.updatedAt;
    if (left != null && right != null) {
      final int byDate = right.compareTo(left);
      if (byDate != 0) {
        return byDate;
      }
    } else if (left != null) {
      return -1;
    } else if (right != null) {
      return 1;
    }
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return found.take(limit).toList();
}
