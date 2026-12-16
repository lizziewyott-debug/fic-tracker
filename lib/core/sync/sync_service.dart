/// Reading my AO3 bookmarks into the library, and keeping them up to date.
///
/// The rules from MASTER_PROMPT.md that this file enforces:
/// - one way only: AO3 to the app, and nothing is ever posted back;
/// - no work is ever deleted, only flagged when AO3 stops showing it;
/// - a sync never overwrites what I changed (see [BookmarkMapper]);
/// - a backup is made before the first write;
/// - pause, resume and cancel work between pages and between works, and a
///   stopped sync keeps everything it already saved.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../ao3/ao3_urls.dart';
import '../ao3/diagnose/page_redactor.dart';
import '../ao3/fetch/ao3_answer.dart';
import '../ao3/fetch/page_source.dart';
import '../ao3/fetch/ao3_source_status.dart';
import '../ao3/fetch/request_gate.dart';
import '../ao3/page_import/page_import_progress.dart';
import '../ao3/parse/ao3_parser.dart';
import '../ao3/parse/parsed.dart';
import '../auth/session.dart';
import '../backup/backup_service.dart';
import '../db/dao/bookmark_conflict_dao.dart';
import '../db/dao/settings_dao.dart';
import '../db/dao/sync_dao.dart';
import '../db/dao/work_dao.dart';
import '../models/author.dart';
import '../models/bookmark_conflict.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import 'bookmark_import_store.dart';
import 'bookmark_mapper.dart';
import 'sync_models.dart';

/// Sync stopped because I pressed Stop.
class _Stopped implements Exception {
  const _Stopped();
}

class SyncService extends ChangeNotifier {
  SyncService({
    required Ao3PageSource source,
    required SessionStore sessionStore,
    required WorkDao workDao,
    required SyncDao syncDao,
    required SettingsDao settings,
    BackupService? backupService,
    BookmarkConflictDao? conflictDao,
    this.diagnosticsFolder,
  })  : _source = source,
        _sessionStore = sessionStore,
        _workDao = workDao,
        _syncDao = syncDao,
        _settingsDao = settings,
        _backupService = backupService,
        _conflictDao = conflictDao;

  /// The settings table key. One line of JSON, so a backup keeps it.
  static const String settingsKey = 'sync.settings';

  /// A routine sync reads at most this many bookmark pages.
  static const int routineMaxPages = 5;

  /// How many work pages a routine sync reads, to find new chapters.
  static const int routineWorkBatch = 20;

  /// How many followed authors one check reads.
  static const int authorBatch = 10;

  final Ao3PageSource _source;

  /// The one AO3 reader. The diagnosis uses it for a single sample request, so
  /// that request goes through the same queue as every other one.
  Ao3PageSource get source => _source;
  final SessionStore _sessionStore;
  final WorkDao _workDao;
  final SyncDao _syncDao;
  final SettingsDao _settingsDao;
  final BackupService? _backupService;
  final BookmarkConflictDao? _conflictDao;

  /// Where a saved problem page goes. Null uses a folder under the system
  /// temporary folder.
  final Directory? diagnosticsFolder;

  final Ao3Parser _parser = const Ao3Parser();
  final BookmarkMapper _mapper = const BookmarkMapper();

  SyncSettings _settings = const SyncSettings();
  SyncProgress? _progress;
  SyncOutcome? _lastOutcome;
  bool _running = false;
  bool _paused = false;
  bool _cancelled = false;
  Completer<void>? _resume;

  SyncSettings get settings => _settings;
  SyncProgress? get progress => _progress;
  bool get isRunning => _running;
  bool get isPaused => _paused;
  SyncOutcome? get lastOutcome => _lastOutcome;

  /// Reads one work's own page, for the "AO3 extras" card.
  ///
  /// It goes through the same page source as every other read, so it is one
  /// request at a time, at least 5 seconds apart, and AO3's "retry later" is
  /// obeyed. It changes nothing in the library.
  Future<ParsedWorkDetails> readWorkPage(String ao3Id) async {
    final String html = await _source.page(Ao3Urls.workPage(ao3Id));
    return _parser.parseWorkPage(html);
  }

  /// Reads one work's page as HTML, for the related works card.
  ///
  /// It uses the same queue as every other AO3 read: one request at a time,
  /// at least 5 seconds apart, and AO3's "retry later" is obeyed. It changes
  /// nothing, on AO3 or in the library.
  Future<String> readWorkPageHtml(String ao3Id) {
    return _source.page(Ao3Urls.workPage(ao3Id));
  }

  /// Reads one page of an author's works, for the author catalog.
  ///
  /// It uses the same queue as every other AO3 read: one request at a time,
  /// at least 5 seconds apart, and AO3's "retry later" is obeyed. It changes
  /// nothing, on AO3 or in the library.
  Future<String> readAuthorCatalogPage(String authorName, {int page = 1}) {
    return _source.page(Ao3Urls.authorCatalogPage(authorName, page: page));
  }

  /// Reads one tag's page on AO3, to learn AO3's main tag for that name.
  ///
  /// It uses the same queue and the same limits as every other AO3 read. It
  /// changes nothing, and it is only read when I ask for it.
  Future<String> readTagPage(String tagName) {
    return _source.page(Ao3Urls.tagPage(tagName));
  }

  // --------------------------------------------------------------- settings

