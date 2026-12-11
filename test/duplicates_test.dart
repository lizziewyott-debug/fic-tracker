import 'package:fic_tracker/core/maintenance/duplicate_finder.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

Work _work({
  required int id,
  String title = 'A story',
  String? ao3Id,
  String? url,
  List<String> authors = const <String>['one author'],
  String? notes,
  int? chapter,
  ReadingStatus status = ReadingStatus.unread,
  DateTime? updatedAt,
}) {
  return Work(
    id: id,
    title: title,
    ao3Id: ao3Id,
    workUrl: url,
    notes: notes,
    currentChapter: chapter,
    readingStatus: status,
    updatedAt: updatedAt,
    authors: <Author>[
      for (final String name in authors) Author(name: name),
    ],
  );
}

void main() {
  group('finding copies', () {
    test('the same AO3 id is a copy', () {
      final List<DuplicateGroup> groups = findDuplicates(<Work>[
        _work(id: 1, ao3Id: '123', title: 'A'),
        _work(id: 2, ao3Id: '123', title: 'A (copy)'),
        _work(id: 3, ao3Id: '456', title: 'B'),
      ]);
      expect(groups.length, 1);
      expect(groups.single.reason, DuplicateReason.sameAo3Id);
      expect(groups.single.works.length, 2);
    });

    test('the same link is a copy', () {
      final List<DuplicateGroup> groups = findDuplicates(<Work>[
        _work(id: 1, url: 'https://archiveofourown.org/works/9'),
        _work(id: 2, url: 'https://archiveofourown.org/works/9/'),
      ]);
      expect(groups.single.reason, DuplicateReason.sameUrl);
    });

    test('the same title with one shared author is a copy', () {
      final List<DuplicateGroup> groups = findDuplicates(<Work>[
        _work(id: 1, title: 'The Long Road', authors: <String>['Ann', 'Bo']),
        _work(id: 2, title: 'the long road!', authors: <String>['Cy', 'Ann']),
      ]);
      expect(groups.single.reason, DuplicateReason.sameTitleAndAuthor);
    });

    test('the same title with no author in common is not a copy', () {
      expect(
        findDuplicates(<Work>[
          _work(id: 1, title: 'Home', authors: <String>['Ann']),
          _work(id: 2, title: 'Home', authors: <String>['Bo']),
        ]),
        isEmpty,
      );
    });

    test('one work lands in one group only', () {
      final List<DuplicateGroup> groups = findDuplicates(<Work>[
        _work(id: 1, title: 'X', ao3Id: '1', authors: <String>['Ann']),
        _work(id: 2, title: 'X', ao3Id: '1', authors: <String>['Ann']),
      ]);
      expect(groups.length, 1);
      expect(groups.single.works.length, 2);
    });
  });

  group('merging details', () {
    test('no note line is lost, and a repeated block is kept once', () {
      final String notes = mergeNotes(<Work>[
        _work(id: 1, notes: 'Loved the ending.\n\nRead at night.'),
        _work(id: 2, notes: 'read at night.\n\nAsk for more.'),
        _work(id: 3),
      ]);
      expect(notes, contains('Loved the ending.'));
      expect(notes, contains('Read at night.'));
      expect(notes, contains('Ask for more.'));
      expect('night'.allMatches(notes.toLowerCase()).length, 1);
    });

    test('the newest reading place wins', () {
      final Work old = _work(
        id: 1,
        chapter: 2,
        status: ReadingStatus.reading,
        updatedAt: DateTime(2026, 1, 1),
      );
      final Work fresh = _work(
        id: 2,
        chapter: 7,
        status: ReadingStatus.reading,
        updatedAt: DateTime(2026, 6, 1),
      );
      expect(newestReadingPlace(<Work>[old, fresh]).id, 2);
      expect(newestReadingPlace(<Work>[fresh, old]).id, 2);
    });

    test('a copy that was never opened does not beat a started one', () {
      final Work started = _work(
        id: 1,
        chapter: 3,
        status: ReadingStatus.reading,
        updatedAt: DateTime(2026, 1, 1),
      );
      final Work untouched = _work(
        id: 2,
        updatedAt: DateTime(2026, 9, 1),
      );
      expect(newestReadingPlace(<Work>[untouched, started]).id, 1);
    });

    test('the kept work gets every note and the newest chapter', () {
      final Work keep = _work(
        id: 1,
        notes: 'Mine.',
        chapter: 1,
        updatedAt: DateTime(2026, 1, 1),
      );
      final Work other = _work(
        id: 2,
        notes: 'Theirs.',
        chapter: 9,
        updatedAt: DateTime(2026, 5, 1),
        status: ReadingStatus.reading,
      );
      final Work merged = mergeWorkDetails(<Work>[keep, other], keep: keep);
      expect(merged.notes, allOf(contains('Mine.'), contains('Theirs.')));
      expect(merged.currentChapter, 9);
      expect(merged.readingStatus, ReadingStatus.reading);
      expect(merged.id, 1, reason: 'the row I keep is the row I keep');
    });

    test('collections are joined without repeats', () {
      final Work a = _work(id: 1).copyWith(bookmarkCollections: 'Cozy, Long');
      final Work b = _work(id: 2).copyWith(bookmarkCollections: 'cozy, Sad');
      final Work merged = mergeWorkDetails(<Work>[a, b], keep: a);
      expect(merged.bookmarkCollections, 'Cozy, Long, Sad');
    });
  });
}
