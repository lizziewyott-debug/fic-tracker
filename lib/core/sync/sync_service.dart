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
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../ao3/ao3_urls.dart';
import '../ao3/diagnose/page_redactor.dart';
import '../ao3/fetch/ao3_answer.dart';
import '../ao3/fetch/page_source.dart';
import '../ao3/fetch/ao3_source_status.dart';
import '../ao3/fetch/request_gate.dart';
import '../ao3/fetch/webview_page_source.dart';
import '../ao3/ao3_identity.dart';
import '../ao3/page_import/page_import_progress.dart';
import '../ao3/parse/ao3_parser.dart';
import '../ao3/parse/parsed.dart';
import '../ao3/saved_pages/saved_pages_import.dart';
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
import '../models/work_query.dart';
import '../library/sample_removal.dart';
import 'bookmark_import_store.dart';
import 'bookmark_mapper.dart';
import 'bookmark_status.dart';
import 'status_choice_store.dart';
import 'import_page_math.dart';
import 'page_import_position.dart';
import 'sync_checkpoint.dart';
import 'sync_models.dart';
import 'sync_report.dart';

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
    SampleRemovalService? removalService,
    List<Duration>? retryDelays,
    this.awaitFix = false,
  })  : _removal = removalService,
        retryDelays = retryDelays ??
            const <Duration>[
              Duration(seconds: 2),
              Duration(seconds: 4),
              Duration(seconds: 8),
            ],
        _source = source,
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

  /// Records import batches and removes only chosen sample or batch fics.
  final SampleRemovalService? _removal;

  /// Waits between tries after a temporary network error.
  final List<Duration> retryDelays;

  /// When true, a sign-in page or browser check waits for the Fix it button
  /// and then carries on by itself. Start-up sets this for the app.
  final bool awaitFix;

  final Ao3Parser _parser = const Ao3Parser();
  final BookmarkMapper _mapper = const BookmarkMapper();

  SyncSettings _settings = const SyncSettings();
  ImportPosition? _importPosition;
  SyncProgress? _progress;
  SyncOutcome? _lastOutcome;
  bool _running = false;
  bool _paused = false;
  bool _cancelled = false;
  Completer<void>? _resume;
  Completer<bool>? _fixWaiter;
  bool _needsFix = false;
  String? _fixKind;

  /// True while the app waits for me to sign in or finish an AO3 check.
  bool get needsFix => _needsFix;

  /// 'signIn' or 'check' while [needsFix] is true.
  String? get fixKind => _fixKind;

  /// My AO3 user name, found on the signed-in page or saved in the session.
  Future<String?> signedInName() => signedInUsername();

  /// The run in progress, so a pause can offer status choices for what it has
  /// read so far.
  _Run? _activeRun;

  SyncSettings get settings => _settings;

  /// The saved position for my own bookmarks, when one exists.
  ImportPosition? get importPosition => _importPosition;

  /// True while my own bookmark import has pages (or a top check) left.
  bool get hasPendingImport => _importPosition?.hasRemaining ?? false;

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
    final String html = await _readPage(Ao3Urls.workPage(ao3Id));
    return _parser.parseWorkPage(html);
  }

  /// Reads one work's page as HTML, for the related works card.
  ///
  /// It uses the same queue as every other AO3 read: one request at a time,
  /// at least 5 seconds apart, and AO3's "retry later" is obeyed. It changes
  /// nothing, on AO3 or in the library.
  Future<String> readWorkPageHtml(String ao3Id) {
    return _readPage(Ao3Urls.workPage(ao3Id));
  }

  /// Reads one page of an author's works, for the author catalog.
  ///
  /// It uses the same queue as every other AO3 read: one request at a time,
  /// at least 5 seconds apart, and AO3's "retry later" is obeyed. It changes
  /// nothing, on AO3 or in the library.
  Future<String> readAuthorCatalogPage(String authorName, {int page = 1}) {
    return _readPage(Ao3Urls.authorCatalogPage(authorName, page: page));
  }

  /// Reads one tag's page on AO3, to learn AO3's main tag for that name.
  ///
  /// It uses the same queue and the same limits as every other AO3 read. It
  /// changes nothing, and it is only read when I ask for it.
  Future<String> readTagPage(String tagName) {
    return _readPage(Ao3Urls.tagPage(tagName));
  }

  // --------------------------------------------------------------- settings

  Future<void> loadSettings() async {
    _settings = SyncSettings.decode(await _settingsDao.read(settingsKey));
    _importPosition = await ImportPositionStore(_settingsDao).load('own');
    notifyListeners();
  }

  /// Reads the newest saved position for my own bookmarks again.
  Future<ImportPosition?> refreshImportPosition() async {
    _importPosition = await ImportPositionStore(_settingsDao).load('own');
    notifyListeners();
    return _importPosition;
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
    unawaited(_offerStatusChoicesOnPause());
  }

  /// Offers a status choice for fics read so far when a sync pauses.
  Future<void> _offerStatusChoicesOnPause() async {
    final _Run? run = _activeRun;
    if (onStatusChoice == null || run == null) {
      return;
    }
    final SyncOutcome outcome = SyncOutcome(
      kind: run.kind,
      paused: true,
      untaggedWorkIds: run.untaggedWorkIds.toList(growable: false),
      startedAt: run.startedAt,
      finishedAt: DateTime.now(),
    );
    await _offerStatusChoices(outcome, fromPause: true);
  }

  /// Loads the fics I already answered, so this run keeps their status.
  Future<void> _loadAnswered(_Run run) async {
    try {
      run.answered.addAll(await StatusChoiceStore(_settingsDao).answered());
    } on Object {
      // A missing list only means a status choice may show again.
    }
  }

  /// Clears the marker for fics whose AO3 bookmark has a status tag again.
  Future<void> _forgetAnsweredRemoved(_Run run) async {
    if (run.answeredRemoved.isEmpty) {
      return;
    }
    try {
      await StatusChoiceStore(_settingsDao).forget(run.answeredRemoved);
    } on Object {
      // The marker is a convenience, not part of the sync.
    }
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
    final Completer<bool>? fix = _fixWaiter;
    _fixWaiter = null;
    _needsFix = false;
    _fixKind = null;
    if (fix != null && !fix.isCompleted) {
      fix.complete(false);
    }
    resume();
  }

  /// Called by the Fix it button after I signed in or finished an AO3 check.
  /// The sync carries on by itself from where it stopped.
  void continueAfterFix() {
    if (!_needsFix) {
      return;
    }
    _needsFix = false;
    _fixKind = null;
    final Completer<bool>? waiter = _fixWaiter;
    _fixWaiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete(true);
    }
    notifyListeners();
  }

  Future<void> _waitForFix(String kind, String message) async {
    _needsFix = true;
    _fixKind = kind;
    _fixWaiter = Completer<bool>();
    _progress = _progress?.copyWith(message: message);
    notifyListeners();
    final bool carryOn = await _fixWaiter!.future;
    _needsFix = false;
    _fixKind = null;
    _fixWaiter = null;
    if (!carryOn) {
      _cancelled = true;
      throw const _Stopped();
    }
    _progress = _progress?.copyWith(message: 'Continuing sync');
    notifyListeners();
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
  ///
  /// The signed-in page in the built-in browser is the first source. The
  /// saved session name is the fallback. A name typed in a setting is never
  /// trusted until a bookmarks page for it loads.
  Future<String?> signedInUsername() async {
    final Ao3PageSource source = _source;
    if (source is WebViewPageSource) {
      final String? shown = await source.signedInUsername();
      if (shown != null && shown.isNotEmpty) {
        return shown;
      }
    }
    final Ao3Session? session = await _sessionStore.load();
    final String name = session?.username?.trim() ?? '';
    return name.isEmpty ? null : name;
  }

  /// Checks that a typed AO3 name opens a bookmarks page, then saves it to the
  /// session so automatic import can use it. Returns false when it does not.
  Future<bool> verifyAndSaveUsername(String typed) async {
    final String name = typed.trim();
    if (name.isEmpty) {
      return false;
    }
    try {
      final String html = await _readPage(Ao3Urls.bookmarkPage(name, 1));
      final ParsedBookmarkPage parsed =
          _parser.parseBookmarkPage(html, page: 1);
      if (parsed.needsSignIn || parsed.notFound || parsed.isError) {
        return false;
      }
      // The page header must show the typed name. This stops a typo that
      // happens to be another real AO3 user from being saved as my name.
      final String? shownName = Ao3Identity.usernameFromPage(html);
      if (shownName != null && shownName.toLowerCase() != name.toLowerCase()) {
        return false;
      }
      final Ao3Session? old = await _sessionStore.load();
      await _sessionStore.save(Ao3Session(
        cookie: (old?.cookie.trim().isNotEmpty ?? false)
            ? old!.cookie
            : 'built-in-browser',
        username: name,
        savedAt: old?.savedAt ?? DateTime.now(),
        lastCheckedAt: DateTime.now(),
      ));
      return true;
    } on Object {
      return false;
    }
  }

  /// Shows the signed-in browser after a failed run that does not wait for
  /// Fix it. Blocked and rate-limited pages never show it: that full-screen
  /// browser has no close button.
  Future<void> _presentBrowser() async {
    final Ao3PageSource source = _source;
    if (source is WebViewPageSource) {
      await source.presentBrowser();
    }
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

  /// When a full check last finished. The weekly check uses this.
  Future<DateTime?> lastFullCheckAt() => _syncDao.lastFullCheckAt();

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

  /// Reads bookmark pages and work pages, using the chosen pages-per-import
  /// amount. A saved position is continued from its bookmark.
  Future<SyncOutcome> importAll() async {
    final ImportPositionStore positions = ImportPositionStore(_settingsDao);
    final ImportPosition? own = await positions.load('own');
    final bool legacyStarted =
        (await BookmarkImportStore(_settingsDao).load()).started;
    if (_settings.pagesPerImport > 0 || (own != null && !legacyStarted)) {
      return _run(
        SyncKind.importAll,
        (_Run run) => _workPagedImport(
          run,
          sourceKey: 'own',
          maxPages:
              _settings.pagesPerImport <= 0 ? null : _settings.pagesPerImport,
          startOver: own?.finished ?? false,
        ),
      );
    }
    return _run(SyncKind.importAll, _workImport);
  }

  /// Imports bookmark pages and no fic detail pages. The first-time guide
  /// uses this when I choose "Only bookmarks".
  Future<SyncOutcome> importBookmarksOnly() async {
    final ImportPositionStore positions = ImportPositionStore(_settingsDao);
    final ImportPosition? own = await positions.load('own');
    final bool legacyStarted =
        (await BookmarkImportStore(_settingsDao).load()).started;
    if (_settings.pagesPerImport > 0 || (own != null && !legacyStarted)) {
      return _run(
        SyncKind.bookmarksOnly,
        (_Run run) => _workPagedImport(
          run,
          sourceKey: 'own',
          maxPages:
              _settings.pagesPerImport <= 0 ? null : _settings.pagesPerImport,
          startOver: own?.finished ?? false,
          readWorkPages: false,
        ),
      );
    }
    return _run(SyncKind.bookmarksOnly, _workBookmarksOnly);
  }

  /// The side rail and Home button use this while my import has pages left.
  Future<SyncOutcome> continueImport() async {
    final ImportPosition? own =
        await ImportPositionStore(_settingsDao).loadOwnPending();
    return _run(
      SyncKind.importAll,
      (_Run run) => _workPagedImport(
        run,
        sourceKey: 'own',
        maxPages:
            _settings.pagesPerImport <= 0 ? null : _settings.pagesPerImport,
        startOver: own == null,
      ),
    );
  }

  /// Imports the chosen number of new bookmark pages, or all remaining pages
  /// when the setting is All.
  Future<SyncOutcome> importNextPages() {
    final int amount = _settings.pagesPerImport;
    return _run(
      SyncKind.importAll,
      (_Run run) => _workPagedImport(
        run,
        sourceKey: 'own',
        maxPages: amount <= 0 ? null : amount,
      ),
    );
  }

  /// Imports every remaining bookmark page, whatever the chosen amount is.
  Future<SyncOutcome> importAllRemaining() => _run(
        SyncKind.importAll,
        (_Run run) => _workPagedImport(run, sourceKey: 'own'),
      );

  /// Starts at page 1 again. Nothing already imported is deleted.
  Future<SyncOutcome> startImportOver() {
    final int amount = _settings.pagesPerImport;
    return _run(
      SyncKind.importAll,
      (_Run run) => _workPagedImport(
        run,
        sourceKey: 'own',
        maxPages: amount <= 0 ? null : amount,
        startOver: true,
      ),
    );
  }

  /// Jumps to [page] and imports from there. Pages before it may be skipped.
  Future<SyncOutcome> jumpImportToPage(int page) async {
    if (page < 1) {
      return const SyncOutcome(
        kind: SyncKind.importAll,
        error: 'Choose a page number of 1 or more.',
      );
    }
    final int amount = _settings.pagesPerImport;
    return _run(
      SyncKind.importAll,
      (_Run run) => _workPagedImport(
        run,
        sourceKey: 'own',
        maxPages: amount <= 0 ? null : amount,
        jumpToPage: page,
      ),
    );
  }

  /// A short sync, or a full one that also catches edits and removals.
  Future<SyncOutcome> syncNow({bool full = false}) {
    if (full) {
      return _run(SyncKind.full, _workImport);
    }
    return _run(SyncKind.routine, _workUnified);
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

  /// Called after a successful sync or a pause when fics still need my status
  /// choice: untagged fics from this run and Pending fics already in the
  /// library. Start-up uses this to offer a status choice for each fic. The
  /// callback runs after the sync is recorded and must return quickly.
  void Function(SyncOutcome outcome)? onStatusChoice;

  Future<SyncOutcome> _run(
    SyncKind kind,
    Future<void> Function(_Run run) body, {
    bool obeysNetworkRules = true,
  }) async {
    if (_running) {
      // A new outcome, never the last run's: the screen must not show the
      // earlier result as if this tap made it.
      return SyncOutcome(kind: kind, error: 'A sync is already running.');
    }
    // The run is claimed before the first wait, so a quick second tap cannot
    // start a second run while the Wi-Fi check is still going.
    _running = true;
    // A block is obeyed before anything is read. The app says when it may try
    // again instead of holding this run for up to 8 hours. Saved pages use no
    // network, so AO3 wait rules do not apply to them.
    final RequestGate? gate = obeysNetworkRules ? gateOf(_source) : null;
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
    final Future<bool> Function()? wifiCheck =
        obeysNetworkRules ? isOnWifi : null;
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
    _activeRun = run;
    await _loadAnswered(run);
    int? runId;
    SyncOutcome outcome;
    bool afterFix = false;
    while (true) {
      try {
        if (runId == null) {
          // Inside the try, so a database that cannot record the run ends the
          // run here instead of leaving it marked as running until a restart.
          runId = await _syncDao.startRun(kind);
          await _backupBefore(run);
        }
        await body(run);
        outcome = run.toOutcome();
        break;
      } on Ao3NeedsSignIn {
        if (awaitFix) {
          try {
            await _waitForFix('signIn',
                'Sign in to AO3. Sync will continue by itself after you sign in.');
            afterFix = true;
            continue;
          } on _Stopped {
            outcome = run.toOutcome(wasStopped: true);
            break;
          }
        }
        await _presentBrowser();
        outcome = run.toOutcome(signIn: true);
        break;
      } on _Stopped {
        outcome = run.toOutcome(wasStopped: true);
        break;
      } on Ao3Challenge catch (error) {
        // Nothing is flagged on a check page: the library stays as it is.
        if (awaitFix) {
          try {
            await _waitForFix(
                'check',
                'AO3 needs a quick check in the browser. Finish it there, '
                    'then sync will continue by itself.');
            afterFix = true;
            continue;
          } on _Stopped {
            outcome = run.toOutcome(wasStopped: true);
            break;
          }
        }
        await _presentBrowser();
        outcome = run.toOutcome(
          error: 'AO3 asked for a browser check, so the app stopped. Open AO3 '
                  'in the app and finish the check. ${error.message ?? ''}'
              .trim(),
        );
        break;
      } on Ao3Blocked {
        // A block is not a missing fic: every work stays as it is.
        outcome = run.toOutcome(
          error: 'AO3 refused this request. The app will wait longer before it '
              'tries again. Nothing was changed.',
        );
        break;
      } on Ao3SessionLimit catch (error) {
        outcome = run.toOutcome(
          error: 'This app session reached its limit of ${error.limit} AO3 '
              'requests. Nothing was changed. Open Fic Tracker again to start a '
              'new session.',
        );
        break;
      } on Ao3RateLimited catch (error) {
        outcome = run.toOutcome(
          error: 'AO3 asked the app to slow down. Try again later. '
                  '${error.message ?? ''}'
              .trim(),
        );
        break;
      } on Ao3NotFound catch (error) {
        outcome = run.toOutcome(
          error: 'AO3 did not show the page the app asked for. Nothing was '
              'changed.${error.url == null ? '' : ' (${error.url})'}',
        );
        break;
      } on Ao3NetworkError catch (error) {
        outcome = run.toOutcome(error: error.message);
        break;
      } on Ao3ParseException catch (error) {
        outcome = run.toOutcome(error: error.message);
        break;
      } on Object catch (error) {
        outcome = run.toOutcome(error: '$error');
        break;
      }
    }
    if (afterFix) {
      run.message = run.message ?? 'Sync continued after the AO3 check.';
    }
    await _forgetAnsweredRemoved(run);
    await _finishBatch(run);
    run.needsSignIn = outcome.needsSignIn;
    run.stopped = outcome.stopped;

    final bool pausedAtEnd = _paused && !_cancelled;
    final String runState = pausedAtEnd
        ? 'paused'
        : outcome.needsSignIn || outcome.error != null
            ? 'failed'
            : outcome.stopped
                ? 'stopped'
                : 'done';
    if (outcome.error == null &&
        !outcome.needsSignIn &&
        (run.pagesRead > 0 || run.worksSeen > 0 || run.changes.isNotEmpty)) {
      try {
        await SyncReportStore(_settingsDao).add(buildSyncReport(
          kind: kind,
          startedAt: run.startedAt,
          finishedAt: outcome.finishedAt ?? DateTime.now(),
          worksSeen: outcome.worksSeen,
          worksNew: outcome.worksNew,
          worksChanged: outcome.worksChanged,
          worksFlagged: outcome.worksFlagged,
          pagesRead: outcome.pagesRead,
          changes: run.changes,
          health: SyncHealthReport(
            pages: run.healthPages,
            ao3Count: run.healthAo3Count,
            totalFound: run.worksSeen,
            totalWithTags: run.bookmarksWithTags,
            unreadablePages: run.unreadablePages,
            unreadableWorkPages: run.unreadableWorkPages,
            problems: run.problems,
            wholeList: run.wholeList,
            positionText: run.positionText,
          ),
          state: runState,
          worksSkipped: outcome.worksSkipped,
        ));
      } on Object {
        // A report is a record. A failure to write it does not change the run.
      }
    }
    if (runState == 'done') {
      try {
        await SyncCheckpointStore(_settingsDao).clear();
      } on Object {
        // A stale checkpoint only means the next run reads a little more.
      }
    }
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
            worksSkipped: outcome.worksSkipped,
            bookmarksWithTags: outcome.bookmarksWithTags,
            noticesMade: outcome.noticesMade,
            pagesRead: outcome.pagesRead,
            untaggedWorkIds: outcome.untaggedWorkIds,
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
        await _syncDao.finishRun(
          runId,
          state: finalOutcome.paused
              ? 'paused'
              : finalOutcome.needsSignIn || finalOutcome.error != null
                  ? 'failed'
                  : finalOutcome.stopped
                      ? 'stopped'
                      : 'done',
          pagesRead: finalOutcome.pagesRead,
          worksSeen: finalOutcome.worksSeen,
          worksNew: finalOutcome.worksNew,
          worksChanged: finalOutcome.worksChanged,
          worksFlagged: finalOutcome.worksFlagged,
          worksSkipped: finalOutcome.worksSkipped,
          noticesMade: finalOutcome.noticesMade,
          error: finalOutcome.error,
        );
      } on Object {
        // The history line is a record, not a promise. A failure to write it
        // must not turn a finished sync into an error.
      }
    }
    // Offer a status choice after every run that may have left Pending fics,
    // including a stopped or failed run that saved some fics first. Another
    // user's public bookmarks are not my own, so they do not ask about mine.
    if (run.source != WorkSources.ao3Public) {
      await _offerStatusChoices(finalOutcome);
    }
    _activeRun = null;
    return finalOutcome;
  }

  /// Offers the status chooser for fics that still need a choice: the untagged
  /// fics from [outcome] and every Pending fic in the library that has no
  /// answer yet. Answered fics are left out.
  Future<void> _offerStatusChoices(
    SyncOutcome outcome, {
    bool fromPause = false,
  }) async {
    final void Function(SyncOutcome)? statusChoice = onStatusChoice;
    if (statusChoice == null) {
      return;
    }
    // The sync may have resumed, finished or stopped while the pause offer was
    // loading. In that case the end-of-run offer takes over.
    if (fromPause && (!_running || !_paused || _activeRun == null)) {
      return;
    }
    // A short sync or one page import does not read older pages, so it must
    // not skip a Pending fic that still needs my choice.
    final Set<int> candidates = <int>{...outcome.untaggedWorkIds};
    try {
      candidates.addAll(await _workDao.idsFor(
        const WorkQuery(statuses: <ReadingStatus>{ReadingStatus.pending}),
      ));
    } on Object {
      // The fics from this outcome are still offered.
    }
    List<int> open = candidates.toList(growable: false);
    try {
      final Set<int> answeredNow =
          await StatusChoiceStore(_settingsDao).answered();
      open = open
          .where((int id) => !answeredNow.contains(id))
          .toList(growable: false);
    } on Object {
      // Show the choice for every fic in the list.
    }
    if (open.isEmpty) {
      return;
    }
    final List<int> before = outcome.untaggedWorkIds;
    final bool same =
        open.length == before.length && open.every(before.contains);
    final SyncOutcome offered = same ? outcome : _withUntagged(outcome, open);
    try {
      statusChoice(offered);
    } on Object {
      // A problem showing the status choice does not change the sync.
    }
  }

  /// A copy of [outcome] with only the still-open status choices.
  static SyncOutcome _withUntagged(SyncOutcome outcome, List<int> ids) {
    return SyncOutcome(
      kind: outcome.kind,
      needsSignIn: outcome.needsSignIn,
      stopped: outcome.stopped,
      paused: outcome.paused,
      error: outcome.error,
      message: outcome.message,
      worksSeen: outcome.worksSeen,
      worksNew: outcome.worksNew,
      worksChanged: outcome.worksChanged,
      worksFlagged: outcome.worksFlagged,
      worksSkipped: outcome.worksSkipped,
      bookmarksWithTags: outcome.bookmarksWithTags,
      noticesMade: outcome.noticesMade,
      pagesRead: outcome.pagesRead,
      untaggedWorkIds: ids,
      startedAt: outcome.startedAt,
      finishedAt: outcome.finishedAt,
    );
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

  /// Starts a new import batch and remembers it on the run.
  Future<void> _startBatch(
    _Run run, {
    required String source,
    required String label,
  }) async {
    run.source = source;
    run.label = label;
    if (run.batchId != null) {
      return;
    }
    final SampleRemovalService? removal = _removal;
    if (removal == null) {
      return;
    }
    try {
      run.batchId = await removal.startBatch(source: source, label: label);
    } on Object {
      run.batchId = null;
    }
  }

  Future<void> _finishBatch(_Run run) async {
    final int? id = run.batchId;
    final SampleRemovalService? removal = _removal;
    if (id == null || removal == null) {
      return;
    }
    try {
      await removal.finishBatch(id, total: run.worksNew);
    } on Object {
      // A missing finish stamp must not turn a finished import into an error.
    }
  }

  /// A full import: every bookmark page, then every work page.
  Future<void> _workImport(_Run run) async {
    await _startBatch(run,
        source: WorkSources.ao3Import, label: 'AO3 bookmarks');
    final SyncCheckpointStore checkpoints = SyncCheckpointStore(_settingsDao);
    SyncCheckpoint? saved = await checkpoints.load();
    if (saved == null || !saved.isWorks) {
      if (saved == null) {
        await checkpoints.save(const SyncCheckpoint(phase: 'bookmarks'));
      }
      await _readBookmarkList(run,
          allPages: true, resume: true, trackPosition: true);
      run.wholeList = true;
      await ImportPositionStore(_settingsDao).clear('own');
      _importPosition = null;
      await checkpoints.save(const SyncCheckpoint(phase: 'works'));
    }
    run.wholeList = true;
    _setProgressEta(SyncPhase.readingWorks, 0, 0, 'Checking fic details');
    await _readWorkPages(run,
        limit: run.worksSeen + 1, wipOnly: false, resume: true);
    if (_settings.checkFollowedAuthors) {
      await _workAuthors(run);
    }
  }

  /// One Sync tap: new bookmarks (stop at the first unchanged page), followed
  /// WIPs for new chapters, and a small batch of fics to look for removals.
  Future<void> _workUnified(_Run run) async {
    await _startBatch(run, source: WorkSources.ao3Import, label: 'AO3 sync');
    final SyncCheckpointStore checkpoints = SyncCheckpointStore(_settingsDao);
    SyncCheckpoint? saved = await checkpoints.load();
    if (saved == null || !saved.isWorks) {
      if (saved == null) {
        await checkpoints.save(const SyncCheckpoint(phase: 'bookmarks'));
      }
      await _readBookmarkList(
        run,
        allPages: false,
        stopWhenNoNew: true,
        maxPages: routineMaxPages,
        resume: true,
        smartStop: true,
      );
      await checkpoints.save(const SyncCheckpoint(phase: 'works'));
    }
    _setProgressEta(
        SyncPhase.readingWorks, 0, 0, 'Checking fics for new chapters');
    await _readWorkPages(run,
        limit: routineWorkBatch,
        wipOnly: true,
        resume: true,
        rotatingFinished: true);
    if (_settings.checkFollowedAuthors) {
      await _workAuthors(run);
    }
  }

  /// First import with "Only bookmarks": every bookmark page, no fic pages.
  Future<void> _workBookmarksOnly(_Run run) async {
    await _startBatch(run,
        source: WorkSources.ao3Import, label: 'AO3 bookmarks');
    await _readBookmarkList(run,
        allPages: true, resume: true, trackPosition: true);
    run.wholeList = true;
    await ImportPositionStore(_settingsDao).clear('own');
    _importPosition = null;
  }

  /// Imports the public bookmarks of another AO3 user. The caller confirms
  /// first, and the batch label says clearly whose bookmarks these are.
  Future<SyncOutcome> importPublicBookmarks(
    String username, {
    String? pseud,
  }) async {
    final String cleanUser = username.trim();
    final String? cleanPseud =
        (pseud ?? '').trim().isEmpty ? null : pseud!.trim();
    if (cleanUser.isEmpty) {
      return const SyncOutcome(
        kind: SyncKind.importAll,
        error: 'Type the AO3 user name to import public bookmarks.',
      );
    }
    final String sourceKey = cleanPseud == null
        ? 'user:${cleanUser.toLowerCase()}'
        : 'pseud:${cleanUser.toLowerCase()}/${cleanPseud.toLowerCase()}';
    final ImportPosition? saved =
        await ImportPositionStore(_settingsDao).load(sourceKey);
    if (_settings.pagesPerImport > 0 || saved != null) {
      return _run(
        SyncKind.importAll,
        (_Run run) => _workPagedImport(
          run,
          sourceKey: sourceKey,
          maxPages:
              _settings.pagesPerImport <= 0 ? null : _settings.pagesPerImport,
          startOver: saved?.finished ?? false,
          asUser: cleanUser,
          pseud: cleanPseud,
          publicOnly: true,
          readWorkPages: false,
        ),
      );
    }
    return _run(SyncKind.importAll, (_Run run) async {
      final String label = cleanPseud == null
          ? 'Public bookmarks of $cleanUser (someone else)'
          : 'Public bookmarks of $cleanUser / $cleanPseud (someone else)';
      await _startBatch(run, source: WorkSources.ao3Public, label: label);
      await _readBookmarkList(
        run,
        allPages: true,
        asUser: cleanUser,
        pseud: cleanPseud,
        publicOnly: true,
      );
    });
  }

  /// Tries again after a temporary network error, with longer waits each time.
  Future<T> _retryNet<T>(Future<T> Function() call) async {
    for (int attempt = 0;; attempt++) {
      try {
        return await call();
      } on Ao3NetworkError {
        if (attempt >= retryDelays.length) {
          rethrow;
        }
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
  }

  /// How long still to go, in plain words. Each request waits at least the
  /// AO3 gap, so this is a fair guess.
  static String _eta(int done, int total) {
    if (total <= 0 || done >= total) {
      return '';
    }
    final int seconds = (total - done) * RequestGate.kMinimumGap.inSeconds;
    if (seconds < 60) {
      return 'Less than a minute left.';
    }
    final int minutes = (seconds / 60).round();
    return 'About $minutes minute${minutes == 1 ? '' : 's'} left.';
  }

  void _setProgressEta(SyncPhase phase, int done, int total, String lead) {
    final String eta = _eta(done, total);
    _setProgress(phase, done, total, eta.isEmpty ? lead : '$lead. $eta');
  }

  /// Reads [uri] in the signed-in browser when the source can show pages.
  Future<String> _readPage(Uri uri) {
    final Ao3PageSource source = _source;
    return _retryNet<String>(() {
      if (source is Ao3ShownPageSource) {
        return (source as Ao3ShownPageSource).shownPage(uri);
      }
      return source.page(uri);
    });
  }

  Future<void> _readBookmarkList(
    _Run run, {
    required bool allPages,
    bool stopWhenNoNew = false,
    int? maxPages,
    bool resume = false,
    String? asUser,
    String? pseud,
    bool publicOnly = false,
    bool smartStop = false,
    bool trackPosition = false,
  }) async {
    final BookmarkImportStore store = BookmarkImportStore(_settingsDao);
    final ImportPositionStore positionStore = ImportPositionStore(_settingsDao);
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
    final int firstTrackedPage = page;
    int? totalPages = resume && saved.started ? saved.totalPages : null;
    if (resume && saved.started) {
      // In the same run (after Fix it) these pages are already counted. A new
      // run that resumes an older stopped import counts them fresh.
      final bool alreadyCounted =
          run.healthPages.any((SyncHealthPage page) => page.page == saved.page);
      if (!alreadyCounted) {
        run.worksSeen += saved.seen;
        run.bookmarksWithTags += saved.withTags;
      }
    }
    final String username = asUser ?? await _requireUsername();
    final String whose =
        publicOnly ? "$username's public bookmarks" : 'your bookmarks';
    int? ao3SaidTotal;
    String lastHtml = '';
    while (true) {
      await _checkpoint();
      final String progress = totalPages == null
          ? 'Reading $whose, page $page'
          : 'Reading $whose, page $page of $totalPages';
      _setProgressEta(
          SyncPhase.readingList, page - 1, totalPages ?? 0, '$progress.');
      final String html = await _readPage(
        Ao3Urls.bookmarkPage(username, page, pseud: pseud),
      );
      lastHtml = html;
      run.pagesRead++;
      final ParsedBookmarkPage parsed =
          _parser.parseBookmarkPage(html, page: page);
      if (parsed.isChallenge) {
        _noteUnreadable(run, page, 'browser check');
        await _saveProblemPage(
          html,
          page: page,
          reason: 'challenge',
          username: username,
        );
        throw const Ao3Challenge();
      }
      if (parsed.isBlocked) {
        _noteUnreadable(run, page, 'AO3 refused the page');
        await _saveProblemPage(
          html,
          page: page,
          reason: 'blocked',
          username: username,
        );
        throw const Ao3Blocked();
      }
      if (parsed.isRateLimited) {
        _noteUnreadable(run, page, 'AO3 asked to slow down');
        await _saveProblemPage(
          html,
          page: page,
          reason: 'rate-limit',
          username: username,
        );
        gateOf(_source)?.recordBlock(
          reason: 'AO3 asked the app to try again later',
          askedWait: const Duration(seconds: 60),
        );
        throw const Ao3RateLimited(
          message: 'AO3 asked the app to try again later.',
        );
      }
      if (parsed.isAdultNotice || parsed.isError) {
        _noteUnreadable(run, page, 'warning or problem page');
        await _saveProblemPage(
          html,
          page: page,
          reason: 'special-page',
          username: username,
        );
        throw const Ao3ParseException(
          'AO3 showed a warning or problem page instead of bookmarks. The '
          'import stopped. Nothing was changed, and no fic was flagged or '
          'deleted.',
        );
      }
      if (parsed.needsSignIn) {
        _noteUnreadable(run, page, 'sign-in page');
        await _saveProblemPage(
          html,
          page: page,
          reason: 'sign-in',
          username: username,
        );
        throw const Ao3NeedsSignIn();
      }
      if (parsed.notFound) {
        _noteUnreadable(run, page, 'bookmarks page not found');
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
        _noteUnreadable(run, page, 'empty page with bookmarks expected');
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
      ao3SaidTotal = parsed.totalBookmarks ?? ao3SaidTotal;
      run.healthAo3Count = ao3SaidTotal;
      final int foundOnPage = parsed.bookmarks.length;
      final int tagsOnPage = parsed.bookmarks
          .where((ParsedBookmark b) =>
              b.bookmarkTags.any((String t) => t.trim().isNotEmpty))
          .length;
      run.healthPages.add(SyncHealthPage(
        page: page,
        found: foundOnPage,
        withTags: tagsOnPage,
      ));
      bool sawProjected = false;
      bool cachedPage = false;
      Map<String, dynamic> cache = const <String, dynamic>{};
      if (smartStop && !publicOnly) {
        cache = await _loadPageCache();
        final String key = '${username.toLowerCase()}:$page';
        final String fingerprint = _pageFingerprint(
            parsed.bookmarks, parsed.totalPages, parsed.totalBookmarks);
        cachedPage = cache[key] == fingerprint;
        if (!cachedPage) {
          for (final ParsedBookmark bookmark in parsed.bookmarks) {
            await _checkpoint();
            sawProjected = await _saveBookmark(run, bookmark) || sawProjected;
            run.worksSeen++;
          }
          cache[key] = fingerprint;
          await _savePageCache(cache);
        } else {
          run.worksSeen += parsed.bookmarks.length;
          run.bookmarksWithTags += tagsOnPage;
        }
      } else {
        for (final ParsedBookmark bookmark in parsed.bookmarks) {
          await _checkpoint();
          sawProjected = await _saveBookmark(run, bookmark) || sawProjected;
          run.worksSeen++;
        }
      }
      _setProgressEta(
        SyncPhase.readingList,
        page,
        totalPages ?? 0,
        '${totalPages == null ? 'Reading $whose, page $page' : 'Reading $whose, page $page of $totalPages'}.',
      );
      if (parsed.bookmarks.isEmpty) {
        if (resume) {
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
      if (trackPosition && parsed.bookmarks.isNotEmpty) {
        final ParsedBookmark lastBookmark = parsed.bookmarks.last;
        final String? bookmarkId =
            (lastBookmark.bookmarkId ?? '').trim().isNotEmpty
                ? lastBookmark.bookmarkId!.trim()
                : lastBookmark.ao3Id;
        if (bookmarkId != null && bookmarkId.isNotEmpty) {
          final ImportPosition tracked = ImportPosition(
            sourceKey: 'own',
            lastBookmarkId: bookmarkId,
            lastBookmarkDate: lastBookmark.bookmarkedAt,
            lastPage: page,
            totalPages: totalPages,
            runDate: DateTime.now(),
            chunkStartPage: firstTrackedPage,
            pagesImported: page,
          );
          await positionStore.save(tracked);
          _importPosition = tracked;
        }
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
      // A short sync ends by design after a few pages or at the first
      // unchanged page. That is not a stopped run, so the next sync starts
      // again at page 1.
      if (!allPages && maxPages != null && page >= maxPages) {
        if (resume) {
          await store.clear();
        }
        break;
      }
      if (stopWhenNoNew && !sawProjected) {
        if (resume) {
          await store.clear();
        }
        break;
      }
      page++;
    }
    // Compare what the app found with AO3's own count. A mismatch never
    // removes or flags anything: it is told in plain words and the last page
    // is saved locally (redacted) so it can be diagnosed.
    // A routine sync reads only the first page or two, so its total is not
    // comparable with AO3's count for the whole list.
    if (allPages && ao3SaidTotal != null && run.worksSeen != ao3SaidTotal) {
      run.problems.add('Found ${run.worksSeen} bookmarks but AO3 says '
          '$ao3SaidTotal.');
      run.message = 'Done: ${run.worksSeen} bookmarks read, '
          '${run.bookmarksWithTags} with bookmark tags. Found '
          '${run.worksSeen} bookmarks but AO3 says $ao3SaidTotal. Nothing was '
          'removed or flagged. The last page was saved locally for diagnosis.';
      await _saveProblemPage(
        lastHtml,
        page: totalPages ?? page,
        reason: 'count-mismatch',
        username: username,
      );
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
    if (parsed.isChallenge) {
      throw const Ao3Challenge();
    }
    if (parsed.isBlocked) {
      throw const Ao3Blocked();
    }
    if (parsed.isRateLimited) {
      gateOf(_source)?.recordBlock(
        reason: 'AO3 asked the app to try again later',
        askedWait: const Duration(seconds: 60),
      );
      throw const Ao3RateLimited(
        message: 'AO3 asked the app to try again later.',
      );
    }
    if (parsed.isAdultNotice || parsed.isError) {
      throw const Ao3ParseException(
        'AO3 showed a warning or problem page instead of bookmarks. Nothing '
        'was changed.',
      );
    }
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
    await _loadAnswered(run);
    await _startBatch(
      run,
      source: WorkSources.ao3Import,
      label: 'Page-by-page import (page $page)',
    );

    try {
      for (final ParsedBookmark bookmark in parsed.bookmarks) {
        await _saveBookmark(run, bookmark);
      }
    } finally {
      await _finishBatch(run);
    }
    await _forgetAnsweredRemoved(run);
    // Offer a status choice now, so these fics are not left Pending until the
    // next full sync.
    await _offerStatusChoices(run.toOutcome());
    return PageImportResult(
      page: page,
      seen: parsed.bookmarks.length,
      added: run.worksNew,
      totalPages: parsed.totalPages,
      withTags: run.bookmarksWithTags,
    );
  }

  /// Imports checked saved HTML pages with the same parser and merge as live
  /// import. The caller previews the plan first. Nothing on AO3 is requested.
  Future<SyncOutcome> importSavedPages(SavedPagesPlan plan) async {
    if (!plan.hasAccepted) {
      return const SyncOutcome(
        kind: SyncKind.importAll,
        error: 'No AO3 bookmarks pages were chosen to import.',
      );
    }
    return _run(SyncKind.importAll, (_Run run) async {
      final SavedPagePreview first = plan.accepted.first;
      final SavedPagePreview last = plan.accepted.last;
      final String? userName = first.username ?? last.username;
      final String? pseud = first.pseud ?? last.pseud;
      final String pagesPart = '${first.pageNumber}-${last.pageNumber}-'
          '${plan.accepted.length}-${plan.totalBookmarks ?? ''}';
      final String sourceKey = userName == null
          ? 'saved:local:$pagesPart'
          : 'saved:${userName.toLowerCase()}'
              '${pseud == null ? '' : '/${pseud.toLowerCase()}'}:$pagesPart';
      final ImportPositionStore positions = ImportPositionStore(_settingsDao);
      final int amount = _settings.pagesPerImport;
      ImportPosition? saved = await positions.load(sourceKey);
      if (saved != null && saved.finished) {
        await positions.clear(sourceKey);
        saved = null;
      }
      await _startBatch(
        run,
        source: WorkSources.savedPage,
        label: 'Saved pages (${plan.accepted.length} pages)',
      );
      final int lastSavedPage = saved?.lastPage ?? 0;
      final List<SavedPagePreview> pages = <SavedPagePreview>[
        for (final SavedPagePreview preview in plan.accepted)
          if (preview.pageNumber > lastSavedPage) preview,
      ];
      int processed = 0;
      String? lastBookmarkId = saved?.lastBookmarkId;
      DateTime? lastBookmarkDate = saved?.lastBookmarkDate;
      int lastPage = lastSavedPage;
      int? chunkStart;
      int pagesImported = saved?.pagesImported ?? 0;
      bool finished = false;
      for (final SavedPagePreview preview in pages) {
        if (amount > 0 && processed >= amount) {
          break;
        }
        await _checkpoint();
        final int index = processed + 1;
        _setProgress(
          SyncPhase.readingList,
          index - 1,
          pages.length,
          'Reading saved page ${preview.pageNumber} of '
          '${plan.accepted.last.pageNumber} (${preview.bookmarkCount} found, '
          '${preview.withTags} with bookmark tags)',
        );
        final ParsedBookmarkPage? parsed = preview.parsed;
        if (parsed == null || parsed.isSpecialPage) {
          continue;
        }
        for (final ParsedBookmark bookmark in parsed.bookmarks) {
          await _checkpoint();
          if (await _isBookmarkKnown(bookmark)) {
            run.worksSkipped++;
          } else {
            await _saveBookmark(
              run,
              bookmark,
              source: WorkSources.savedPage,
            );
            run.worksSeen++;
          }
          final String? key = _bookmarkKey(bookmark);
          if (key != null) {
            lastBookmarkId = key;
            lastBookmarkDate = bookmark.bookmarkedAt ?? lastBookmarkDate;
          }
        }
        processed++;
        run.pagesRead++;
        pagesImported++;
        lastPage = preview.pageNumber;
        chunkStart ??= preview.pageNumber;
        final ImportPosition next = ImportPosition(
          sourceKey: sourceKey,
          lastBookmarkId: lastBookmarkId,
          lastBookmarkDate: lastBookmarkDate,
          lastPage: lastPage,
          totalPages: last.totalPages ?? last.pageNumber,
          runDate: DateTime.now(),
          chunkStartPage: chunkStart,
          pagesImported: pagesImported,
        );
        await positions.save(next);
      }
      finished = pages.isEmpty ||
          processed >= pages.length ||
          lastPage >= (last.totalPages ?? last.pageNumber);
      if (finished) {
        await positions.save(ImportPosition(
          sourceKey: sourceKey,
          lastBookmarkId: lastBookmarkId,
          lastBookmarkDate: lastBookmarkDate,
          lastPage: lastPage,
          totalPages: last.totalPages ?? last.pageNumber,
          runDate: DateTime.now(),
          chunkStartPage: chunkStart ?? lastPage,
          finished: true,
          pagesImported: pagesImported,
        ));
      }
      final int found = run.worksSeen;
      final int? said = plan.totalBookmarks;
      final int? lastTotalPages = plan.accepted.last.totalPages;
      final bool wholeList = plan.accepted.first.pageNumber == 1 &&
          plan.missingPages.isEmpty &&
          (lastTotalPages == null ||
              plan.accepted.last.pageNumber >= lastTotalPages);
      run.wholeList = wholeList && finished;
      run.allowMissingCheck = run.wholeList;
      if (finished) {
        run.message = 'Import finished.';
      } else {
        run.message = importProgressText(
          ImportPosition(
            sourceKey: sourceKey,
            lastBookmarkId: lastBookmarkId,
            lastPage: lastPage,
            totalPages: last.totalPages ?? last.pageNumber,
            chunkStartPage: chunkStart ?? lastPage,
            pagesImported: pagesImported,
          ),
          libraryCount: await _workDao.count(const WorkQuery()),
        );
      }
      run.positionText = run.message;
      if (run.wholeList && said != null && found != said) {
        run.message = 'Done: $found bookmarks read, '
            '${run.bookmarksWithTags} with bookmark tags. Found $found '
            'bookmarks in the saved pages but AO3 says $said. Nothing was '
            'removed or flagged.';
      }
    }, obeysNetworkRules: false);
  }

  /// Imports bookmark pages in the fixed date-bookmarked order, at most
  /// [maxPages] new pages (null means all remaining pages).
  Future<void> _workPagedImport(
    _Run run, {
    required String sourceKey,
    int? maxPages,
    bool startOver = false,
    int? jumpToPage,
    String? asUser,
    String? pseud,
    bool publicOnly = false,
    bool readWorkPages = true,
  }) async {
    final String username = asUser ?? await _requireUsername();
    final String label = publicOnly
        ? (pseud == null
            ? 'Public bookmarks of $username (someone else)'
            : 'Public bookmarks of $username / $pseud (someone else)')
        : 'AO3 bookmarks';
    await _startBatch(
      run,
      source: publicOnly ? WorkSources.ao3Public : WorkSources.ao3Import,
      label: label,
    );
    final ImportPositionStore positions = ImportPositionStore(_settingsDao);
    ImportPosition? pos = (startOver || jumpToPage != null)
        ? null
        : await positions.load(sourceKey);
    if (startOver || jumpToPage != null) {
      await positions.clear(sourceKey);
    }
    String? recoveryNote;
    if (pos != null && !await _positionMatchesLibrary(pos)) {
      await positions.clear(sourceKey);
      pos = null;
      recoveryNote = 'The saved import position could not be checked against '
          'your library. The app started again from page 1 so nothing is '
          'skipped.';
    }
    if (pos != null && pos.finished) {
      await positions.clear(sourceKey);
      pos = null;
    }
    final bool resuming = pos != null && pos.started;
    final String? targetSavedId = resuming ? pos.lastBookmarkId : null;
    int? totalPages = resuming ? pos.totalPages : null;
    String? lastBookmarkId = resuming ? pos.lastBookmarkId : null;
    DateTime? lastBookmarkDate = resuming ? pos.lastBookmarkDate : null;
    int lastPage = resuming ? pos.lastPage : 0;
    bool completePass = jumpToPage == null || jumpToPage <= 1;
    if (resuming) {
      completePass = pos.completePass;
    }
    bool topPending = resuming && pos.topPending;
    int topPage = resuming ? pos.topPage : 0;
    String? topLastBookmarkId = resuming ? pos.topLastBookmarkId : null;
    final List<String> topSeenIds = <String>[
      if (resuming) ...pos.topSeenIds,
    ];
    int pagesImported = resuming ? pos.pagesImported : 0;
    int? chunkStartPage;
    int charged = 0;
    bool finished = false;
    bool stopForBudget = false;
    final Map<int, ParsedBookmarkPage> cache = <int, ParsedBookmarkPage>{};

    Future<ParsedBookmarkPage> fetch(int page) async {
      final ParsedBookmarkPage? cached = cache[page];
      if (cached != null) {
        return cached;
      }
      final ParsedBookmarkPage parsed = await _fetchPagedBookmarkPage(
        run,
        username: username,
        page: page,
        pseud: pseud,
      );
      cache[page] = parsed;
      return parsed;
    }

    Future<void> saveCurrent({required bool isFinished}) async {
      final ImportPosition next = ImportPosition(
        sourceKey: sourceKey,
        lastBookmarkId: lastBookmarkId,
        lastBookmarkDate: lastBookmarkDate,
        lastPage: lastPage,
        totalPages: totalPages,
        runDate: DateTime.now(),
        chunkStartPage: chunkStartPage,
        finished: isFinished,
        completePass: completePass,
        topPending: topPending,
        topPage: topPage,
        topLastBookmarkId: topLastBookmarkId,
        topSeenIds: List<String>.unmodifiable(topSeenIds),
        pagesImported: pagesImported,
      );
      await positions.save(next);
      if (sourceKey == 'own') {
        _importPosition = next;
        notifyListeners();
      }
    }

    _setProgress(
      SyncPhase.readingList,
      0,
      totalPages ?? (maxPages ?? 0),
      'Reading $label, page ${lastPage > 0 ? lastPage + 1 : 1}',
    );

    // First check the top of the list for bookmarks added since the last run.
    if (resuming && targetSavedId != null) {
      int top = 1;
      while (!finished && !stopForBudget) {
        await _checkpoint();
        final ParsedBookmarkPage parsed = await fetch(top);
        totalPages = parsed.totalPages ?? totalPages;
        bool sawNew = false;
        bool reachedOld = false;
        String? topLastId;
        DateTime? topLastDate;
        for (final ParsedBookmark bookmark in parsed.bookmarks) {
          await _checkpoint();
          final String? key = _bookmarkKey(bookmark);
          final bool known = await _isBookmarkKnown(bookmark);
          if (known) {
            if (key != null && topSeenIds.contains(key)) {
              run.worksSkipped++;
              continue;
            }
            if (key != null && key == targetSavedId) {
              topSeenIds.clear();
              run.worksSkipped++;
              continue;
            }
            reachedOld = true;
            run.worksSkipped++;
            break;
          }
          // Remember the new bookmark ID before saving it, so a crash or
          // cancel between saving a bookmark and saving the page can never
          // make the next top check stop early at a known new bookmark.
          if (key != null && !topSeenIds.contains(key)) {
            topSeenIds.add(key);
            topPending = true;
            await saveCurrent(isFinished: false);
          }
          await _saveBookmark(run, bookmark);
          run.worksSeen++;
          sawNew = true;
          if (key != null) {
            if (!topSeenIds.contains(key)) {
              topSeenIds.add(key);
            }
            topLastId = key;
            topLastDate = bookmark.bookmarkedAt ?? topLastDate;
          }
        }
        if (sawNew) {
          charged++;
          run.pagesRead++;
          pagesImported++;
          run.healthPages.add(SyncHealthPage(
            page: top,
            found: parsed.bookmarks.length,
            withTags: parsed.bookmarks
                .where((ParsedBookmark b) =>
                    b.bookmarkTags.any((String t) => t.trim().isNotEmpty))
                .length,
          ));
          topPage = top;
          topLastBookmarkId = topLastId;
        }
        if (reachedOld) {
          topPending = false;
          topPage = 0;
          topLastBookmarkId = null;
          topSeenIds.clear();
          break;
        }
        if (parsed.bookmarks.isEmpty ||
            (totalPages != null && top >= totalPages)) {
          topPending = false;
          topPage = 0;
          topLastBookmarkId = null;
          topSeenIds.clear();
          finished = true;
          break;
        }
        topPending = true;
        if (maxPages != null && charged >= maxPages) {
          await saveCurrent(isFinished: false);
          stopForBudget = true;
          break;
        }
        await saveCurrent(isFinished: false);
        top++;
      }
    }

    // Find the saved bookmark on the saved page or the pages around it.
    int? foundSavedPage;
    int? recoveryStart;
    if (!finished && !stopForBudget && resuming && targetSavedId != null) {
      final int savedPage = pos.lastPage > 0 ? pos.lastPage : 1;
      Future<bool> hasSavedOn(int page) async {
        final int? max = totalPages;
        if (page < 1 || (max != null && max > 0 && page > max)) {
          return false;
        }
        final ParsedBookmarkPage parsed = await fetch(page);
        totalPages = parsed.totalPages ?? totalPages;
        return parsed.bookmarks.any(
          (ParsedBookmark b) => _bookmarkKey(b) == targetSavedId,
        );
      }

      if (await hasSavedOn(savedPage)) {
        foundSavedPage = savedPage;
      } else {
        for (final int nearby in <int>[savedPage - 1, savedPage + 1]) {
          if (await hasSavedOn(nearby)) {
            foundSavedPage = nearby;
            break;
          }
        }
      }
      bool moved = foundSavedPage != null && foundSavedPage != savedPage;
      if (foundSavedPage == null) {
        final int nowTotal = totalPages ?? savedPage;
        final int? oldTotal = pos.totalPages;
        int shift = 2;
        if (oldTotal != null) {
          final int diff = (nowTotal - oldTotal).abs();
          if (diff > shift) {
            shift = diff;
          }
        }
        final List<int> candidates = <int>[];
        if (oldTotal != null && nowTotal > oldTotal) {
          final int end = (savedPage + shift + 2) < nowTotal
              ? savedPage + shift + 2
              : nowTotal;
          for (int q = savedPage + 2; q <= end; q++) {
            candidates.add(q);
          }
        } else if (oldTotal != null && nowTotal < oldTotal) {
          final int start =
              (savedPage - shift - 2) < 1 ? 1 : savedPage - shift - 2;
          for (int q = savedPage - 2; q >= start; q--) {
            candidates.add(q);
          }
        } else {
          for (int d = 2; d <= shift + 2; d++) {
            if (savedPage - d >= 1) {
              candidates.add(savedPage - d);
            }
            if (savedPage + d <= nowTotal) {
              candidates.add(savedPage + d);
            }
          }
        }
        for (final int q in candidates) {
          if (await hasSavedOn(q)) {
            foundSavedPage = q;
            moved = true;
            break;
          }
        }
        if (foundSavedPage == null) {
          recoveryStart = savedPage - shift - 1 < 1 ? 1 : savedPage - shift - 1;
          recoveryNote = 'The bookmark list changed or a bookmark was removed, '
              'so the app stepped back to page $recoveryStart to recover. '
              'No pages were skipped.';
        }
      }
      if (moved && foundSavedPage != null) {
        recoveryNote =
            'The bookmark list moved on AO3, so the app stepped back '
            'to page ${foundSavedPage > 1 ? foundSavedPage - 1 : 1} to '
            'recover. No pages were skipped.';
      }
    }

    final int forwardBoundary = foundSavedPage != null
        ? foundSavedPage + 1
        : (recoveryStart != null && resuming
            ? (pos.lastPage > 0 ? pos.lastPage : 1)
            : (jumpToPage ?? 1));
    if (!finished && !stopForBudget) {
      int page = jumpToPage ??
          (foundSavedPage != null
              ? (foundSavedPage > 1 ? foundSavedPage - 1 : 1)
              : (recoveryStart ?? 1));
      if (jumpToPage != null) {
        chunkStartPage = jumpToPage;
      }
      while (!finished && !stopForBudget) {
        await _checkpoint();
        final ParsedBookmarkPage parsed = await fetch(page);
        totalPages = parsed.totalPages ?? totalPages;
        if (parsed.bookmarks.isEmpty) {
          finished = true;
          break;
        }
        bool newOnPage = false;
        String? pageLastId;
        DateTime? pageLastDate;
        for (final ParsedBookmark bookmark in parsed.bookmarks) {
          await _checkpoint();
          final String? key = _bookmarkKey(bookmark);
          if (await _isBookmarkKnown(bookmark)) {
            run.worksSkipped++;
          } else {
            await _saveBookmark(run, bookmark);
            run.worksSeen++;
            newOnPage = true;
          }
          if (key != null) {
            pageLastId = key;
            pageLastDate = bookmark.bookmarkedAt ?? pageLastDate;
          }
        }
        final bool charge = !resuming || newOnPage || page >= forwardBoundary;
        if (charge) {
          if (pageLastId != null) {
            lastBookmarkId = pageLastId;
            lastBookmarkDate = pageLastDate ?? lastBookmarkDate;
          }
          lastPage = page;
          charged++;
          run.pagesRead++;
          pagesImported++;
          chunkStartPage ??= page;
          run.healthPages.add(SyncHealthPage(
            page: page,
            found: parsed.bookmarks.length,
            withTags: parsed.bookmarks
                .where((ParsedBookmark b) =>
                    b.bookmarkTags.any((String t) => t.trim().isNotEmpty))
                .length,
          ));
          final int? total = totalPages;
          if (total != null && page >= total) {
            finished = true;
          } else if (maxPages != null && charged >= maxPages) {
            stopForBudget = true;
          }
          await saveCurrent(isFinished: finished);
        } else {
          final int? total = totalPages;
          if (total != null && page >= total) {
            finished = true;
            await saveCurrent(isFinished: true);
          }
        }
        if (finished || stopForBudget) {
          break;
        }
        page++;
      }
    }

    if (finished) {
      run.wholeList = completePass;
      run.allowMissingCheck = completePass;
      await saveCurrent(isFinished: true);
      await BookmarkImportStore(_settingsDao).clear();
    } else {
      run.wholeList = false;
      run.allowMissingCheck = false;
      await saveCurrent(isFinished: false);
    }

    if (readWorkPages) {
      _setProgressEta(SyncPhase.readingWorks, 0, 0, 'Checking fic details');
      await _readWorkPages(run,
          limit: run.worksSeen + 1, wipOnly: false, resume: true);
      if (_settings.checkFollowedAuthors) {
        await _workAuthors(run);
      }
    }

    final ImportPosition finalPosition = ImportPosition(
      sourceKey: sourceKey,
      lastBookmarkId: lastBookmarkId,
      lastBookmarkDate: lastBookmarkDate,
      lastPage: lastPage,
      totalPages: totalPages,
      runDate: DateTime.now(),
      chunkStartPage: chunkStartPage,
      finished: finished,
      completePass: completePass,
      topPending: topPending,
      topPage: topPage,
      topLastBookmarkId: topLastBookmarkId,
      topSeenIds: List<String>.unmodifiable(topSeenIds),
      pagesImported: pagesImported,
    );
    await saveCurrent(isFinished: finished);
    final String text = importProgressText(
      finalPosition,
      libraryCount: await _workDao.count(const WorkQuery()),
    );
    run.positionText = text;
    String message = text;
    if (finished && !completePass) {
      message = 'Import finished, but pages before ${jumpToPage ?? 1} were '
          'skipped by Jump to page. $text';
    }
    if (recoveryNote != null && recoveryNote.isNotEmpty) {
      message = '$recoveryNote $message';
    }
    run.message = message;
  }

  /// Reads one bookmarks page for a page-limited import, with the same special
  /// page handling as a normal import.
  Future<ParsedBookmarkPage> _fetchPagedBookmarkPage(
    _Run run, {
    required String username,
    required int page,
    String? pseud,
  }) async {
    final String html = await _readPage(
      Ao3Urls.bookmarkPage(username, page, pseud: pseud),
    );
    final ParsedBookmarkPage parsed =
        _parser.parseBookmarkPage(html, page: page);
    if (parsed.isChallenge) {
      _noteUnreadable(run, page, 'browser check');
      await _saveProblemPage(
        html,
        page: page,
        reason: 'challenge',
        username: username,
      );
      throw const Ao3Challenge();
    }
    if (parsed.isBlocked) {
      _noteUnreadable(run, page, 'AO3 refused the page');
      await _saveProblemPage(
        html,
        page: page,
        reason: 'blocked',
        username: username,
      );
      throw const Ao3Blocked();
    }
    if (parsed.isRateLimited) {
      _noteUnreadable(run, page, 'AO3 asked to slow down');
      await _saveProblemPage(
        html,
        page: page,
        reason: 'rate-limit',
        username: username,
      );
      gateOf(_source)?.recordBlock(
        reason: 'AO3 asked the app to try again later',
        askedWait: const Duration(seconds: 60),
      );
      throw const Ao3RateLimited(
        message: 'AO3 asked the app to try again later.',
      );
    }
    if (parsed.isAdultNotice || parsed.isError) {
      _noteUnreadable(run, page, 'warning or problem page');
      await _saveProblemPage(
        html,
        page: page,
        reason: 'special-page',
        username: username,
      );
      throw const Ao3ParseException(
        'AO3 showed a warning or problem page instead of bookmarks. The '
        'import stopped. Nothing was changed, and no fic was flagged or '
        'deleted.',
      );
    }
    if (parsed.needsSignIn) {
      _noteUnreadable(run, page, 'sign-in page');
      await _saveProblemPage(
        html,
        page: page,
        reason: 'sign-in',
        username: username,
      );
      throw const Ao3NeedsSignIn();
    }
    if (parsed.notFound) {
      _noteUnreadable(run, page, 'bookmarks page not found');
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
      _noteUnreadable(run, page, 'empty page with bookmarks expected');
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
    return parsed;
  }

  /// The key used to compare bookmarks: the AO3 bookmark ID when AO3 gives
  /// one, otherwise the work itself.
  static String? _bookmarkKey(ParsedBookmark bookmark) {
    final String id = (bookmark.bookmarkId ?? '').trim();
    if (id.isNotEmpty) {
      return id;
    }
    final String? ao3Id = bookmark.ao3Id;
    if (ao3Id != null && ao3Id.trim().isNotEmpty) {
      return 'work:${ao3Id.trim()}';
    }
    if (bookmark.workUrl.trim().isNotEmpty) {
      return 'work:${bookmark.workUrl.trim()}';
    }
    return null;
  }

  /// True when this bookmark is already in the library, matched by its AO3
  /// bookmark ID so a repeated or overlapping page does not duplicate it.
  Future<bool> _isBookmarkKnown(ParsedBookmark bookmark) async {
    final String id = (bookmark.bookmarkId ?? '').trim();
    if (id.isNotEmpty) {
      return _workDao.hasBookmarkId(id);
    }
    final String? ao3Id = bookmark.ao3Id;
    if (ao3Id != null && ao3Id.trim().isNotEmpty) {
      final Work? work = await _workDao.findByAo3Id(ao3Id.trim());
      if (work != null) {
        return true;
      }
    }
    if (bookmark.workUrl.trim().isNotEmpty) {
      return await _syncDao.workIdForUrl(bookmark.workUrl) != null;
    }
    return false;
  }

  /// Checks that a saved position still fits the library, for example after a
  /// backup was restored.
  Future<bool> _positionMatchesLibrary(ImportPosition position) async {
    if (position.totalPages != null &&
        position.lastPage > position.totalPages! + 1000) {
      return false;
    }
    if (position.topPending && position.topPage < 1) {
      return false;
    }
    final String? id = position.lastBookmarkId;
    if (id == null || id.isEmpty) {
      return position.lastPage == 0;
    }
    if (id.startsWith('work:')) {
      return true;
    }
    return _workDao.hasBookmarkId(id);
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
  Future<bool> _saveBookmark(
    _Run run,
    ParsedBookmark bookmark, {
    String? source,
  }) async {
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
    final bool hasStatusTag =
        readingStatusFromBookmarkTags(bookmark.bookmarkTags) != null;
    final String effectiveSource =
        source ?? run.source ?? WorkSources.ao3Import;
    final bool mineFromImport = WorkSources.isMyOwnBookmark(effectiveSource);

    if (existing == null) {
      Work work = _mapper.newFromBookmark(
        bookmark,
        markedForLater: markedForLater,
        source: effectiveSource,
        importBatchId: run.batchId,
        importBatchAt: run.startedAt,
      );
      final bool needsStatus = mineFromImport && !hasStatusTag;
      if (needsStatus) {
        // No status tag on AO3 and no choice from me: Pending until I choose.
        work = work.copyWith(readingStatus: ReadingStatus.pending);
      }
      final int newId = await _workDao.insert(work);
      if (needsStatus) {
        run.untaggedWorkIds.add(newId);
      }
      run.worksNew++;
      _addChange(run,
          workId: newId,
          ao3Id: bookmark.ao3Id,
          title: work.title,
          types: <SyncChangeType>{SyncChangeType.newFic},
          details: <String>['New fic in your library']);
      return true;
    }

    final int? existingId = existing.id;
    final bool untaggedMine = mineFromImport &&
        WorkSources.isMyOwnBookmark(existing.importSource) &&
        !hasStatusTag;
    final bool answered =
        existingId != null && run.answered.contains(existingId);
    final List<BookmarkConflict> conflicts = <BookmarkConflict>[];
    final Work merged = _mapper.merge(
      existing,
      bookmark,
      markedForLater: markedForLater,
      conflicts: conflicts,
    );
    Work ready = merged;
    if (untaggedMine) {
      final bool oldAutoStatus =
          existing.readingStatus == ReadingStatus.unread ||
              existing.readingStatus == ReadingStatus.pending ||
              _statusFromRemovedTag(existing, hasStatusTag) ||
              _statusFromMarkedForLater(existing);
      if (!answered && oldAutoStatus) {
        // No status tag and no choice from me yet: Pending until I choose.
        ready = merged.copyWith(readingStatus: ReadingStatus.pending);
      }
    } else if (markedForLater && merged.readingStatus == ReadingStatus.unread) {
      ready = merged.copyWith(readingStatus: ReadingStatus.toBeRead);
    }
    if (_signature(existing) != _signature(ready)) {
      await _workDao.update(ready);
      run.worksChanged++;
    }
    if (existingId != null) {
      if (hasStatusTag) {
        // AO3 has a status tag again. Offer a choice if it is removed later.
        if (run.answered.contains(existingId)) {
          run.answeredRemoved.add(existingId);
        }
      } else if (untaggedMine &&
          !answered &&
          ready.readingStatus == ReadingStatus.pending) {
        run.untaggedWorkIds.add(existingId);
      }
    }
    await _saveConflicts(existing, bookmark, conflicts);
    await _chapterNotice(run, existing, ready);
    _recordWorkDiff(run, existing, ready);
    return false;
  }

  /// The reading status named by an older work's bookmark tags, if any.
  static ReadingStatus? _previousStatusFromTags(Work work) {
    final List<String> names = <String>[
      ...work.bookmarkTags.map((Tag tag) => tag.name),
      ...BookmarkMapper.decodeTagNames(work.bookmarkTagsAo3 ?? ''),
    ];
    return readingStatusFromBookmarkTags(names);
  }

  /// True when an older work's status likely came from an AO3 status tag that
  /// is no longer on AO3. If the status differs from the old tag status, I set
  /// it by hand, so keep it.
  static bool _statusFromRemovedTag(Work existing, bool hasStatusTag) {
    if (hasStatusTag) {
      return false;
    }
    final ReadingStatus? oldTagStatus = _previousStatusFromTags(existing);
    return oldTagStatus != null && oldTagStatus == existing.readingStatus;
  }

  /// True when an older work's status likely came from Marked for Later.
  static bool _statusFromMarkedForLater(Work existing) {
    return existing.isMarkedForLater &&
        existing.readingStatus == ReadingStatus.toBeRead;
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
    bool resume = false,
    bool rotatingFinished = false,
  }) async {
    final SyncCheckpointStore checkpoints = SyncCheckpointStore(_settingsDao);
    List<WorkRef> refs;
    int start = 0;
    if (resume) {
      final SyncCheckpoint? checkpoint = await checkpoints.load();
      if (checkpoint != null &&
          checkpoint.isWorks &&
          checkpoint.workAo3Ids.isNotEmpty) {
        final List<WorkRef> savedRefs = <WorkRef>[];
        for (final String ao3Id in checkpoint.workAo3Ids) {
          final Work? work = await _workDao.findByAo3Id(ao3Id);
          if (work != null && work.id != null) {
            savedRefs.add(WorkRef(
              id: work.id!,
              ao3Id: ao3Id,
              chaptersPosted: work.chaptersPosted,
            ));
          }
        }
        refs = savedRefs;
        start = checkpoint.workIndex.clamp(0, refs.length);
      } else {
        refs = await _workQueue(limit, wipOnly, rotatingFinished);
        await checkpoints.save(SyncCheckpoint(
          phase: 'works',
          workAo3Ids: <String>[for (final WorkRef ref in refs) ref.ao3Id],
          workIndex: 0,
        ));
      }
    } else {
      refs = await _workQueue(limit, wipOnly, rotatingFinished);
    }
    final List<String> queueIds = <String>[
      for (final WorkRef ref in refs) ref.ao3Id
    ];
    int done = start;
    for (int i = start; i < refs.length; i++) {
      final WorkRef ref = refs[i];
      await _checkpoint();
      _setProgressEta(SyncPhase.readingWorks, done, refs.length,
          'Checking fic ${done + 1} of ${refs.length}.');
      await _readOneWork(run, ref);
      done = i + 1;
      if (resume) {
        await checkpoints.save(SyncCheckpoint(
          phase: 'works',
          workAo3Ids: queueIds,
          workIndex: done,
        ));
      }
    }
    _setProgress(SyncPhase.readingWorks, done, refs.length, 'Fic checks done');
  }

  /// The fic pages for this run: followed WIPs, plus (for a quick sync) a few
  /// older finished fics, so a fic AO3 removed is found over a few syncs.
  Future<List<WorkRef>> _workQueue(
      int limit, bool wipOnly, bool rotatingFinished) async {
    final List<WorkRef> refs = <WorkRef>[
      ...await _syncDao.worksNeedingDetails(limit: limit, wipOnly: wipOnly),
    ];
    if (!rotatingFinished) {
      return refs;
    }
    final Set<String> seen = <String>{
      for (final WorkRef ref in refs) ref.ao3Id,
    };
    final List<WorkRef> extra =
        await _syncDao.worksNeedingDetails(limit: 5, wipOnly: false);
    for (final WorkRef ref in extra) {
      if (refs.length >= limit + 5) {
        break;
      }
      if (seen.add(ref.ao3Id)) {
        refs.add(ref);
      }
    }
    return refs;
  }

  /// Reads one fic page and saves what changed. A missing page is flagged,
  /// never deleted. A page the app cannot read only gets a read stamp.
  Future<void> _readOneWork(_Run run, WorkRef ref) async {
    String? html;
    try {
      html = await _retryNet<String?>(
          () => _source.maybeMissingPage(Ao3Urls.workPage(ref.ao3Id)));
    } on Ao3NotFound {
      if (!run.allowMissingCheck) {
        run.problems.add('A fic page was not shown during a partial import. '
            'Nothing was flagged.');
        return;
      }
      await _flagMissing(run, ref);
      return;
    }
    if (html == null) {
      if (!run.allowMissingCheck) {
        run.problems.add('A fic page was not shown during a partial import. '
            'Nothing was flagged.');
        return;
      }
      await _flagMissing(run, ref);
      return;
    }
    run.pagesRead++;
    ParsedWorkDetails details;
    try {
      details = _parser.parseWorkPage(html);
    } on Ao3ParseException {
      // Stamp the read. Without it this work keeps coming to the head of the
      // queue and uses a 5-second AO3 request on every sync, and the works
      // behind it are never reached.
      run.unreadableWorkPages++;
      run.problems.add('A fic page could not be read.');
      await _workDao.updateFields(
        ref.id,
        <String, Object?>{
          'ao3_fetched_at': DateTime.now().millisecondsSinceEpoch,
        },
      );
      return;
    }
    if (details.isDeleted) {
      if (!run.allowMissingCheck) {
        run.problems.add('A fic page looked missing during a partial import. '
            'Nothing was flagged.');
        return;
      }
      await _flagMissing(run, ref);
      return;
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
      _recordWorkDiff(run, work, merged);
    }
  }

  /// AO3 no longer shows a work. The row stays; it is only flagged.
  Future<void> _flagMissing(_Run run, WorkRef ref) async {
    final DateTime now = DateTime.now();
    final Work? work = await _workDao.findById(ref.id);
    final bool wasFlagged = work?.isDeletedOnAo3 ?? false;
    await _workDao.updateFields(ref.id, <String, Object?>{
      'is_deleted_on_ao3': 1,
      'hidden_at': now.millisecondsSinceEpoch,
      // The page was read, so it must not come to the head of the next sync.
      // Without this, removed works would fill every turn and live works would
      // never be read again.
      'ao3_fetched_at': now.millisecondsSinceEpoch,
    });
    run.worksFlagged++;
    if (!wasFlagged) {
      _addChange(run,
          workId: ref.id,
          ao3Id: ref.ao3Id,
          title: work?.title ?? 'A bookmarked fic',
          types: <SyncChangeType>{SyncChangeType.hiddenOrDeleted},
          details: <String>['No longer shown on AO3']);
    }
    if (_settings.notices) {
      final bool exists = await _syncDao.noticeExists(
        kind: NoticeKind.workDeleted,
        workId: ref.id,
        detail: 'AO3 no longer shows this work',
      );
      if (!exists) {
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
      importSource: WorkSources.ao3Import,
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
      importSource: WorkSources.manual,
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

  /// Notes a page that could not be read for the import health report.
  static void _noteUnreadable(_Run run, int page, String reason) {
    run.unreadablePages++;
    run.problems.add('Bookmark page $page: $reason.');
    run.healthPages.add(SyncHealthPage(
      page: page,
      found: 0,
      withTags: 0,
      unreadable: true,
      note: reason,
    ));
  }

  /// A short mark of what a bookmark page holds. A routine sync uses it to
  /// skip the saves for a page that did not change since the last sync.
  static String _pageFingerprint(
    List<ParsedBookmark> bookmarks,
    int? totalPages,
    int? totalBookmarks,
  ) {
    return jsonEncode(<Object?>[
      totalPages,
      totalBookmarks,
      for (final ParsedBookmark b in bookmarks)
        <Object?>[
          b.ao3Id,
          b.title,
          b.wordCount,
          b.chaptersPosted,
          b.chaptersTotal,
          b.lastUpdated?.millisecondsSinceEpoch,
          b.summary,
          <String>[
            for (final ParsedTag t in b.tags) '${t.kind.name}:${t.name}'
          ],
          b.bookmarkTags,
          b.bookmarkNotes,
        ],
    ]);
  }

  Future<Map<String, dynamic>> _loadPageCache() async {
    try {
      final String? raw = await _settingsDao.read('sync.pageCache');
      if (raw == null || raw.trim().isEmpty) {
        return <String, dynamic>{};
      }
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } on Object {
      // A broken cache only means the next page is read in full.
    }
    return <String, dynamic>{};
  }

  Future<void> _savePageCache(Map<String, dynamic> cache) async {
    try {
      while (cache.length > 60) {
        cache.remove(cache.keys.first);
      }
      await _settingsDao.write('sync.pageCache', jsonEncode(cache));
    } on Object {
      // The cache is only a shortcut.
    }
  }

  static void _addChange(
    _Run run, {
    int? workId,
    String? ao3Id,
    required String title,
    required Set<SyncChangeType> types,
    required List<String> details,
  }) {
    final SyncFicChange change = SyncFicChange(
      workId: workId,
      ao3Id: ao3Id,
      title: title,
      types: types,
      details: details,
    );
    final int at = run.changes.indexWhere((SyncFicChange old) {
      if (workId != null && old.workId == workId) {
        return true;
      }
      return ao3Id != null && ao3Id.isNotEmpty && old.ao3Id == ao3Id;
    });
    if (at >= 0) {
      run.changes[at] = run.changes[at].merged(change);
    } else {
      run.changes.add(change);
    }
  }

  static String _cleanTag(String value) =>
      value.replaceAll(RegExp(r'[\s\u00A0]+'), ' ').trim().toLowerCase();

  static Set<String> _tagSet(Work work) {
    return <String>{
      for (final Tag tag in work.tags) _cleanTag(tag.name),
    };
  }

  /// Notes what changed on a fic between two copies (new chapter, word count,
  /// tags, summary, or removal from AO3).
  static void _recordWorkDiff(_Run run, Work before, Work after) {
    final Set<SyncChangeType> types = <SyncChangeType>{};
    final List<String> details = <String>[];
    final int wasChapters = before.chaptersPosted ?? 0;
    final int nowChapters = after.chaptersPosted ?? 0;
    if (nowChapters > wasChapters) {
      types.add(SyncChangeType.newChapter);
      details.add('Chapter $nowChapters (was $wasChapters)');
    }
    final int wasWords = before.wordCount ?? 0;
    final int nowWords = after.wordCount ?? 0;
    if (wasWords != nowWords) {
      types.add(SyncChangeType.wordCount);
      details.add('$wasWords to $nowWords words');
    }
    final Set<String> wasTags = _tagSet(before);
    final Set<String> nowTags = _tagSet(after);
    if (wasTags.length != nowTags.length || !wasTags.containsAll(nowTags)) {
      final List<String> added = nowTags.toList()..sort();
      final List<String> gone = wasTags.toList()..sort();
      final List<String> newOnes = <String>[
        for (final String tag in added)
          if (!wasTags.contains(tag)) tag,
      ];
      final List<String> oldOnes = <String>[
        for (final String tag in gone)
          if (!nowTags.contains(tag)) tag,
      ];
      if (newOnes.isNotEmpty || oldOnes.isNotEmpty) {
        types.add(SyncChangeType.tags);
        final String detail = <String>[
          if (newOnes.isNotEmpty) 'Added: ${newOnes.join(', ')}',
          if (oldOnes.isNotEmpty) 'Removed: ${oldOnes.join(', ')}',
        ].join('. ');
        details.add(detail);
      }
    }
    if ((before.summary ?? '').trim() != (after.summary ?? '').trim()) {
      types.add(SyncChangeType.summary);
      details.add('Summary changed');
    }
    if (!before.isDeletedOnAo3 && after.isDeletedOnAo3) {
      types.add(SyncChangeType.hiddenOrDeleted);
      details.add('No longer shown on AO3');
    }
    if (types.isNotEmpty) {
      _addChange(run,
          workId: after.id ?? before.id,
          ao3Id: after.ao3Id,
          title: after.title,
          types: types,
          details: details);
    }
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
      work.readingStatus.name,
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
  int worksSkipped = 0;
  int bookmarksWithTags = 0;
  int noticesMade = 0;
  int pagesRead = 0;
  int unreadablePages = 0;
  int unreadableWorkPages = 0;
  bool wholeList = false;
  bool allowMissingCheck = true;
  String? positionText;
  int? healthAo3Count;
  final List<SyncHealthPage> healthPages = <SyncHealthPage>[];
  final List<String> problems = <String>[];
  final List<SyncFicChange> changes = <SyncFicChange>[];
  String? message;
  bool needsSignIn = false;
  bool stopped = false;
  String? source;
  String? label;
  int? batchId;
  final Set<int> untaggedWorkIds = <int>{};

  /// Fics that already had a status choice last time.
  final Set<int> answered = <int>{};

  /// Fics whose AO3 bookmark gained a status tag again.
  final Set<int> answeredRemoved = <int>{};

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
      worksSkipped: worksSkipped,
      bookmarksWithTags: bookmarksWithTags,
      noticesMade: noticesMade,
      pagesRead: pagesRead,
      untaggedWorkIds: List<int>.unmodifiable(untaggedWorkIds),
      startedAt: startedAt,
      finishedAt: DateTime.now(),
    );
  }
}
