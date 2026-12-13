/// The fics AO3 removed, the fics finished on this day in an earlier year, and
/// the fics I am reading now.
library;

import 'package:fic_tracker/core/main_screens/removed_and_days.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

Work fic(
  int id,
  String title, {
  bool gone = false,
  DateTime? hiddenAt,
  DateTime? finished,
  ReadingStatus status = ReadingStatus.unread,
  int? chapter,
  int? chapters,
  String? notes,
  DateTime? updated,
}) =>
    Work(
      id: id,
      ao3Id: 'r-$id',
      title: title,
      authors: const <Author>[Author(name: 'Made Up Author')],
      readingStatus: status,
      isDeletedOnAo3: gone,
      hiddenAt: hiddenAt,
      dateFinished: finished,
      currentChapter: chapter,
      chaptersTotal: chapters,
      notes: notes,
      updatedAt: updated,
      createdAt: DateTime(2025, 1, 1),
    );

void main() {
  group('the fics AO3 removed', () {
    test('only gone fics are listed, newest news first', () {
      final List<RemovedFic> list = RemovedFics.of(
        <Work>[
          fic(1, 'Here', status: ReadingStatus.read),
          fic(2, 'Gone Old', gone: true, hiddenAt: DateTime(2026, 1, 2)),
          fic(3, 'Gone New', gone: true, hiddenAt: DateTime(2026, 5, 9)),
          fic(4, 'Gone Unknown', gone: true),
        ],
        highlights: <int, int>{3: 4},
      );
      expect(list.map((RemovedFic f) => f.work.title),
          <String>['Gone New', 'Gone Old', 'Gone Unknown']);
      expect(list.first.highlights, 4);
      expect(list.first.removedAt, DateTime(2026, 5, 9));
    });

    test('a note and my place are said in plain words', () {
      final RemovedFic noted = RemovedFic(
        work: fic(1, 'One',
            gone: true, notes: 'My thought.', chapter: 3, chapters: 12),
      );
      expect(noted.hasNote, isTrue);
      expect(noted.place, 'Stopped at chapter 3 of 12');
      expect(RemovedFic(work: fic(2, 'Two', gone: true)).hasNote, isFalse);
      expect(RemovedFic(work: fic(3, 'Three', gone: true)).place, isEmpty);
    });
  });

  group('on this day', () {
    final DateTime today = DateTime(2026, 5, 9);

    test('a fic finished on this day in an earlier year is remembered', () {
      final List<DayMemory> found = onThisDay(
        <Work>[
          fic(1, 'One year', finished: DateTime(2025, 5, 9)),
          fic(2, 'Three years', finished: DateTime(2023, 5, 9)),
          fic(3, 'Another day', finished: DateTime(2025, 5, 8)),
          fic(4, 'This year', finished: DateTime(2026, 5, 9)),
          fic(5, 'No date'),
        ],
        today,
      );
      expect(found.map((DayMemory d) => d.work.title),
          <String>['One year', 'Three years']);
      expect(found.first.yearsAgo, 1);
      expect(found.first.whenLabel, 'Last year');
      expect(found.last.whenLabel, '3 years ago');
    });

    test('the list stays short when many fics share the day', () {
      final List<DayMemory> found = onThisDay(
        <Work>[
          for (int year = 2000; year < 2026; year++)
            fic(year, 'Year $year', finished: DateTime(year, 5, 9)),
        ],
        today,
        limit: 3,
      );
      expect(found.length, 3);
      expect(found.first.work.title, 'Year 2025');
    });
  });

  group('reading now', () {
    test('only reading fics, the one I touched last first', () {
      final List<Work> found = readingNow(<Work>[
        fic(1, 'Older',
            status: ReadingStatus.reading, updated: DateTime(2026, 1, 2)),
        fic(2, 'Newer',
            status: ReadingStatus.rereading, updated: DateTime(2026, 3, 4)),
        fic(3, 'Waiting',
            status: ReadingStatus.toBeRead, updated: DateTime(2026, 4, 5)),
      ]);
      expect(found.map((Work w) => w.title), <String>['Newer', 'Older']);
      expect(readingNow(<Work>[fic(1, 'One')]), isEmpty);
    });
  });
}