  Future<void> loadSettings() async {
    _settings = SyncSettings.decode(await _settingsDao.read(settingsKey));
    notifyListeners();
  }

  Future<void> saveSettings(SyncSettings value) async {
    _settings = value;
    await _settingsDao.write(settingsKey, value.encode());
    notifyListeners();
  }

  // ---------------------------------------------------------------- control

  void pause() {
    if (!_running || _paused) {
      return;
    }
    _paused = true;
    _progress = _progress?.copyWith(message: 'Paused');
    notifyListeners();
  }

  void resume() {
    if (!_paused) {
      return;
    }
    _paused = false;
    final Completer<void>? waiter = _resume;
    _resume = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
    notifyListeners();
  }

  void cancel() {
    if (!_running) {
      return;
    }
    _cancelled = true;
    resume();
  }

  /// Waits while paused and stops when I pressed Stop.
  Future<void> _checkpoint() async {
    while (_paused && !_cancelled) {
      _resume ??= Completer<void>();
      await _resume!.future;
    }
    if (_cancelled) {
      throw const _Stopped();
    }
  }

  // -------------------------------------------------------------- the rules

  Future<bool> isSignedIn() async {
    final Ao3Session? session = await _sessionStore.load();
    return session?.isSignedIn ?? false;
  }

  /// The signed-in AO3 user name, or null when it is not known.
  Future<String?> signedInUsername() async {
    final Ao3Session? session = await _sessionStore.load();
    final String name = session?.username?.trim() ?? '';
    return name.isEmpty ? null : name;
  }

  /// The real AO3 name is needed: AO3 does not know a user called "me".
  Future<String> _requireUsername() async {
    final String? name = await signedInUsername();
    if (name == null) {
      throw const Ao3NeedsSignIn(
        'The app does not know your AO3 user name. Sign in to AO3 again.',
      );
    }
    return name;
  }

  Future<DateTime?> lastRunAt() async {
    final SyncRunRecord? record = await _syncDao.lastRun();
    return record?.startedAt;
  }

  Future<List<SyncRunRecord>> recentRuns({int limit = 20}) {
    return _syncDao.recentRuns(limit: limit);
  }

  Future<List<Notice>> notices({bool unreadOnly = false}) {
    return _syncDao.notices(unreadOnly: unreadOnly);
  }

  Future<int> unreadNoticeCount() => _syncDao.unreadNoticeCount();

  Future<void> markNoticesRead() => _syncDao.markNoticesRead();

  Future<void> setAuthorFollowed(int authorId, bool followed) {
    return _syncDao.setFollowed(authorId, followed);
  }

  // --------------------------------------------------------------- the runs

  /// Reads every bookmark page and every work page. A long job, saved as it
  /// goes.
  Future<SyncOutcome> importAll() => _run(SyncKind.importAll, _workImport);

  /// A short sync, or a full one that also catches edits and removals.
  Future<SyncOutcome> syncNow({bool full = false}) {
    if (full) {
      return _run(SyncKind.full, _workImport);
    }
    return _run(SyncKind.routine, _workRoutine);
  }

  Future<SyncOutcome> importHistory() => _run(SyncKind.history, _workHistory);

  Future<SyncOutcome> checkFollowedAuthors() =>
      _run(SyncKind.authorCheck, _workAuthors);

  /// Checks whether the device is on Wi-Fi. Start-up sets this, so the engine
  /// itself needs no plugin and tests need no network.
  Future<bool> Function()? isOnWifi;

  /// Called after a sync has finished, for example to start automatic
  /// downloads. Start-up sets this; the engine itself knows nothing about
  /// downloads.
  Future<void> Function(SyncOutcome outcome)? onFinished;

