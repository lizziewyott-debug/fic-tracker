/// Tests for the reader: file reading, search, pages and remembered places.
///
/// Every story file is made up and built inside this test. Nothing real is read
/// and no request goes to AO3.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/downloads/download_models.dart';
import 'package:fic_tracker/core/downloads/download_paths.dart';
import 'package:fic_tracker/core/downloads/download_service.dart';
import 'package:fic_tracker/core/downloads/download_store.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reader/book.dart';
import 'package:fic_tracker/core/reader/book_opener.dart';
import 'package:fic_tracker/core/reader/reader_pager.dart';
import 'package:fic_tracker/core/reader/reader_settings.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_fixtures.dart';
import 'test_support.dart';

void main() {
  const BookOpener opener = BookOpener();

  group('opening files', () {
    test('an EPUB gives chapters, text and no script', () {
      final BookDocument book =
          opener.openBytes(buildEpub(), name: 'made-up.epub');
      expect(book.title, 'A Made Up Story');
      expect(book.author, 'Made Up Author');
      expect(book.chapters.length, 2);
      expect(book.chapters.first.title, 'Chapter One');
      expect(book.chapters.first.text, contains('lighthouse keeper'));
      // The script tag in the file is dropped whole.
      expect(book.chapters.first.text, isNot(contains('alert')));
      expect(book.chapters.first.text, isNot(contains('script')));
    });

    test('an HTML download is split at its headings', () {
      final BookDocument book =
          opener.openBytes(buildHtml(), name: 'made-up.html');
      expect(book.chapters.length, 2);
      expect(book.chapters[1].title, 'Second Part');
      expect(book.chapters[1].text, contains('Words about Second Part'));
    });

    test('a text file is split at its chapter headings', () {
      final BookDocument book =
          opener.openBytes(buildTxt(), name: 'made-up.txt');
      expect(
          book.chapters.any((BookChapter c) => c.title.contains('Chapter 1')),
          isTrue);
      expect(
          book.chapters.any((BookChapter c) => c.title.contains('Chapter 2')),
          isTrue);
      expect(book.wordCount, greaterThan(10));
    });

    test('a Word file gives its paragraphs', () {
      final BookDocument book =
          opener.openBytes(buildDocx(), name: 'made-up.docx');
      expect(book.chapters.length, 1);
      expect(book.chapters.first.text, contains('one street and two clocks'));
    });

    test('a PDF gives its text', () {
      final BookDocument book =
          opener.openBytes(buildPdf(), name: 'made-up.pdf');
      expect(book.chapters.length, 1);
      expect(book.chapters.first.text, contains('invented harbour town'));
      expect(book.note, isNotNull);
    });

    test('a MOBI file gives its text', () {
      final BookDocument book =
          opener.openBytes(buildMobi(), name: 'made-up.mobi');
      expect(book.chapters.length, 1);
      expect(book.chapters.first.text, contains('invented marsh'));
    });

    test('a damaged file says why it will not open', () {
      expect(
        () => opener.openBytes(Uint8List.fromList(<int>[1, 2, 3]),
            name: 'x.epub'),
        throwsA(isA<BookOpenException>()),
      );
      expect(
        () => opener.openBytes(buildPdf().sublist(0, 5), name: 'x.pdf'),
        throwsA(isA<BookOpenException>()),
      );
    });

    test('a file with a wrong name is still read by its first bytes', () {
      final BookDocument book =
          opener.openBytes(buildPdf(), name: 'no-extension');
      expect(book.format, DownloadFormat.pdf);
    });
  });

  group('finding words', () {
    test('search ignores capitals and finds every place', () {
      final BookDocument book = opener.openBytes(buildEpub(), name: 'x.epub');
      final List<BookSearchHit> hits = book.search('LIGHTHOUSE');
      expect(hits, isNotEmpty);
      expect(hits.first.chapterTitle, 'Chapter One');
      expect(hits.first.snippet, contains('['));
    });

    test('a place is found again by its words', () {
      final BookDocument book = opener.openBytes(buildEpub(), name: 'x.epub');
      final BookPlace? place = book.find('the kettle sang');
      expect(place, isNotNull);
      expect(place!.chapterIndex, 1);
    });
  });

  group('pages', () {
    test('a short story becomes a page per chapter', () {
      final BookDocument book = opener.openBytes(buildEpub(), name: 'x.epub');
      final List<ReaderPage> pages = const ReaderPager().pages(book);
      expect(pages.length, 2);
      expect(pages.first.chapterTitle, 'Chapter One');
      expect(pages.first.startParagraph, 0);
    });

    test('a long chapter is split into pages at paragraphs', () {
      final BookDocument book = BookDocument(
        title: 'Long',
        format: DownloadFormat.txt,
        chapters: <BookChapter>[
          BookChapter(
            title: 'One',
            blocks: <BookBlock>[
              for (int i = 0; i < 40; i++)
                BookBlock(runs: <BookRun>[BookRun('word ' * 50)]),
            ],
          ),
        ],
      );
      final List<ReaderPage> pages =
          const ReaderPager(wordsPerPage: 400).pages(book);
      expect(pages.length, greaterThan(1));
      expect(pages[1].startParagraph, greaterThan(0));
    });

    test('the page for a place is found', () {
      final BookDocument book = opener.openBytes(buildEpub(), name: 'x.epub');
      final List<ReaderPage> pages = const ReaderPager().pages(book);
      expect(ReaderPager.pageForPlace(pages, 1, 0), 1);
      expect(ReaderPager.pageForPlace(pages, 0, 0), 0);
    });
  });

  group('reader settings', () {
    test('my choices are kept in one line of text', () {
      const ReaderSettings settings = ReaderSettings(
        font: ReaderFont.dyslexia,
        fontSize: 24,
        sepia: true,
        rulerOn: true,
        flow: ReaderFlow.pages,
        wordsPerMinute: 180,
      );
      final ReaderSettings back = ReaderSettings.decode(settings.encode());
      expect(back.font, ReaderFont.dyslexia);
      expect(back.fontSize, 24);
      expect(back.sepia, isTrue);
      expect(back.rulerOn, isTrue);
      expect(back.flow, ReaderFlow.pages);
      expect(back.wordsPerMinute, 180);
    });

    test('a wild number is kept in range', () {
      final ReaderSettings back = ReaderSettings.decode('{"fontSize": 900}');
      expect(back.fontSize, 34);
    });

    test('damaged settings fall back to the usual look', () {
      expect(ReaderSettings.decode('not json').fontSize, 19);
      expect(ReaderSettings.decode(null).flow, ReaderFlow.scroll);
    });

    test('time left uses my own speed', () {
      const ReaderSettings settings = ReaderSettings(wordsPerMinute: 100);
      expect(settings.timeLeft(1000), '10 min left');
      expect(settings.timeLeft(6000), '1 h left');
    });
  });

  group('places and marks', () {
    late TestLibrary library;
    late ReaderStore store;
    late int workId;

    setUp(() async {
      library = await TestLibrary.open();
      store = ReaderStore.fromAppDatabase(library.database);
      workId = await library.workDao.insert(const Work(
        ao3Id: '555',
        title: 'A Made Up Story',
      ));
    });

    tearDown(() async {
      await library.dispose();
    });

    test('my place comes back after saving it', () async {
      await store.savePosition(ReadingPosition(
        workId: workId,
        chapterIndex: 2,
        paragraphIndex: 5,
        scrollOffset: 120,
        percent: 0.3,
      ));
      final ReadingPosition? place = await store.position(workId);
      expect(place, isNotNull);
      expect(place!.chapterIndex, 2);
      expect(place.paragraphIndex, 5);
      expect(place.scrollOffset, 120);
    });

    test('a highlight with a note is a quote, and the list searches it',
        () async {
      await store.addMark(ReaderMark(
        workId: workId,
        kind: MarkKind.highlight,
        chapterIndex: 0,
        paragraphIndex: 1,
        startOffset: 4,
        endOffset: 12,
        text: 'the fog came',
        note: 'my favourite line',
      ));
      final List<ReaderMark> quotes = await store.quotes();
      expect(quotes.length, 1);
      expect(quotes.first.workTitle, 'A Made Up Story');
      expect(quotes.first.isQuote, isTrue);
      expect(await store.quotes(search: 'favourite'), hasLength(1));
      expect(await store.quotes(search: 'nothing here'), isEmpty);
    });

    test('a highlight without a note is not a quote', () async {
      await store.addMark(ReaderMark(
        workId: workId,
        kind: MarkKind.highlight,
        chapterIndex: 0,
        text: 'just a highlight',
      ));
      expect(await store.quotes(), isEmpty);
      expect(await store.markCount(workId), 1);
    });
  });

  test('a MOBI with UTF-8 letters keeps them', () {
    final BookDocument book = const BookOpener().openBytes(
      buildMobi(
        text: '<html><body><h1>Chapter One</h1>'
            '<p>café crème at the marsh</p></body></html>',
        utf8Letters: true,
      ),
      format: DownloadFormat.mobi,
    );

    expect(book.chapters.first.text, contains('café crème'));
  });

  group('saved files', () {
    test('a file name is safe and never repeats', () {
      final String name = DownloadPaths.fileName(
        title: 'A/B: C? <Fic>',
        format: DownloadFormat.epub,
        at: DateTime(2026, 3, 4, 5, 6, 7),
      );
      expect(name, '2026-03-04 050607 A B C Fic.epub');
      expect(name.contains('/'), isFalse);
      expect(name.contains(':'), isFalse);
    });

    test('a reserved Windows name is changed', () {
      expect(DownloadPaths.safeName('con'), '_con');
      expect(DownloadPaths.safeName('  '), 'work');
    });

    test('the time estimate follows the AO3 rules', () {
      expect(estimateDownloadTime(0, 1), 'Nothing to download.');
      expect(estimateDownloadTime(1, 1), contains('10 seconds'));
      expect(estimateDownloadTime(10, 1), contains('2 minutes'));
      expect(estimateDownloadTime(500, 1), contains('hours'));
    });

    test('download choices survive being saved', () {
      const DownloadSettings settings = DownloadSettings(
        formats: <DownloadFormat>[DownloadFormat.epub, DownloadFormat.pdf],
        folder: '/my books',
        skipCurrent: false,
        autoDownloadNew: true,
        offlineQueueCount: 7,
      );
      final DownloadSettings back = DownloadSettings.decode(settings.encode());
      expect(back.formats, <DownloadFormat>[
        DownloadFormat.epub,
        DownloadFormat.pdf,
      ]);
      expect(back.folder, '/my books');
      expect(back.skipCurrent, isFalse);
      expect(back.autoDownloadNew, isTrue);
      expect(back.offlineQueueCount, 7);
    });

    test('a broken setting downloads nothing on its own', () {
      final DownloadSettings back = DownloadSettings.decode('{oops');
      expect(back.formats, <DownloadFormat>[DownloadFormat.epub]);
      expect(back.autoDownloadNew, isFalse);
      expect(back.offlineQueueOn, isFalse);
    });

    test('a stored file is found and a missing one is flagged', () async {
      final TestLibrary library = await TestLibrary.open();
      addTearDown(library.dispose);
      final DownloadStore store =
          DownloadStore.fromAppDatabase(library.database);
      final int workId = await library.workDao.insert(const Work(
        ao3Id: '777',
        title: 'A Made Up Story',
        chaptersPosted: 2,
        chaptersTotal: 2,
        wordCount: 100,
      ));
      final DownloadService service = DownloadService(
        source: _NoAo3(),
        workDao: library.workDao,
        store: store,
        settings: library.settings,
        syncDao: SyncDao(library.database),
        rootFolder: library.directory.path,
      );

      final File file = File('${library.directory.path}/saved.epub');
      await file.writeAsBytes(buildEpub());
      await store.addNewest(DownloadRecord(
        workId: workId,
        filePath: file.path,
        format: DownloadFormat.epub,
        sizeBytes: await file.length(),
        downloadedAt: DateTime(2026, 1, 1),
        chaptersAtDownload: 2,
        wordsAtDownload: 100,
      ));

      final List<DownloadCheck> checks = await service.checksFor(
        (await library.workDao.findById(workId))!,
      );
      expect(checks.single.state, FileState.current);

      final Work updated = (await library.workDao.findById(workId))!
          .copyWith(chaptersPosted: 4, chaptersTotal: 4);
      await library.workDao.update(updated);
      final List<DownloadCheck> after = await service.checksFor(
        (await library.workDao.findById(workId))!,
      );
      expect(after.single.state, FileState.outdated);

      await file.delete();
      final List<DownloadCheck> gone = await service.checksFor(
        (await library.workDao.findById(workId))!,
      );
      expect(gone.single.state, FileState.missing);
    });
  });
}

/// An AO3 reader that never answers, so this test cannot reach the network.
class _NoAo3 implements Ao3PageSource {
  @override
  Future<String> page(Uri uri) async =>
      throw const Ao3NetworkError('A test does not read AO3.');

  @override
  Future<String> pageOfPath(String path) => page(Uri.parse(path));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => null;

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('A test does not read AO3.');
}
