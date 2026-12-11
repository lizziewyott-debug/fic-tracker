/// Everything the reader screen needs: the open story, my place, my marks and
/// the rules about reading status.
///
/// Rules from MASTER_PROMPT.md:
/// - opening a story that is Unread marks it Reading;
/// - nothing is marked Read without asking me;
/// - my exact place is remembered and progress is updated;
/// - the original file is only read, never changed.
library;

import 'package:flutter/foundation.dart';

import '../db/dao/settings_dao.dart';
import '../db/dao/work_dao.dart';
import '../downloads/download_models.dart';
import '../downloads/download_service.dart';
import '../models/enums.dart';
import '../models/work.dart';
import 'book.dart';
import 'book_opener.dart';
import 'reader_pager.dart';
import 'reader_settings.dart';
import 'reader_store.dart';

class ReaderController extends ChangeNotifier {
  ReaderController({
    required this.work,
    required DownloadService downloads,
    required ReaderStore store,
    required WorkDao workDao,
    required SettingsDao settings,
    BookOpener opener = const BookOpener(),
    this.wordsPerPage = 420,
  })  : _downloads = downloads,
        _store = store,
        _workDao = workDao,
        _settingsDao = settings,
        _opener = opener;

  /// The settings key, so a backup keeps the reader's look too.
  static const String settingsKey = 'reader.settings';

  Work work;
  final DownloadService _downloads;
  final ReaderStore _store;
  final WorkDao _workDao;
  final SettingsDao _settingsDao;
  final BookOpener _opener;
  final int wordsPerPage;

  BookDocument? _book;
  List<ReaderPage> _pages = <ReaderPage>[];
  List<ReaderMark> _marks = <ReaderMark>[];
  ReaderSettings _settings = const ReaderSettings();
  BookOpenException? _problem;
  DownloadRecord? _record;
  bool _loading = true;
  int _pageIndex = 0;
  double _startOffset = 0;

  BookDocument? get book => _book;
  List<ReaderPage> get pages => _pages;
  List<ReaderMark> get marks => _marks;
  ReaderSettings get settings => _settings;
  BookOpenException? get problem => _problem;
  DownloadRecord? get record => _record;
  bool get loading => _loading;
  int get pageIndex => _pageIndex;

  /// How far down the chapter I was when I left, for scroll mode.
  double get startOffset => _startOffset;
  bool get isOpen => _book != null;

  ReaderPage? get page =>
      _pages.isEmpty || _pageIndex >= _pages.length ? null : _pages[_pageIndex];

  /// How far through the whole story I am, from 0 to 1.
  double get fraction =>
      _pages.isEmpty ? 0 : ((_pageIndex + 1) / _pages.length).clamp(0.0, 1.0);

  int get chapterIndex => page?.chapterIndex ?? 0;

  BookChapter? get chapter {
    final BookDocument? book = _book;
    if (book == null || chapterIndex >= book.chapters.length) {
      return null;
    }
    return book.chapters[chapterIndex];
  }

  bool get atEnd => _pages.isNotEmpty && _pageIndex >= _pages.length - 1;

  String get timeLeft {
    final BookDocument? book = _book;
    if (book == null) {
      return '';
    }
    return _settings.timeLeft(book.wordCount, fractionLeft: 1 - fraction);
  }

  // ----------------------------------------------------------------- opening

