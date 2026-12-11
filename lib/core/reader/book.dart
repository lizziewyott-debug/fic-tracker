/// A story as the reader shows it.
///
/// Every format the reader opens becomes this shape: chapters of paragraphs of
/// runs. Nothing here keeps markup, so no script, image or style from a file can
/// ever run or load. The original file is never changed: it is only read.
library;

import '../models/enums.dart';

/// What a paragraph is for. The reader styles each one.
enum BookBlockStyle {
  heading1,
  heading2,
  body,
  quote,
  listItem,
  divider,
  preformatted,
}

/// A piece of one paragraph with its own look, so italics and bold survive.
class BookRun {
  const BookRun(this.text, {this.italic = false, this.bold = false});

  final String text;
  final bool italic;
  final bool bold;

  @override
  String toString() => text;
}

/// One paragraph.
class BookBlock {
  const BookBlock({
    required this.runs,
    this.style = BookBlockStyle.body,
  });

  final List<BookRun> runs;
  final BookBlockStyle style;

  String get text => runs.map((BookRun run) => run.text).join();

  bool get isEmpty => text.trim().isEmpty;

  int get wordCount => text
      .trim()
      .split(RegExp(r'\s+'))
      .where((String word) => word.isNotEmpty)
      .length;

  @override
  String toString() => text;
}

/// One chapter.
class BookChapter {
  BookChapter({
    required this.title,
    required this.blocks,
    this.sourceName,
  });

  final String title;
  final List<BookBlock> blocks;

  /// The file inside the book this chapter came from, for messages.
  final String? sourceName;

  String get text => blocks.map((BookBlock block) => block.text).join('\n\n');

  int get wordCount =>
      blocks.fold<int>(0, (int sum, BookBlock block) => sum + block.wordCount);

  bool get isEmpty => blocks.every((BookBlock block) => block.isEmpty);
}

/// One place in the story, for search results and for jumps.
class BookPlace {
  const BookPlace({
    required this.chapterIndex,
    required this.paragraphIndex,
  });

  final int chapterIndex;
  final int paragraphIndex;

  @override
  bool operator ==(Object other) =>
      other is BookPlace &&
      other.chapterIndex == chapterIndex &&
      other.paragraphIndex == paragraphIndex;

  @override
  int get hashCode => Object.hash(chapterIndex, paragraphIndex);

  @override
  String toString() => 'BookPlace($chapterIndex, $paragraphIndex)';
}

/// One search hit inside a chapter.
class BookSearchHit {
  const BookSearchHit({
    required this.place,
    required this.start,
    required this.end,
    required this.snippet,
    required this.chapterTitle,
  });

  final BookPlace place;

  /// Where the match sits inside the paragraph.
  final int start;
  final int end;

  /// A short piece of text around the match, for the results list.
  final String snippet;

  final String chapterTitle;
}

/// A story, ready to read.
class BookDocument {
  const BookDocument({
    required this.title,
    required this.chapters,
    required this.format,
    this.author,
    this.filePath,
    this.note,
  });

  final String title;
  final List<BookChapter> chapters;
  final DownloadFormat format;
  final String? author;
  final String? filePath;

  /// A plain note about this file, for example "PDF: text only".
  final String? note;

  bool get isEmpty =>
      chapters.isEmpty || chapters.every((BookChapter c) => c.isEmpty);

  int get wordCount =>
      chapters.fold<int>(0, (int sum, BookChapter c) => sum + c.wordCount);

  int get readingMinutes {
    final int words = wordCount;
    if (words <= 0) {
      return 0;
    }
    // 230 words a minute is a usual reading speed for fiction.
    return (words / 230).ceil();
  }

  /// Finds every place a word or phrase appears.
  ///
  /// The search ignores capitals, and a phrase may run across a line break.
  List<BookSearchHit> search(String query, {int limit = 300}) {
    final String needle = query.trim().toLowerCase();
    if (needle.isEmpty) {
      return const <BookSearchHit>[];
    }
    final List<BookSearchHit> hits = <BookSearchHit>[];
    for (int c = 0; c < chapters.length; c++) {
      final BookChapter chapter = chapters[c];
      for (int p = 0; p < chapter.blocks.length; p++) {
        final String text = chapter.blocks[p].text;
        final String lower = text.toLowerCase();
        int from = 0;
        while (true) {
          final int at = lower.indexOf(needle, from);
          if (at < 0) {
            break;
          }
          hits.add(BookSearchHit(
            place: BookPlace(chapterIndex: c, paragraphIndex: p),
            start: at,
            end: at + needle.length,
            snippet: _snippet(text, at, at + needle.length),
            chapterTitle: chapter.title,
          ));
          if (hits.length >= limit) {
            return hits;
          }
          from = at + needle.length;
        }
      }
    }
    return hits;
  }

  /// The first place a piece of text appears, for jumping to a quote.
  ///
  /// [nearChapter] is looked at first, so a phrase that appears many times is
  /// found in the chapter I am reading rather than at the start of the story.
  BookPlace? find(String text, {int? nearChapter}) {
    final String needle = _squash(text);
    if (needle.isEmpty) {
      return null;
    }
    final List<int> order = <int>[
      if (nearChapter != null &&
          nearChapter >= 0 &&
          nearChapter < chapters.length)
        nearChapter,
      for (int c = 0; c < chapters.length; c++)
        if (c != nearChapter) c,
    ];
    for (final int c in order) {
      final List<BookBlock> blocks = chapters[c].blocks;
      for (int p = 0; p < blocks.length; p++) {
        if (_squash(blocks[p].text).contains(needle)) {
          return BookPlace(chapterIndex: c, paragraphIndex: p);
        }
      }
    }
    return null;
  }

  static String _squash(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _snippet(String text, int start, int end) {
    final int from = start - 40 < 0 ? 0 : start - 40;
    final int to = end + 40 > text.length ? text.length : end + 40;
    final String before = text.substring(from, start);
    final String match = text.substring(start, end);
    final String after = text.substring(end, to);
    return '${from > 0 ? '…' : ''}$before[$match]$after${to < text.length ? '…' : ''}';
  }
}

/// A file the reader cannot open, with a reason I can act on.
class BookOpenException implements Exception {
  const BookOpenException(this.message, {this.suggestion});

  /// What went wrong, in plain words.
  final String message;

  /// What I can try instead, for example another format.
  final String? suggestion;

  @override
  String toString() => 'BookOpenException: $message';
}