  Future<SyncOutcome> _run(
    SyncKind kind,
    Future<void> Function(_Run run) body,
  ) async {
    if (_running) {
      // A new outcome, never the last run's: the screen must not show the
      // earlier result as if this tap made it.
      return SyncOutcome(kind: kind, error: 'A sync is already running.');
    }
    // The run is claimed before the first wait, so a quick second tap cannot
    // start a second run while the Wi-Fi check is still going.
    _running = true;
    // A block is obeyed before anything is read. The app says when it may try
    // again instead of holding this run for up to 8 hours.
    final RequestGate? gate = gateOf(_source);
    if (gate != null && (gate.isBlocked || gate.limitReached)) {
      _running = false;
      final String message;
      if (gate.limitReached) {
        message = 'This app session reached its AO3 request limit. Nothing was '
            'read or changed. Open Fic Tracker again to start a new session.';
      } else {
        final DateTime until = gate.blockedUntil!.toLocal();
        String two(int value) => value.toString().padLeft(2, '0');
        message = 'AO3 asked the app to wait until '
            '${two(until.hour)}:${two(until.minute)}. Nothing was read or '
            'changed.';
      }
      final SyncOutcome held = SyncOutcome(kind: kind, error: message);
      _lastOutcome = held;
      notifyListeners();
      return held;
    }
    // The "Wi-Fi only" switch is a promise, so it is checked before any
    // request. It is skipped when no checker is set (for example in a test).
    final Future<bool> Function()? wifiCheck = isOnWifi;
    if (_settings.wifiOnly && wifiCheck != null) {
      final bool onWifi = await wifiCheck();
      if (!onWifi) {
        _running = false;
        final SyncOutcome blocked = SyncOutcome(
          kind: kind,
          error: 'Fic Tracker is set to sync on Wi-Fi only, and this device is '
              'not on Wi-Fi. Connect to Wi-Fi, or turn that setting off.',
        );
        _lastOutcome = blocked;
        notifyListeners();
        return blocked;
      }
    }
    _paused = false;
    _cancelled = false;
    _progress = SyncProgress(
      phase: SyncPhase.idle,
      message: 'Starting ${kind.label.toLowerCase()}',
    );
    notifyListeners();

    final _Run run = _Run(kind: kind, startedAt: DateTime.now());
    int? runId;
    SyncOutcome outcome;
    try {
      // Inside the try, so a database that cannot record the run ends the run
      // here instead of leaving it marked as running until a restart.
      runId = await _syncDao.startRun(kind);
      await _backupBefore(run);
      await body(run);
      outcome = run.toOutcome();
    } on Ao3NeedsSignIn {
      outcome = run.toOutcome(signIn: true);
    } on _Stopped {
      outcome = run.toOutcome(wasStopped: true);
    } on Ao3Challenge catch (error) {
      // Nothing was read, and nothing is flagged: the library stays as it is.
      outcome = run.toOutcome(
        error: 'AO3 asked for a browser check, so the app stopped. Open AO3 '
                'in the app and finish the check. ${error.message ?? ''}'
            .trim(),
      );
    } on Ao3Blocked {
      // A block is not a missing fic: every work stays as it is.
      outcome = run.toOutcome(
        error: 'AO3 refused this request. The app will wait longer before it '
            'tries again. Nothing was changed.',
      );
    } on Ao3SessionLimit catch (error) {
      outcome = run.toOutcome(
        error: 'This app session reached its limit of ${error.limit} AO3 '
            'requests. Nothing was changed. Open Fic Tracker again to start a '
            'new session.',
      );
    } on Ao3RateLimited catch (error) {
      outcome = run.toOutcome(
        error: 'AO3 asked the app to slow down. Try again later. '
                '${error.message ?? ''}'
            .trim(),
      );
    } on Ao3NotFound catch (error) {
      outcome = run.toOutcome(
        error: 'AO3 did not show the page the app asked for. Nothing was '
            'changed.${error.url == null ? '' : ' (${error.url})'}',
      );
    } on Ao3NetworkError catch (error) {
      outcome = run.toOutcome(error: error.message);
    } on Ao3ParseException catch (error) {
      outcome = run.toOutcome(error: error.message);
    } on Object catch (error) {
      outcome = run.toOutcome(error: '$error');
    }
    run.needsSignIn = outcome.needsSignIn;
    run.stopped = outcome.stopped;

    final bool pausedAtEnd = _paused && !_cancelled;
    _running = false;
    _paused = false;
    _cancelled = false;
    _resume = null;
    _progress = SyncProgress(
      phase: outcome.needsSignIn || outcome.error != null
          ? SyncPhase.failed
          : SyncPhase.finished,
      done: run.worksSeen,
      total: run.worksSeen,
      message: outcome.summary,
      canPause: false,
    );
    final SyncOutcome finalOutcome = pausedAtEnd
        ? SyncOutcome(
            kind: outcome.kind,
            paused: true,
            worksSeen: outcome.worksSeen,
            worksNew: outcome.worksNew,
            worksChanged: outcome.worksChanged,
            worksFlagged: outcome.worksFlagged,
            bookmarksWithTags: outcome.bookmarksWithTags,
            noticesMade: outcome.noticesMade,
            pagesRead: outcome.pagesRead,
            startedAt: outcome.startedAt,
            finishedAt: outcome.finishedAt,
            message: outcome.message,
          )
        : outcome;
    _lastOutcome = finalOutcome;
    notifyListeners();

    final Future<void> Function(SyncOutcome)? finished = onFinished;
    if (finished != null) {
      try {
        await finished(finalOutcome);
      } on Object {
        // A problem after the sync does not change what the sync did.
      }
    }

    if (runId != null) {
      try {
        final String state = finalOutcome.paused
            ? 'paused'
            : finalOutcome.needsSignIn || finalOutcome.error != null
                ? 'failed'
                : finalOutcome.stopped
                    ? 'stopped'
                    : 'done';
        await _syncDao.finishRun(
          runId,
          state: state,
          pagesRead: finalOutcome.pagesRead,
          worksSeen: finalOutcome.worksSeen,
          worksNew: finalOutcome.worksNew,
          worksChanged: finalOutcome.worksChanged,
          worksFlagged: finalOutcome.worksFlagged,
          noticesMade: finalOutcome.noticesMade,
          error: finalOutcome.error,
        );
      } on Object {
        // The history line is a record, not a promise. A failure to write it
        // must not turn a finished sync into an error.
      }
    }
    return finalOutcome;
  }

  Future<void> _backupBefore(_Run run) async {
    final BackupService? service = _backupService;
    if (service == null) {
      return;
    }
    try {
      final BackupInfo info =
          await service.createBackup(note: 'Before ${run.kind.label}');
      if (!info.isVerified) {
        run.message =
            'The backup before the sync did not pass its check, so the sync '
            'did not run.';
        throw const _Stopped();
      }
    } on _Stopped {
      rethrow;
    } on Object catch (error) {
      run.message = 'The backup before the sync failed, so the sync did not '
          'run. Free some space, or fix the backup folder, and try again. '
          '($error)';
      throw const _Stopped();
    }
  }

  // ---------------------------------------------------------------- imports

