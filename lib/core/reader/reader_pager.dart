/// Splits a story into pages for "Turn pages" mode.
///
/// One page holds about a screenful of words, and a page always ends between
/// paragraphs, so a sentence is never cut in half. The same split runs every
/// time, so my place and my marks stay on the same page.
library;

import 'book.dart';

/// One page of the story.
class ReaderPage {
  const ReaderPage({
    required this.chapterIndex,
    required this.blocks,
    required this.startParagraph,
    required this.chapterTitle,
    required this.pageInChapter,
    required this.pagesInChapter,
  });

  final int chapterIndex;
  final List<BookBlock> blocks;

  /// The paragraph this page starts at, used to keep my place.
  final int startParagraph;

  final String chapterTitle;
  final int pageInChapter;
  final int pagesInChapter;

  int get wordCount =>
      blocks.fold<int>(0, (int sum, BookBlock block) => sum + block.wordCount);
}

class ReaderPager {
  const ReaderPager({this.wordsPerPage = 420});

  /// About how many words fit on one page at a usual size.
  final int wordsPerPage;

  /// Every page of the story, in reading order.
  List<ReaderPage> pages(BookDocument book) {
    final List<ReaderPage> pages = <ReaderPage>[];
    for (int chapterIndex = 0;
        chapterIndex < book.chapters.length;
        chapterIndex++) {
      final BookChapter chapter = book.chapters[chapterIndex];
      final List<List<BookBlock>> chunks = <List<BookBlock>>[];
      List<BookBlock> current = <BookBlock>[];
      List<int> starts = <int>[];
      int words = 0;
      int start = 0;
      for (int i = 0; i < chapter.blocks.length; i++) {
        final BookBlock block = chapter.blocks[i];
        if (current.isEmpty) {
          start = i;
        }
        current.add(block);
        words += block.wordCount;
        if (words >= wordsPerPage) {
          chunks.add(current);
          starts.add(start);
          current = <BookBlock>[];
          words = 0;
        }
      }
      if (current.isNotEmpty) {
        chunks.add(current);
        starts.add(start);
      }
      if (chunks.isEmpty) {
        chunks.add(const <BookBlock>[]);
        starts.add(0);
      }
      for (int i = 0; i < chunks.length; i++) {
        pages.add(ReaderPage(
          chapterIndex: chapterIndex,
          blocks: chunks[i],
          startParagraph: starts[i],
          chapterTitle: chapter.title,
          pageInChapter: i + 1,
          pagesInChapter: chunks.length,
        ));
      }
    }
    return pages;
  }

  /// The page that holds a place in the story.
  static int pageForPlace(
      List<ReaderPage> pages, int chapterIndex, int paragraph) {
    if (pages.isEmpty) {
      return 0;
    }
    int best = 0;
    for (int i = 0; i < pages.length; i++) {
      final ReaderPage page = pages[i];
      if (page.chapterIndex < chapterIndex) {
        best = i;
        continue;
      }
      if (page.chapterIndex > chapterIndex) {
        break;
      }
      best = i;
      if (page.startParagraph <= paragraph) {
        // Keep looking: a later page in the same chapter may still start before
        // the paragraph.
        continue;
      }
      break;
    }
    return best;
  }

  /// The chapter a page belongs to.
  static int chapterOf(List<ReaderPage> pages, int page) {
    if (page < 0 || page >= pages.length) {
      return 0;
    }
    return pages[page].chapterIndex;
  }
}
