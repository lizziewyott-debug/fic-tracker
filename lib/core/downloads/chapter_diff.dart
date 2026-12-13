/// What changed between the copy of a story I had and the new copy.
///
/// It compares chapter titles and words, chapter by chapter:
/// - a chapter with the same words is unchanged;
/// - a chapter with different words is changed, and its text is compared word
///   by word for the screen;
/// - a chapter only in the old copy was removed;
/// - a chapter only in the new copy was added.
///
/// The files themselves are never touched. The old copy stays where it was.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../reader/book.dart';

enum ChapterChangeKind { added, changed, removed }

class ChapterChange {
  const ChapterChange({
    required this.index,
    required this.kind,
    this.oldTitle,
    this.newTitle,
    this.oldText,
    this.newText,
  });

  /// The chapter number in the new copy, or in the old copy for a removal.
  final int index;
  final ChapterChangeKind kind;
  final String? oldTitle;
  final String? newTitle;
  final String? oldText;
  final String? newText;

  String get title => newTitle ?? oldTitle ?? 'Chapter ${index + 1}';
}

/// The fingerprint of one chapter: its title and its words.
String chapterFingerprint(BookChapter chapter) => sha256
    .convert(utf8.encode('${chapter.title}\u0000${chapter.text}'))
    .toString();

/// A piece of a word-by-word comparison.
enum DiffKind { same, added, removed }

class DiffPiece {
  const DiffPiece(this.kind, this.text);

  final DiffKind kind;
  final String text;
}

class ChapterDiffer {
  const ChapterDiffer({this.maxChapters = 2000, this.maxWords = 3000});

  final int maxChapters;
  final int maxWords;

  /// Every added, changed and removed chapter, in reading order.
  List<ChapterChange> compare(
    List<BookChapter> oldBook,
    List<BookChapter> newBook,
  ) {
    if (oldBook.length > maxChapters || newBook.length > maxChapters) {
      return _byIndex(oldBook, newBook);
    }
    final List<String> a = <String>[
      for (final BookChapter chapter in oldBook) chapterFingerprint(chapter),
    ];
    final List<String> b = <String>[
      for (final BookChapter chapter in newBook) chapterFingerprint(chapter),
    ];
    final List<List<int>> table = List<List<int>>.generate(
      a.length + 1,
      (int _) => List<int>.filled(b.length + 1, 0),
      growable: false,
    );
    for (int i = a.length - 1; i >= 0; i--) {
      for (int j = b.length - 1; j >= 0; j--) {
        table[i][j] = a[i] == b[j]
            ? table[i + 1][j + 1] + 1
            : (table[i + 1][j] >= table[i][j + 1]
                ? table[i + 1][j]
                : table[i][j + 1]);
      }
    }

    final List<ChapterChange> changes = <ChapterChange>[];
    int i = 0;
    int j = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        i++;
        j++;
        continue;
      }
      // Look ahead one step to spot an insertion or a removal.
      if (table[i + 1][j] >= table[i][j + 1]) {
        changes.add(ChapterChange(
          index: i,
          kind: ChapterChangeKind.removed,
          oldTitle: oldBook[i].title,
          oldText: oldBook[i].text,
        ));
        i++;
      } else {
        changes.add(ChapterChange(
          index: j,
          kind: ChapterChangeKind.added,
          newTitle: newBook[j].title,
          newText: newBook[j].text,
        ));
        j++;
      }
    }
    while (i < a.length) {
      changes.add(ChapterChange(
        index: i,
        kind: ChapterChangeKind.removed,
        oldTitle: oldBook[i].title,
        oldText: oldBook[i].text,
      ));
      i++;
    }
    while (j < b.length) {
      changes.add(ChapterChange(
        index: j,
        kind: ChapterChangeKind.added,
        newTitle: newBook[j].title,
        newText: newBook[j].text,
      ));
      j++;
    }

    // A chapter that sits at the same place but has new words is changed, not
    // removed and added. That is easier to read.
    final List<ChapterChange> merged = <ChapterChange>[];
    for (final ChapterChange change in changes) {
      final ChapterChange? last = merged.isEmpty ? null : merged.last;
      if (last != null &&
          last.kind == ChapterChangeKind.removed &&
          change.kind == ChapterChangeKind.added &&
          last.index == change.index) {
        merged[merged.length - 1] = ChapterChange(
          index: change.index,
          kind: ChapterChangeKind.changed,
          oldTitle: last.oldTitle,
          newTitle: change.newTitle,
          oldText: last.oldText,
          newText: change.newText,
        );
      } else {
        merged.add(change);
      }
    }
    return merged;
  }

  /// The simple comparison, for a book with too many chapters to line up.
  List<ChapterChange> _byIndex(
    List<BookChapter> oldBook,
    List<BookChapter> newBook,
  ) {
    final List<ChapterChange> changes = <ChapterChange>[];
    final int most =
        oldBook.length > newBook.length ? oldBook.length : newBook.length;
    for (int index = 0; index < most; index++) {
      final bool hasOld = index < oldBook.length;
      final bool hasNew = index < newBook.length;
      if (hasOld && !hasNew) {
        changes.add(ChapterChange(
          index: index,
          kind: ChapterChangeKind.removed,
          oldTitle: oldBook[index].title,
          oldText: oldBook[index].text,
        ));
      } else if (!hasOld && hasNew) {
        changes.add(ChapterChange(
          index: index,
          kind: ChapterChangeKind.added,
          newTitle: newBook[index].title,
          newText: newBook[index].text,
        ));
      } else if (chapterFingerprint(oldBook[index]) !=
          chapterFingerprint(newBook[index])) {
        changes.add(ChapterChange(
          index: index,
          kind: ChapterChangeKind.changed,
          oldTitle: oldBook[index].title,
          newTitle: newBook[index].title,
          oldText: oldBook[index].text,
          newText: newBook[index].text,
        ));
      }
    }
    return changes;
  }
}