  /// A full import: every bookmark page, then every work page.
  Future<void> _workImport(_Run run) async {
    await _readBookmarkList(run, allPages: true, resume: true);
    _setProgress(SyncPhase.readingWorks, 0, run.worksSeen,
        'Reading each work for its details');
    await _readWorkPages(run, limit: run.worksSeen + 1, wipOnly: false);
    if (_settings.checkFollowedAuthors) {
      await _workAuthors(run);
    }
  }

  /// A routine sync: the first bookmark pages, then a small batch of WIPs.
  Future<void> _workRoutine(_Run run) async {
    await _readBookmarkList(
      run,
      allPages: false,
      stopWhenNoNew: true,
      maxPages: routineMaxPages,
    );
    await _readWorkPages(run, limit: routineWorkBatch, wipOnly: true);
    if (_settings.checkFollowedAuthors) {
      await _workAuthors(run);
    }
  }

  /// Reads [uri] in the signed-in browser when the source can show pages.
  Future<String> _readPage(Uri uri) {
    final Ao3PageSource source = _source;
    if (source is Ao3ShownPageSource) {
      return (source as Ao3ShownPageSource).shownPage(uri);
    }
    return source.page(uri);
  }

  Future<void> _readBookmarkList(
    _Run run, {
    required bool allPages,
    bool stopWhenNoNew = false,
    int? maxPages,
    bool resume = false,
  }) async {
    final BookmarkImportStore store = BookmarkImportStore(_settingsDao);
    BookmarkImportProgress saved = const BookmarkImportProgress();
    if (resume) {
      saved = await store.load();
      if (saved.started &&
          saved.totalPages != null &&
          saved.page >= saved.totalPages!) {
        // The saved run had already read the last page. Begin a new one.
        await store.clear();
        saved = const BookmarkImportProgress();
      }
    }
    int page = resume && saved.started ? saved.page + 1 : 1;
    int? totalPages = resume && saved.started ? saved.totalPages : null;
    if (resume && saved.started) {
      run.worksSeen += saved.seen;
      run.bookmarksWithTags += saved.withTags;
    }
    final String username = await _requireUsername();
    while (true) {
      await _checkpoint();
      final String progress = totalPages == null
          ? 'Reading your bookmarks, page $page'
          : 'Reading your bookmarks, page $page of $totalPages';
      _setProgress(
        SyncPhase.readingList,
        run.worksSeen,
        totalPages ?? 0,
        '$progress · ${run.worksSeen} read, '
        '${run.bookmarksWithTags} with bookmark tags',
      );
      final String html = await _readPage(Ao3Urls.bookmarkPage(username, page));
      run.pagesRead++;
      final ParsedBookmarkPage parsed =
          _parser.parseBookmarkPage(html, page: page);
      if (parsed.needsSignIn) {
        await _saveProblemPage(
          html,
          page: page,
          reason: 'sign-in',
          username: username,
        );
        throw const Ao3NeedsSignIn();
      }
      if (parsed.notFound) {
        final String? savedPath = await _saveProblemPage(
          html,
          page: page,
          reason: 'not-found',
          username: username,
        );
        throw Ao3ParseException(
          'AO3 did not show your bookmarks page. It may have changed its '
          'pages. Nothing was changed, and no fic was flagged or deleted.'
          '${savedPath == null ? '' : ' The page was saved at $savedPath.'}',
        );
      }
      if (parsed.unexpectedEmpty) {
        final String? savedPath = await _saveProblemPage(
          html,
          page: page,
          reason: 'empty-page',
          username: username,
        );
        throw Ao3ParseException(
          '${_emptyPageMessage(parsed, page)} The import stopped. '
          'Nothing was changed, and no fic was flagged or deleted.'
          '${savedPath == null ? '' : ' The page was saved at $savedPath.'}',
        );
      }
      totalPages = parsed.totalPages ?? totalPages;
      bool sawProjected = false;
      for (final ParsedBookmark bookmark in parsed.bookmarks) {
        await _checkpoint();
        sawProjected = await _saveBookmark(run, bookmark) || sawProjected;
        run.worksSeen++;
        _setProgress(
          SyncPhase.readingList,
          run.worksSeen,
          totalPages ?? 0,
          '${totalPages == null ? 'Reading your bookmarks, page $page' : 'Reading your bookmarks, page $page of $totalPages'}'
          ' · ${run.worksSeen} read, '
          '${run.bookmarksWithTags} with bookmark tags',
        );
      }
      if (parsed.bookmarks.isEmpty) {
        if (resume && allPages) {
          await store.clear();
        }
        break;
      }
      if (resume) {
        await store.save(BookmarkImportProgress(
          page: page,
          totalPages: totalPages,
          seen: run.worksSeen,
          withTags: run.bookmarksWithTags,
          updatedAt: DateTime.now(),
        ));
      }
      if (totalPages != null && page >= totalPages) {
        if (resume) {
          await store.clear();
        }
        break;
      }
      // A list with one page has no pager. The header count still tells the
      // app when the last bookmark has been read.
      if (totalPages == null &&
          parsed.totalBookmarks != null &&
          run.worksSeen >= parsed.totalBookmarks!) {
        if (resume) {
          await store.clear();
        }
        break;
      }
      if (!allPages && maxPages != null && page >= maxPages) {
        break;
      }
      if (stopWhenNoNew && !sawProjected) {
        break;
      }
      page++;
    }
  }