  /// Opens the newest saved file for this work.
  Future<void> open() async {
    _loading = true;
    notifyListeners();
    _settings = ReaderSettings.decode(await _settingsDao.read(settingsKey));

    final int? workId = work.id;
    if (workId == null) {
      _problem = const BookOpenException(
        'This work is not in your library yet.',
        suggestion: 'Add it to the library first, then read it.',
      );
      _loading = false;
      notifyListeners();
      return;
    }

    _record = await _downloads.currentFor(workId);
    final DownloadRecord? record = _record;
    if (record == null) {
      _problem = const BookOpenException(
        'This story has no saved file yet, so there is nothing to read here.',
        suggestion:
            'Download it from this screen, or read it on AO3 in your browser.',
      );
      _loading = false;
      notifyListeners();
      return;
    }

    try {
      _book = await _opener.openFile(
        record.filePath,
        format: record.format,
        title: work.title,
      );
      _pages = ReaderPager(wordsPerPage: wordsPerPage).pages(_book!);
      _problem = null;
    } on BookOpenException catch (error) {
      _problem = error;
      _book = null;
      _pages = <ReaderPage>[];
    } on Object catch (error) {
      _problem = BookOpenException(
        'This file could not be opened: $error',
        suggestion: 'Download it again, or open it in another program.',
      );
      _book = null;
      _pages = <ReaderPage>[];
    }

    _marks = await _store.marksOf(workId);
    final ReadingPosition? place = await _store.position(workId);
    if (place != null) {
      _pageIndex = ReaderPager.pageForPlace(
        _pages,
        place.chapterIndex,
        place.paragraphIndex,
      );
      _startOffset = place.scrollOffset;
    } else {
      _startOffset = 0;
    }

    // Opening a story I have not started marks it Reading. Nothing else changes
    // without asking me.
    if (_book != null && work.readingStatus == ReadingStatus.unread) {
      await _workDao.setReadingStatus(workId, ReadingStatus.reading);
      work = work.copyWith(readingStatus: ReadingStatus.reading);
    }

    _loading = false;
    notifyListeners();
    if (_book != null) {
      await savePlace();
    }
  }

  // ------------------------------------------------------------------ moving

  Future<void> goToPage(int index) async {
    if (_pages.isEmpty) {
      return;
    }
    final int next =
        index < 0 ? 0 : (index >= _pages.length ? _pages.length - 1 : index);
    if (next == _pageIndex) {
      return;
    }
    _pageIndex = next;
    notifyListeners();
    await savePlace();
  }

  Future<void> nextPage() => goToPage(_pageIndex + 1);

  Future<void> previousPage() => goToPage(_pageIndex - 1);

  /// Jumps to the page holding a chapter's first paragraph.
  Future<void> goToChapter(int chapterIndex) async {
    await goToPage(ReaderPager.pageForPlace(_pages, chapterIndex, 0));
  }

  /// Saves my exact place. Called after each page turn and page scroll.
  Future<void> savePlace() async {
    final int? workId = work.id;
    if (workId == null || _pages.isEmpty) {
      return;
    }
    final ReaderPage? page = this.page;
    if (page == null) {
      return;
    }
    await _store.savePosition(ReadingPosition(
      workId: workId,
      chapterIndex: page.chapterIndex,
      paragraphIndex: page.startParagraph,
      scrollOffset: 0,
      percent: fraction,
    ));
    final int chapterNumber = page.chapterIndex + 1;
    final int known = work.currentChapter ?? 0;
    if (chapterNumber > known) {
      await _workDao.updateFields(workId, <String, Object?>{
        'current_chapter': chapterNumber,
      });
      work = work.copyWith(currentChapter: chapterNumber);
    }
  }

  /// Saves how far down the chapter I am in scroll mode.
  Future<void> saveScrollPlace(double offset) async {
    final int? workId = work.id;
    final ReaderPage? page = this.page;
    if (workId == null || page == null) {
      return;
    }
    await _store.savePosition(ReadingPosition(
      workId: workId,
      chapterIndex: page.chapterIndex,
      paragraphIndex: page.startParagraph,
      scrollOffset: offset < 0 ? 0 : offset,
      percent: fraction,
    ));
  }

  // -------------------------------------------------------------- my status

  /// Marks the story Read, after I said yes.
  Future<void> markRead({DateTime? when}) async {
    final int? workId = work.id;
    if (workId == null) {
      return;
    }
    final DateTime at = when ?? DateTime.now();
    await _workDao.setReadingStatus(workId, ReadingStatus.read);
    await _workDao.updateFields(workId, <String, Object?>{
      'date_finished': at.millisecondsSinceEpoch,
      'current_chapter': work.chaptersPosted ?? work.currentChapter,
    });
    work = work.copyWith(
      readingStatus: ReadingStatus.read,
      dateFinished: at,
    );
    notifyListeners();
  }

  // ------------------------------------------------------------------- marks

  List<ReaderMark> marksIn(int chapterIndex, int paragraphIndex) {
    return _marks
        .where((ReaderMark mark) =>
            mark.kind == MarkKind.highlight &&
            mark.chapterIndex == chapterIndex &&
            mark.paragraphIndex == paragraphIndex)
        .toList();
  }