/// A word-by-word comparison of one changed chapter.
///
/// A very long chapter is not lined up word by word: the whole old text and the
/// whole new text are returned, so the screen still shows what changed.
List<DiffPiece> wordDiff(
  String before,
  String after, {
  int maxWords = 3000,
}) {
  final List<String> a = _words(before);
  final List<String> b = _words(after);
  if (a.isEmpty && b.isEmpty) {
    return const <DiffPiece>[];
  }
  if (a.length > maxWords || b.length > maxWords) {
    return <DiffPiece>[
      DiffPiece(DiffKind.removed, before),
      DiffPiece(DiffKind.added, after),
    ];
  }
  final List<List<int>> table = List<List<int>>.generate(
    a.length + 1,
    (int _) => List<int>.filled(b.length + 1, 0),
  );
  for (int i = a.length - 1; i >= 0; i--) {
    for (int j = b.length - 1; j >= 0; j--) {
      table[i][j] = a[i] == b[j]
          ? table[i + 1][j + 1] + 1
          : (table[i + 1][j] >= table[i][j + 1]
              ? table[i + 1][j]
              : table[i][j + 1]);
    }
  }
  final List<DiffPiece> pieces = <DiffPiece>[];
  void add(DiffKind kind, String word) {
    if (pieces.isNotEmpty && pieces.last.kind == kind) {
      pieces[pieces.length - 1] = DiffPiece(kind, '${pieces.last.text} $word');
    } else {
      pieces.add(DiffPiece(kind, word));
    }
  }

  int i = 0;
  int j = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) {
      add(DiffKind.same, a[i]);
      i++;
      j++;
    } else if (table[i + 1][j] >= table[i][j + 1]) {
      add(DiffKind.removed, a[i]);
      i++;
    } else {
      add(DiffKind.added, b[j]);
      j++;
    }
  }
  while (i < a.length) {
    add(DiffKind.removed, a[i]);
    i++;
  }
  while (j < b.length) {
    add(DiffKind.added, b[j]);
    j++;
  }
  return pieces;
}

List<String> _words(String text) =>
    text.trim().isEmpty ? const <String>[] : text.trim().split(RegExp(r'\s+'));