  /// Imports one bookmarks page that the app already has: the page I am
  /// looking at in the built-in browser.
  ///
  /// It reads no address and makes no request. Parsing and merging are the same
  /// as a sync, so notes, tags and reading status are kept. A page that shows
  /// no bookmarks while AO3 says there are some fails loudly.
  Future<PageImportResult> importReadBookmarkPage(
    String html, {
    required int page,
  }) async {
    // A page read from the browser has no HTTP status. Handle a check, a
    // block, a sign-in page and "retry later" here, in one shared place, so
    // the page-by-page import obeys the same rules as an automatic import.
    final Ao3AnswerKind kind = Ao3AnswerReader.kindOf(
      status: 200,
      headers: const <String, String>{},
      body: html,
    );
    if (kind == Ao3AnswerKind.challenge) {
      throw const Ao3Challenge();
    }
    if (kind == Ao3AnswerKind.blocked) {
      throw const Ao3Blocked();
    }
    if (kind == Ao3AnswerKind.rateLimited) {
      gateOf(_source)?.recordBlock(
        reason: 'AO3 asked the app to try again later',
        askedWait: const Duration(seconds: 60),
      );
      throw const Ao3RateLimited(
        message: 'AO3 asked the app to try again later.',
      );
    }
    if (kind == Ao3AnswerKind.signIn) {
      throw const Ao3NeedsSignIn();
    }
    final ParsedBookmarkPage parsed =
        _parser.parseBookmarkPage(html, page: page);
    final String username = await signedInUsername() ?? '';
    if (parsed.needsSignIn) {
      throw const Ao3NeedsSignIn();
    }
    if (parsed.notFound) {
      final String? savedPath = await _saveProblemPage(
        html,
        page: page,
        reason: 'not-found',
        username: username,
      );
      throw Ao3ParseException(
        'AO3 did not show your bookmarks page. Nothing was changed, and no fic '
        'was flagged or deleted.'
        '${savedPath == null ? '' : ' The page was saved at $savedPath.'}',
      );
    }
    if (parsed.unexpectedEmpty) {
      final String? savedPath = await _saveProblemPage(
        html,
        page: page,
        reason: 'empty-page',
        username: username,
      );
      throw Ao3ParseException(
        '${_emptyPageMessage(parsed, page)} Nothing was changed, and no fic '
        'was flagged or deleted.'
        '${savedPath == null ? '' : ' The page was saved at $savedPath.'}',
      );
    }
    final _Run run = _Run(kind: SyncKind.importAll, startedAt: DateTime.now());
    for (final ParsedBookmark bookmark in parsed.bookmarks) {
      await _saveBookmark(run, bookmark);
    }
    return PageImportResult(
      page: page,
      seen: parsed.bookmarks.length,
      added: run.worksNew,
      totalPages: parsed.totalPages,
      withTags: run.bookmarksWithTags,
    );
  }

  /// A clear error for an empty page, using the count AO3 did show.
  static String _emptyPageMessage(ParsedBookmarkPage parsed, int page) {
    if (parsed.totalBookmarks != null) {
      return 'AO3 says your bookmarks list holds ${parsed.totalBookmarks} '
          'bookmarks, but page $page showed none.';
    }
    if (parsed.totalPages != null) {
      return 'AO3 says your bookmarks list has ${parsed.totalPages} pages, '
          'but page $page showed none.';
    }
    return 'AO3 says there should be bookmarks, but page $page showed none.';
  }

