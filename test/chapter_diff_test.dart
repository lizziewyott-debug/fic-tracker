/// Comparing the old copy of a downloaded fic with the new one.
library;

import 'package:fic_tracker/core/downloads/chapter_change_store.dart';
import 'package:fic_tracker/core/downloads/chapter_diff.dart';
import 'package:fic_tracker/core/reader/book.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

BookChapter chapter(String title, String text) => BookChapter(
      title: title,
      blocks: <BookBlock>[
        BookBlock(runs: <BookRun>[BookRun(text)]),
      ],
    );

void main() {
  test('the same book has no changes', () {
    final List<BookChapter> book = <BookChapter>[
      chapter('One', 'The lamp was lit.'),
      chapter('Two', 'Rain on the roof.'),
    ];
    final List<ChapterChange> changes =
        const ChapterDiffer().compare(book, book);
    expect(changes, isEmpty);
  });

  test('a changed chapter keeps its place and both texts', () {
    final List<BookChapter> oldBook = <BookChapter>[
      chapter('One', 'The lamp was lit.'),
      chapter('Two', 'Rain on the roof.'),
    ];
    final List<BookChapter> newBook = <BookChapter>[
      chapter('One', 'The lamp was lit.'),
      chapter('Two', 'Rain on the roof and the window.'),
    ];
    final List<ChapterChange> changes =
        const ChapterDiffer().compare(oldBook, newBook);

    expect(changes.length, 1);
    expect(changes.first.kind, ChapterChangeKind.changed);
    expect(changes.first.index, 1);
    expect(changes.first.oldTitle, 'Two');
    expect(changes.first.oldText, 'Rain on the roof.');
    expect(changes.first.newText, contains('window'));
  });

  test('an inserted chapter is added and the rest still line up', () {
    final List<BookChapter> oldBook = <BookChapter>[
      chapter('One', 'First words.'),
      chapter('Two', 'Second words.'),
    ];
    final List<BookChapter> newBook = <BookChapter>[
      chapter('One', 'First words.'),
      chapter('One and a half', 'A new middle.'),
      chapter('Two', 'Second words.'),
    ];
    final List<ChapterChange> changes =
        const ChapterDiffer().compare(oldBook, newBook);

    expect(changes.length, 1);
    expect(changes.first.kind, ChapterChangeKind.added);
    expect(changes.first.newTitle, 'One and a half');
    expect(changes.first.newText, 'A new middle.');
  });

  test('a removed chapter is named with its old number and text', () {
    final List<BookChapter> oldBook = <BookChapter>[
      chapter('One', 'First words.'),
      chapter('Two', 'Second words.'),
      chapter('Three', 'Third words.'),
    ];
    final List<BookChapter> newBook = <BookChapter>[
      chapter('One', 'First words.'),
      chapter('Three', 'Third words.'),
    ];
    final List<ChapterChange> changes =
        const ChapterDiffer().compare(oldBook, newBook);

    expect(changes.length, 1);
    expect(changes.first.kind, ChapterChangeKind.removed);
    expect(changes.first.oldTitle, 'Two');
    expect(changes.first.oldText, 'Second words.');
  });

  test('a word diff marks what left and what arrived', () {
    final List<DiffPiece> pieces = wordDiff(
      'The lamp was very bright.',
      'The lamp was dim.',
    );
    final String removed = pieces
        .where((DiffPiece p) => p.kind == DiffKind.removed)
        .map((DiffPiece p) => p.text)
        .join(' ');
    final String added = pieces
        .where((DiffPiece p) => p.kind == DiffKind.added)
        .map((DiffPiece p) => p.text)
        .join(' ');
    expect(removed, contains('very bright'));
    expect(added, contains('dim'));
    expect(
      pieces.map((DiffPiece p) => p.text).join(' '),
      contains('The lamp was'),
      reason: 'the words that did not change are kept in the same order',
    );
  });

  test('the comparison is kept on the device and can be cleared', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final int id = await library.workDao
        .insert(SampleData.generate(1, randomSeed: 74).first);
    final ChapterChangeStore store =
        ChapterChangeStore.fromAppDatabase(library.database);

    await store.replace(id, <ChapterChange>[
      const ChapterChange(
        index: 1,
        kind: ChapterChangeKind.changed,
        oldTitle: 'Two',
        newTitle: 'Two',
        oldText: 'old words',
        newText: 'new words',
      ),
      const ChapterChange(
        index: 2,
        kind: ChapterChangeKind.removed,
        oldTitle: 'Three',
        oldText: 'gone words',
      ),
    ]);
    expect(await store.countFor(id), 2);

    final List<ChapterChange> saved = await store.changesOf(id);
    expect(saved.length, 2);
    expect(saved.first.kind, ChapterChangeKind.changed);
    expect(saved.first.oldText, 'old words');
    expect(saved.last.kind, ChapterChangeKind.removed);
    expect(saved.last.oldText, 'gone words');

    await store.replace(id, <ChapterChange>[
      const ChapterChange(
          index: 0, kind: ChapterChangeKind.added, newText: 'a'),
    ]);
    expect(await store.countFor(id), 1,
        reason: 'a newer comparison replaces it');

    await store.clear(id);
    expect(await store.countFor(id), 0);
  });
}