  /// Adds a bookmark at the top of the page I am on.
  Future<ReaderMark?> addBookmark() async {
    final int? workId = work.id;
    final ReaderPage? page = this.page;
    if (workId == null || page == null) {
      return null;
    }
    final String text = page.blocks.isEmpty
        ? page.chapterTitle
        : _short(page.blocks.first.text);
    final ReaderMark mark = ReaderMark(
      workId: workId,
      kind: MarkKind.bookmark,
      chapterIndex: page.chapterIndex,
      paragraphIndex: page.startParagraph,
      text: text,
    );
    final int id = await _store.addMark(mark);
    final ReaderMark saved = ReaderMark(
      id: id,
      workId: workId,
      kind: MarkKind.bookmark,
      chapterIndex: page.chapterIndex,
      paragraphIndex: page.startParagraph,
      text: text,
    );
    _marks = <ReaderMark>[..._marks, saved];
    notifyListeners();
    return saved;
  }

  /// Highlights the text I selected, with an optional note.
  ///
  /// The place is found by looking for the selected words in the story, so the
  /// mark lands on the right words even after the reader is opened again.
  Future<ReaderMark?> addHighlight(String selected, {String? note}) async {
    final int? workId = work.id;
    final BookDocument? book = _book;
    if (workId == null || book == null) {
      return null;
    }
    final String text = selected.trim();
    if (text.isEmpty) {
      return null;
    }
    final BookPlace? place = book.find(text);
    if (place == null) {
      return null;
    }
    final BookBlock block =
        book.chapters[place.chapterIndex].blocks[place.paragraphIndex];
    final int start = _offsetOf(block.text, text);
    final ReaderMark mark = ReaderMark(
      workId: workId,
      kind: MarkKind.highlight,
      chapterIndex: place.chapterIndex,
      paragraphIndex: place.paragraphIndex,
      startOffset: start < 0 ? null : start,
      endOffset: start < 0 ? null : start + text.length,
      text: text,
      note: (note == null || note.trim().isEmpty) ? null : note.trim(),
    );
    final int id = await _store.addMark(mark);
    final ReaderMark saved = ReaderMark(
      id: id,
      workId: workId,
      kind: mark.kind,
      chapterIndex: mark.chapterIndex,
      paragraphIndex: mark.paragraphIndex,
      startOffset: mark.startOffset,
      endOffset: mark.endOffset,
      text: mark.text,
      note: mark.note,
    );
    _marks = <ReaderMark>[..._marks, saved];
    notifyListeners();
    return saved;
  }

  Future<void> setNote(ReaderMark mark, String? note) async {
    final int? id = mark.id;
    if (id == null) {
      return;
    }
    final String? clean =
        (note == null || note.trim().isEmpty) ? null : note.trim();
    await _store.updateMarkNote(id, clean);
    _marks = <ReaderMark>[
      for (final ReaderMark existing in _marks)
        if (existing.id == id)
          ReaderMark(
            id: existing.id,
            workId: existing.workId,
            kind: existing.kind,
            chapterIndex: existing.chapterIndex,
            paragraphIndex: existing.paragraphIndex,
            startOffset: existing.startOffset,
            endOffset: existing.endOffset,
            text: existing.text,
            note: clean,
            createdAt: existing.createdAt,
          )
        else
          existing,
    ];
    notifyListeners();
  }

  Future<void> deleteMark(ReaderMark mark) async {
    final int? id = mark.id;
    if (id == null) {
      return;
    }
    await _store.deleteMark(id);
    _marks = _marks.where((ReaderMark existing) => existing.id != id).toList();
    notifyListeners();
  }

  /// Jumps to a mark. Returns false when its chapter is not in this copy.
  Future<bool> goToMark(ReaderMark mark) async {
    if (_pages.isEmpty) {
      return false;
    }
    final int paragraph = mark.paragraphIndex ?? 0;
    if (mark.chapterIndex >= (_book?.chapters.length ?? 0)) {
      return false;
    }
    await goToPage(
        ReaderPager.pageForPlace(_pages, mark.chapterIndex, paragraph));
    return true;
  }

  // ---------------------------------------------------------------- settings

  Future<void> updateSettings(ReaderSettings next) async {
    _settings = next;
    await _settingsDao.write(settingsKey, next.encode());
    notifyListeners();
  }

  static int _offsetOf(String text, String needle) {
    final int at = text.toLowerCase().indexOf(needle.toLowerCase());
    return at;
  }

  static String _short(String text) {
    final String clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= 120 ? clean : '${clean.substring(0, 120)}…';
  }
}