  /// Saves the page that could not be read, with personal data removed.
  Future<String?> _saveProblemPage(
    String html, {
    required int page,
    required String reason,
    required String username,
  }) async {
    try {
      final Directory folder = diagnosticsFolder ??
          Directory(
              p.join(Directory.systemTemp.path, 'fic_tracker_diagnostics'));
      await folder.create(recursive: true);
      final DateTime now = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final String stamp = '${now.year}${two(now.month)}${two(now.day)}'
          '-${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final File file = File(p.join(
        folder.path,
        'bookmarks-page$page-$reason-$stamp.html',
      ));
      await file.writeAsString(
        PageRedactor.redact(html, username: username),
      );
      return file.path;
    } on Object {
      return null;
    }
  }

  /// Saves one bookmark. True when the work is new to the library.
  Future<bool> _saveBookmark(_Run run, ParsedBookmark bookmark) async {
    if (bookmark.bookmarkTags.any((String tag) => tag.trim().isNotEmpty)) {
      run.bookmarksWithTags++;
    }
    Work? existing;
    final String? ao3Id = bookmark.ao3Id;
    if (ao3Id != null && ao3Id.isNotEmpty) {
      existing = await _workDao.findByAo3Id(ao3Id);
    }
    if (existing == null && bookmark.workUrl.isNotEmpty) {
      final int? id = await _syncDao.workIdForUrl(bookmark.workUrl);
      if (id != null) {
        existing = await _workDao.findById(id);
      }
    }

    final bool markedForLater =
        _settings.importMarkedForLater && _looksMarkedForLater(bookmark);

    if (existing == null) {
      final Work work = _mapper.newFromBookmark(
        bookmark,
        markedForLater: markedForLater,
      );
      await _workDao.insert(work);
      run.worksNew++;
      return true;
    }

    final List<BookmarkConflict> conflicts = <BookmarkConflict>[];
    final Work merged = _mapper.merge(
      existing,
      bookmark,
      markedForLater: markedForLater,
      conflicts: conflicts,
    );
    final Work ready =
        markedForLater && merged.readingStatus == ReadingStatus.unread
            ? merged.copyWith(readingStatus: ReadingStatus.toBeRead)
            : merged;
    if (_signature(existing) != _signature(ready)) {
      await _workDao.update(ready);
      run.worksChanged++;
    }
    await _saveConflicts(existing, bookmark, conflicts);
    await _chapterNotice(run, existing, ready);
    return false;
  }

  Future<void> _saveConflicts(
    Work existing,
    ParsedBookmark bookmark,
    List<BookmarkConflict> conflicts,
  ) async {
    final BookmarkConflictDao? dao = _conflictDao;
    final int? workId = existing.id;
    if (dao == null || workId == null) {
      return;
    }
    for (final BookmarkConflict conflict in conflicts) {
      await dao.save(BookmarkConflict(
        workId: workId,
        field: conflict.field,
        mine: conflict.mine,
        theirs: conflict.theirs,
        createdAt: conflict.createdAt,
      ));
    }
    final Set<String> saved =
        conflicts.map((BookmarkConflict c) => c.field).toSet();
    // AO3 caught up with me: the old question is answered.
    if (!saved.contains(BookmarkConflict.notesField)) {
      final String? mine = existing.bookmarkNotes?.trim();
      final String? theirs = bookmark.bookmarkNotes?.trim();
      if ((mine ?? '') == (theirs ?? '')) {
        await dao.remove(workId, BookmarkConflict.notesField);
      }
    }
    if (!saved.contains(BookmarkConflict.tagsField)) {
      final Set<String> mine = existing.bookmarkTags
          .map((Tag tag) => tag.name.trim().toLowerCase())
          .toSet();
      final Set<String> theirs = bookmark.bookmarkTags
          .map((String tag) => tag.trim().toLowerCase())
          .where((String tag) => tag.isNotEmpty)
          .toSet();
      if (mine.length == theirs.length && mine.containsAll(theirs)) {
        await dao.remove(workId, BookmarkConflict.tagsField);
      }
    }
  }

  Future<void> _readWorkPages(
    _Run run, {
    required int limit,
    required bool wipOnly,
  }) async {
    final List<WorkRef> refs =
        await _syncDao.worksNeedingDetails(limit: limit, wipOnly: wipOnly);
    int done = 0;
    for (final WorkRef ref in refs) {
      await _checkpoint();
      _setProgress(
        SyncPhase.readingWorks,
        done,
        refs.length,
        'Reading work ${done + 1} of ${refs.length}',
      );
      String? html;
      try {
        html = await _source.maybeMissingPage(Ao3Urls.workPage(ref.ao3Id));
      } on Ao3NotFound {
        await _flagMissing(run, ref);
        done++;
        continue;
      }
      if (html == null) {
        await _flagMissing(run, ref);
        done++;
        continue;
      }
      run.pagesRead++;
      ParsedWorkDetails details;
      try {
        details = _parser.parseWorkPage(html);
      } on Ao3ParseException {
        // Stamp the read. Without it this work keeps coming to the head of the
        // queue and uses a 5-second AO3 request on every sync, and the works
        // behind it are never reached.
        await _workDao.updateFields(
          ref.id,
          <String, Object?>{
            'ao3_fetched_at': DateTime.now().millisecondsSinceEpoch,
          },
        );
        done++;
        continue;
      }
      if (details.isDeleted) {
        await _flagMissing(run, ref);
        done++;
        continue;
      }
      final Work? work = await _workDao.findById(ref.id);
      if (work != null) {
        final Work merged = _mapper.mergeDetails(work, details);
        if (_signature(work) != _signature(merged)) {
          await _workDao.update(merged);
          run.worksChanged++;
        } else {
          await _workDao.updateFields(
            ref.id,
            <String, Object?>{
              'ao3_fetched_at': DateTime.now().millisecondsSinceEpoch,
            },
          );
        }
        if (work.isDeletedOnAo3) {
          // AO3 showed the work today, so it is not removed. The flag may have
          // come from a page the app could not read, and it must not stay.
          await _workDao.updateFields(
            ref.id,
            <String, Object?>{'is_deleted_on_ao3': 0},
          );
        }
        await _chapterNotice(run, work, merged);
      }
      done++;
    }
    _setProgress(SyncPhase.readingWorks, done, refs.length, 'Works read');
  }

  /// AO3 no longer shows a work. The row stays; it is only flagged.
  Future<void> _flagMissing(_Run run, WorkRef ref) async {
    final DateTime now = DateTime.now();
    await _workDao.updateFields(ref.id, <String, Object?>{
      'is_deleted_on_ao3': 1,
      'hidden_at': now.millisecondsSinceEpoch,
      // The page was read, so it must not come to the head of the next sync.
      // Without this, removed works would fill every turn and live works would
      // never be read again.
      'ao3_fetched_at': now.millisecondsSinceEpoch,
    });
    run.worksFlagged++;
    if (_settings.notices) {
      final bool exists = await _syncDao.noticeExists(
        kind: NoticeKind.workDeleted,
        workId: ref.id,
        detail: 'AO3 no longer shows this work',
      );
      if (!exists) {
        final Work? work = await _workDao.findById(ref.id);
        await _syncDao.addNotice(Notice(
          kind: NoticeKind.workDeleted,
          workId: ref.id,
          title: work?.title ?? 'A bookmarked work',
          detail: 'AO3 no longer shows this work',
        ));
        run.noticesMade++;
      }
    }
  }

  Future<void> _chapterNotice(_Run run, Work before, Work after) async {
    if (!_settings.notices) {
      return;
    }
    final int? was = before.chaptersPosted;
    final int? now = after.chaptersPosted;
    if (was == null || now == null || now <= was) {
      return;
    }
    final String detail = 'Chapter $now';
    final bool exists = await _syncDao.noticeExists(
      kind: NoticeKind.newChapter,
      workId: after.id,
      detail: detail,
    );
    if (exists) {
      return;
    }
    await _syncDao.addNotice(Notice(
      kind: NoticeKind.newChapter,
      workId: after.id,
      title: after.title,
      detail: detail,
    ));
    run.noticesMade++;
  }

  // ---------------------------------------------------------------- history

  Future<void> _workHistory(_Run run) async {
    final String username = await _requireUsername();
    int page = 1;
    int? totalPages;
    int changed = 0;
    while (true) {
      await _checkpoint();
      _setProgress(SyncPhase.history, page - 1, totalPages ?? 0,
          'Reading your history, page $page');
      final String html = await _readPage(Ao3Urls.historyPage(username, page));
      run.pagesRead++;
      final ParsedHistoryPage parsed =
          _parser.parseHistoryPage(html, page: page);
      if (parsed.needsSignIn) {
        throw const Ao3NeedsSignIn();
      }
      if (parsed.historyIsOff) {
        run.message =
            'AO3 history is turned off for your account, so nothing was '
            'imported. Turn it on in your AO3 preferences, then try again.';
        return;
      }
      totalPages = parsed.totalPages ?? totalPages;
      for (final ParsedHistoryEntry entry in parsed.entries) {
        await _checkpoint();
        await _saveHistoryEntry(run, entry, () => changed++);
        run.worksSeen++;
      }
      if (parsed.entries.isEmpty) {
        break;
      }
      if (totalPages != null && page >= totalPages) {
        break;
      }
      page++;
    }
    run.worksChanged += changed;
    run.message ??= 'History imported. No reading status was changed.';
  }

  Future<void> _saveHistoryEntry(
    _Run run,
    ParsedHistoryEntry entry,
    void Function() onChanged,
  ) async {
    final String? ao3Id = entry.ao3Id;
    if (ao3Id == null || ao3Id.isEmpty) {
      return;
    }
    final Work? existing = await _workDao.findByAo3Id(ao3Id);
    final int? chapter = entry.chapter;
    if (existing != null) {
      final int known = existing.currentChapter ?? 0;
      if (chapter != null && chapter > known) {
        // Only the place in the work moves on. The reading status is mine and
        // never changes from a history import.
        await _workDao.updateFields(existing.id!, <String, Object?>{
          'current_chapter': chapter,
        });
        onChanged();
      }
      return;
    }
    final DateTime now = DateTime.now();
    await _workDao.insert(Work(
      ao3Id: ao3Id,
      title: entry.title.isEmpty ? 'Untitled work' : entry.title,
      workUrl: entry.workUrl.isEmpty ? null : entry.workUrl,
      authors: <Author>[
        for (final ParsedAuthor author in entry.authors)
          if (author.name.trim().isNotEmpty)
            Author(name: author.name.trim(), ao3Url: author.ao3Url),
      ],
      readingStatus: ReadingStatus.unread,
      currentChapter: chapter,
      createdAt: now,
      lastSyncedAt: now,
    ));
    run.worksNew++;
  }

  // ---------------------------------------------------------------- authors

  Future<void> _workAuthors(_Run run) async {
    final List<FollowedAuthor> authors =
        await _syncDao.followedAuthors(limit: authorBatch);
    int done = 0;
    for (final FollowedAuthor author in authors) {
      await _checkpoint();
      _setProgress(
          SyncPhase.authors, done, authors.length, 'Checking ${author.name}');
      final String name = _authorPathName(author);
      if (name.isEmpty) {
        done++;
        continue;
      }
      String html;
      try {
        html = await _source.page(Ao3Urls.authorWorksPage(name));
      } on Ao3NotFound {
        await _syncDao.markAuthorChecked(author.id);
        done++;
        continue;
      }
      run.pagesRead++;
      final Set<String> known = await _syncDao.ao3IdsOfAuthor(author.id);
      final Set<String> found = <String>{};
      for (final RegExpMatch match
          in RegExp(r'/works/(\d+)').allMatches(html)) {
        found.add(match.group(1)!);
      }
      if (_settings.notices) {
        for (final String id in found) {
          if (known.contains(id)) {
            continue;
          }
          final bool exists = await _syncDao.noticeExists(
            kind: NoticeKind.newWorkByAuthor,
            authorName: author.name,
            detail: 'AO3 work $id',
          );
          if (!exists) {
            await _syncDao.addNotice(Notice(
              kind: NoticeKind.newWorkByAuthor,
              authorName: author.name,
              title: author.name,
              detail: 'AO3 work $id',
            ));
            run.noticesMade++;
          }
        }
      }
      await _syncDao.markAuthorChecked(author.id);
      done++;
    }
    _setProgress(SyncPhase.authors, done, authors.length, 'Authors checked');
  }

  static String _authorPathName(FollowedAuthor author) {
    final String? url = author.ao3Url;
    if (url != null && url.trim().isNotEmpty) {
      final List<String> parts =
          Uri.tryParse(url.trim())?.pathSegments ?? const <String>[];
      if (parts.length >= 2 && parts.first == 'users') {
        return parts[1];
      }
    }
    return author.name.trim();
  }

  // -------------------------------------------------------------- quick add

  /// Adds one work from a link, straight to To Be Read.
  ///
  /// Returns the work that is now in the library, or null when the link is not
  /// an AO3 work link or AO3 has no such work.
  Future<Work?> addByLink(String link) async {
    final String text = link.trim();
    if (text.isEmpty) {
      return null;
    }
    String? ao3Id = Ao3Urls.workIdFromUrl(text);
    if (ao3Id == null) {
      if (!Ao3Urls.isAo3Url(text)) {
        return null;
      }
      // A bookmark link: read it once and use the work link inside it.
      final String html = await _source.page(Uri.parse(Ao3Urls.absolute(text)));
      ao3Id = Ao3Urls.workIdFromUrl(html);
      if (ao3Id == null) {
        return null;
      }
    }
    final Work? existing = await _workDao.findByAo3Id(ao3Id);
    if (existing != null) {
      return existing;
    }
    final String html = await _source.page(Ao3Urls.workPage(ao3Id));
    final ParsedWorkDetails details = _parser.parseWorkPage(html);
    if (details.isDeleted || details.title.trim().isEmpty) {
      return null;
    }
    final DateTime now = DateTime.now();
    final Work work = Work(
      ao3Id: ao3Id,
      title: details.title,
      summary: details.summary,
      workUrl: Ao3Urls.workPage(ao3Id).toString(),
      rating: details.rating,
      language: details.language,
      wordCount: details.wordCount,
      chaptersPosted: details.chaptersPosted,
      chaptersTotal: details.chaptersTotal,
      workStatus: details.isComplete ? WorkStatus.finished : WorkStatus.wip,
      lastUpdated: details.lastUpdated,
      seriesName: details.seriesName,
      seriesUrl: details.seriesUrl,
      ao3SeriesId: details.seriesId,
      seriesPosition: details.seriesPosition,
      readingStatus: ReadingStatus.toBeRead,
      authors: <Author>[
        for (final ParsedAuthor author in details.authors)
          if (author.name.trim().isNotEmpty)
            Author(name: author.name.trim(), ao3Url: author.ao3Url),
      ],
      tags: <Tag>[
        for (final ParsedTag tag in details.allTags)
          if (tag.name.trim().isNotEmpty)
            Tag(name: tag.name.trim(), kind: tag.kind),
      ],
      createdAt: now,
      lastSyncedAt: now,
      ao3FetchedAt: now,
    );
    final int id = await _workDao.insert(work);
    return work.copyWith(id: id);
  }

  // ---------------------------------------------------------------- helpers

  void _setProgress(
    SyncPhase phase,
    int done,
    int total,
    String message,
  ) {
    _progress = SyncProgress(
      phase: phase,
      done: done,
      total: total,
      message: message,
      canPause: true,
    );
    notifyListeners();
  }

  static bool _looksMarkedForLater(ParsedBookmark bookmark) {
    return bookmark.bookmarkTags
        .any((String tag) => tag.toLowerCase() == 'marked for later');
  }

  /// The parts of a work that come from AO3. When this changes, the work
  /// changed on AO3.
  static String _signature(Work work) {
    return <Object?>[
      work.title,
      work.summary,
      work.rating,
      work.language,
      work.wordCount,
      work.chaptersPosted,
      work.chaptersTotal,
      work.workStatus.name,
      work.lastUpdated?.millisecondsSinceEpoch,
      work.seriesName,
      work.seriesUrl,
      work.seriesPosition,
      work.isExternal,
      work.isMarkedForLater,
      work.bookmarkPrivate,
      work.bookmarkRec,
      work.bookmarkCollections,
      work.bookmarkId,
      work.bookmarkNotes,
      work.bookmarkedAt?.millisecondsSinceEpoch,
      work.bookmarkTagsAo3,
      work.bookmarkNotesAo3,
      work.notes,
      work.tags.map((Tag tag) => '${tag.kind.name}:${tag.name}').join('|'),
    ].join('\u0000');
  }
}

/// Counters for one run. Mutable on purpose: the run fills them in as it goes.
class _Run {
  _Run({required this.kind, required this.startedAt});

  final SyncKind kind;
  final DateTime startedAt;

  int worksSeen = 0;
  int worksNew = 0;
  int worksChanged = 0;
  int worksFlagged = 0;
  int bookmarksWithTags = 0;
  int noticesMade = 0;
  int pagesRead = 0;
  String? message;
  bool needsSignIn = false;
  bool stopped = false;

  SyncOutcome toOutcome({
    bool signIn = false,
    bool wasStopped = false,
    String? error,
  }) {
    return SyncOutcome(
      kind: kind,
      needsSignIn: signIn,
      stopped: wasStopped,
      error: error,
      message: message,
      worksSeen: worksSeen,
      worksNew: worksNew,
      worksChanged: worksChanged,
      worksFlagged: worksFlagged,
      bookmarksWithTags: bookmarksWithTags,
      noticesMade: noticesMade,
      pagesRead: pagesRead,
      startedAt: startedAt,
      finishedAt: DateTime.now(),
    );
  }
}
