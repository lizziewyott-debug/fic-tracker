/// Settings: the AO3 account, import and sync.
///
/// Everything on this screen talks to AO3 in one way only, AO3 to the app. The
/// screen never sends a change to AO3, and it has no delete action.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/diagnose/ao3_sample.dart';
import '../../core/ao3/diagnose/ao3_sample_service.dart';
import '../../core/ao3/fetch/ao3_source_status.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/ao3/fetch/request_gate.dart';
import '../../core/auth/secure_session_store.dart';
import '../../core/auth/session.dart';
import '../../core/db/dao/bookmark_conflict_dao.dart';
import '../../core/models/work.dart';
import '../../core/sync/import_page_math.dart';
import '../../core/sync/page_import_position.dart';
import '../../core/sync/sync_models.dart';
import '../../core/sync/sync_service.dart';
import '../auth/sign_in_screen.dart';
import '../common/android_ao3_browser.dart';
import '../common/ao3_browser.dart';
import '../common/ao3_check_overlay.dart';
import '../library/gone_check_screen.dart';
import 'bookmark_conflict_screen.dart';
import 'browser_check_screen.dart';
import 'import_pages_widgets.dart';
import 'page_import_screen.dart';
import 'saved_pages_screen.dart';
import 'settings_widgets.dart';
import '../../core/i18n/strings.dart';

/// The AO3 and sync settings, in the same card style as the other settings.
class Ao3Screen extends StatefulWidget {
  const Ao3Screen({
    super.key,
    this.sessionStore,
    this.sampleService,
  });

  /// Where the session is kept. A test passes a fake.
  final SessionStore? sessionStore;

  /// The one-request sample maker. A test passes a fake, so no test asks AO3.
  final Ao3SampleService? sampleService;

  @override
  State<Ao3Screen> createState() => _Ao3ScreenState();
}

class _Ao3ScreenState extends State<Ao3Screen> {
  SessionStore? _fallbackStore;

  /// The session store: a testtr('screen.settings.ao3.screen.fake_the_app')s store (encrypted storage on
  /// Android, the built-in browser session on Windows), or a plain fallback.
  SessionStore get _store {
    final SessionStore? injected = widget.sessionStore;
    if (injected != null) {
      return injected;
    }
    if (mounted) {
      final SessionStore? fromScope = AppScope.of(context).ao3SessionStore;
      if (fromScope != null) {
        return fromScope;
      }
    }
    return _fallbackStore ??= SecureSessionStore();
  }

  final TextEditingController _linkController = TextEditingController();

  bool _loaded = false;
  bool _signedIn = false;
  String? _username;
  SyncSettings? _settings;
  List<SyncRunRecord> _runs = const <SyncRunRecord>[];
  List<Notice> _notices = const <Notice>[];
  ImportPosition? _position;
  int _libraryCount = 0;
  String? _message;
  bool _messageOk = true;
  bool _sampleBusy = false;
  Ao3SampleOutcome? _sampleOutcome;
  int _conflicts = 0;
  bool _checkBusy = false;
  Timer? _gateTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    // The wait counts down in plain words, without asking AO3 anything.
    _gateTimer = Timer.periodic(const Duration(seconds: 30), (Timer _) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _gateTimer?.cancel();
    _linkController.dispose();
    super.dispose();
  }

  SyncService? get _sync {
    if (!mounted) {
      return null;
    }
    return AppScope.of(context).syncService;
  }

  Future<void> _load() async {
    try {
      await _read();
      if (mounted) {
        final int count =
            await BookmarkConflictDao(AppScope.of(context).database).count();
        if (mounted) {
          setState(() => _conflicts = count);
        }
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      // A failed read must still show the screen, so the back arrow works.
      setState(() {
        _loaded = true;
        _messageOk = false;
        _message = tr(
            'screen.settings.ao3.screen.the_ao3_settings_could_not_be',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  Future<void> _read() async {
    if (!mounted) {
      return;
    }
    final workDao = AppScope.of(context).workDao;
    final Ao3Session? session = await _store.load();
    if (!mounted) {
      return;
    }
    setState(() {
      _signedIn = session?.isSignedIn ?? false;
      _username = session?.username;
    });

    final SyncService? sync = _sync;
    if (sync == null) {
      if (mounted) {
        setState(() => _loaded = true);
      }
      return;
    }
    await sync.loadSettings();
    final ImportPosition? position = await sync.refreshImportPosition();
    final List<SyncRunRecord> runs = await sync.recentRuns(limit: 5);
    final List<Notice> notices = await sync.notices();
    int libraryCount = 0;
    try {
      libraryCount = (await workDao.all()).length;
    } on Object {
      libraryCount = 0;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _settings = sync.settings;
      _position = position;
      _libraryCount = libraryCount;
      _runs = runs;
      _notices = notices;
      _loaded = true;
    });
  }

  void _say(String text, {bool ok = true}) {
    if (!mounted) {
      return;
    }
    setState(() {
      _message = text;
      _messageOk = ok;
    });
  }

  Future<void> _signIn() async {
    if (_blockedByDemo()) {
      return;
    }
    final Ao3SignInResult? result =
        await Navigator.of(context).push<Ao3SignInResult>(
      MaterialPageRoute<Ao3SignInResult>(
        builder: (BuildContext context) => SignInScreen(store: _store),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    if (result.session != null) {
      _say(tr('screen.settings.ao3.screen.signed_in_to_ao3'));
    } else if (result.username != null) {
      // Windows keeps the session inside the built-in browser, where AO3's
      // own cookie lives. The app only notes who is signed in.
      await _store.save(Ao3Session(
        cookie: 'built-in-browser',
        username: result.username,
        savedAt: DateTime.now(),
        lastCheckedAt: DateTime.now(),
      ));
      _say(tr('screen.settings.ao3.screen.signed_in_to_ao3_as_value1',
          <String, String>{'value1': '${result.username}'}));
    } else if (result.problem != null) {
      _say(result.problem!, ok: false);
    } else {
      _say(tr('screen.settings.ao3.screen.canceled_nothing_was_changed'));
    }
    await _load();
    await _sync?.loadSettings();
    if (mounted) {
      setState(() => _settings = _sync?.settings);
    }
  }

  Future<void> _signOut() async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('screen.settings.ao3.screen.sign_out_of_ao3')),
        content: Text(
          tr('screen.settings.ao3.screen.this_deletes_the_saved_ao3_session'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('screen.settings.ao3.screen.keep_me_signed_in')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('screen.settings.ao3.screen.sign_out')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    await _store.clear();
    // Reads use the shared browser, so signing out must clear its cookies on
    // every platform. Otherwise the next read would still be signed in.
    if (AndroidAo3Browser.supported) {
      await AndroidAo3Browser.instance.clearCookies();
    } else if (Ao3Browser.supported) {
      await Ao3Browser.instance.clearCookies();
    }
    await _load();
  }

  Future<bool> _confirmImport({int? pages}) async {
    final SyncSettings settings = _settings ?? const SyncSettings();
    final int amount = pages ?? settings.pagesPerImport;
    final ImportPosition? pos = _position;
    final String estimate = importEstimateText(
      amount,
      totalPages: pos?.totalPages,
      lastPage: pos?.lastPage,
    );
    final String body = amount <= 0
        ? tr('screen.settings.ao3.screen.fic_tracker_reads_every_page_of')
        : 'Fic Tracker reads your bookmarks in the fixed date-bookmarked order, '
            'one request at a time and at least 5 seconds apart. This run reads '
            'at most $amount bookmark page${amount == 1 ? '' : 's'}, then '
            'stops cleanly and saves its place. You can pause or stop at any '
            'time.\n\nA backup of your library is made first. Nothing is sent '
            'to AO3.';
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(amount <= 0
            ? tr('screen.settings.ao3.screen.import_all_my_bookmarks')
            : 'Import next $amount bookmark pages?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(body),
            const SizedBox(height: 10),
            Text(
              estimate,
              key: const ValueKey<String>('import-confirm-estimate'),
            ),
            const SizedBox(height: 6),
            Text(
              'A partial import never marks a fic as deleted, hidden or '
              'missing. Missing bookmarks are checked only after a complete '
              'pass through every page.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('screen.settings.ao3.screen.start_the_import')),
          ),
        ],
      ),
    );
    return go == true;
  }

  Future<void> _runImportAction(
    Future<SyncOutcome> Function(SyncService sync) action, {
    int? pages,
    bool confirm = true,
  }) async {
    if (_blockedByDemo()) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null ||
        (confirm && !await _confirmImport(pages: pages)) ||
        !mounted) {
      return;
    }
    if (!await _ensureUsername(sync)) {
      return;
    }
    final SyncOutcome outcome = await action(sync);
    _report(outcome);
    await _load();
  }

  Future<void> _runImport() => _runImportAction(
        (SyncService sync) => sync.importAll(),
      );

  Future<void> _runImportNext() => _runImportAction(
        (SyncService sync) => sync.importNextPages(),
        pages: _settings?.pagesPerImport ?? 0,
      );

  Future<void> _runImportAllRemaining() => _runImportAction(
        (SyncService sync) => sync.importAllRemaining(),
        confirm: false,
      );

  Future<void> _startImportOver() => _runImportAction(
        (SyncService sync) => sync.startImportOver(),
        confirm: false,
      );

  Future<void> _jumpImportTo(int page) => _runImportAction(
        (SyncService sync) => sync.jumpImportToPage(page),
        confirm: false,
      );

  /// True when this screen must stop before an AO3 request: it is gone, or
  /// demo mode is on. Every action that would send a request calls
  /// [_blockedByDemo] first.
  bool _demoBlocksAo3(BuildContext context) {
    if (!AppScope.of(context).demoMode) {
      return false;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr('screen.settings.ao3.screen.demo_mode_is_on_so_ao3')),
      ));
    return true;
  }

  /// True when the screen is gone, or demo mode is on (and has said so).
  bool _blockedByDemo() => !mounted || _demoBlocksAo3(context);

  /// Asks for the AO3 name when the signed-in page did not show it, checks
  /// the page loads, then saves it. Returns false when no name is ready.
  Future<bool> _ensureUsername(SyncService sync) async {
    String? name = await sync.signedInUsername();
    if (!mounted) {
      return false;
    }
    if (name != null && name.isNotEmpty) {
      return true;
    }
    final TextEditingController typed = TextEditingController();
    final String? entered = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('What is your AO3 user name?'),
        content: TextField(
          key: const ValueKey<String>('ao3-typed-username'),
          controller: typed,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'AO3 user name',
            helperText: 'Underscores, periods and digits are fine.',
            border: OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('ao3-typed-username-check'),
            onPressed: () => Navigator.of(dialogContext).pop(typed.text.trim()),
            child: const Text('Check and save'),
          ),
        ],
      ),
    );
    typed.dispose();
    if (entered == null || entered.isEmpty || !mounted) {
      return false;
    }
    setState(() => _message = 'Checking your bookmarks page. One moment.');
    final bool ok = await sync.verifyAndSaveUsername(entered);
    if (!ok) {
      _say(
        'AO3 did not show a bookmarks page for that name. Check the spelling, '
        'or sign in to AO3 again. Nothing was imported.',
        ok: false,
      );
      return false;
    }
    _say('Saved your AO3 user name.');
    await _load();
    return true;
  }

  Future<void> _runSync({required bool full}) async {
    if (_blockedByDemo()) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null) {
      return;
    }
    final SyncOutcome outcome = await sync.syncNow(full: full);
    _report(outcome);
    await _load();
  }

  Future<void> _runHistory() async {
    if (_blockedByDemo()) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null) {
      return;
    }
    final SyncOutcome outcome = await sync.importHistory();
    _report(outcome);
    await _load();
  }

  Future<void> _checkAuthors() async {
    if (_blockedByDemo()) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null || !mounted) {
      return;
    }
    final SyncOutcome outcome = await sync.checkFollowedAuthors();
    _report(outcome);
    await _load();
  }

  void _report(SyncOutcome outcome) {
    if (outcome.needsSignIn) {
      _say(tr('screen.settings.ao3.screen.ao3_needs_you_to_sign_in'),
          ok: false);
      return;
    }
    if (outcome.stopped || outcome.paused) {
      _say(tr('screen.settings.ao3.screen.stopped_everything_read_so_far_is'));
      return;
    }
    final String? error = outcome.error;
    if (error != null && error.isNotEmpty) {
      _say(error, ok: false);
      return;
    }
    _say(tr(
        'screen.settings.ao3.screen.done_value1_new_value2_changed_value3',
        <String, String>{
          'value1': '${outcome.worksNew}',
          'value2': '${outcome.worksChanged}',
          'value3': '${outcome.worksFlagged}',
          'value4': '${outcome.noticesMade}'
        }));
  }

  /// The real queue, so the panel shows the same state the reader uses.
  RequestGate? get _gate {
    if (!mounted) {
      return null;
    }
    final SyncService? sync = AppScope.of(context).syncService;
    return sync == null ? null : gateOf(sync.source);
  }

  String _clockText(DateTime at) => DateFormat.jm().format(at.toLocal());

  /// "Try now" ends the wait at once. The count of blocks stays, so a new
  /// block waits longer.
  void _tryNow() {
    final RequestGate? gate = _gate;
    if (gate == null) {
      return;
    }
    gate.tryNow();
    _say(tr('screen.settings.ao3.screen.the_wait_has_ended'));
    setState(() {});
  }

  /// One manual request, to see whether AO3 answers now. It is the same queue
  /// and the same browser as a sync, so it can never run beside a sync.
  Future<void> _checkConnection() async {
    if (_checkBusy || _blockedByDemo()) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null) {
      _say(tr('screen.settings.ao3.screen.sync_is_not_switched_on_in'),
          ok: false);
      return;
    }
    final RequestGate? gate = _gate;
    if (gate != null && gate.isBlocked) {
      _say(
          tr('screen.settings.ao3.screen.wait_until_value1',
              <String, String>{'value1': _clockText(gate.blockedUntil!)}),
          ok: false);
      return;
    }
    setState(() => _checkBusy = true);
    try {
      clearCachedPages(sync.source);
      final String? username = await sync.signedInUsername();
      if (username == null) {
        _say(tr('screen.settings.ao3.check.sign_in_in_the_window'), ok: false);
        return;
      }
      await sync.source.page(Ao3Urls.bookmarkPage(username, 1));
      _say(tr('screen.settings.ao3.screen.ao3_answered_normally'));
    } on Ao3Challenge {
      _say(
          tr(
              'screen.settings.ao3.screen.the_check_stopped_value1',
              <String, String>{
                'value1': tr(
                    'screen.settings.ao3.screen.ao3_asked_for_a_browser',
                    <String, String>{})
              }),
          ok: false);
    } on Ao3RateLimited {
      _say(
          tr(
              'screen.settings.ao3.screen.the_check_stopped_value1',
              <String, String>{
                'value1': tr('screen.settings.ao3.answer.rate_limited')
              }),
          ok: false);
    } on Ao3Blocked {
      _say(
          tr(
              'screen.settings.ao3.screen.the_check_stopped_value1',
              <String, String>{
                'value1': tr('screen.settings.ao3.answer.blocked')
              }),
          ok: false);
    } on Ao3SessionLimit {
      _say(tr('screen.settings.ao3.screen.this_session_reached_its_limit'),
          ok: false);
    } on Ao3NeedsSignIn {
      _say(tr('screen.settings.ao3.screen.ao3_needs_you_to_sign_in'),
          ok: false);
    } on Ao3NetworkError catch (error) {
      _say(error.message, ok: false);
    } on Object catch (error) {
      _say(
          tr('screen.settings.ao3.screen.the_check_stopped_value1',
              <String, String>{'value1': describeProblem(error).message}),
          ok: false);
    } finally {
      if (mounted) {
        setState(() => _checkBusy = false);
      }
    }
  }

  /// Makes one signed-in request for page 1 of the bookmarks and saves the
  /// answer as a sample. It asks once and stops; nothing is imported.
  Future<void> _saveSample() async {
    if (_sampleBusy || _blockedByDemo()) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null) {
      _say(tr('screen.settings.ao3.screen.sync_is_not_switched_on_in'),
          ok: false);
      return;
    }
    final String? username = _username ?? await sync.signedInUsername();
    if (!mounted) {
      return;
    }
    final Ao3SampleService service = widget.sampleService ??
        Ao3SampleService(
          source: sync.source,
          folder: Ao3SampleService.folderIn(AppScope.of(context).rootFolder),
          username: username,
        );
    setState(() {
      _sampleBusy = true;
      _sampleOutcome = null;
    });
    final Ao3SampleOutcome outcome = await service.captureBookmarks();
    if (!mounted) {
      return;
    }
    setState(() {
      _sampleBusy = false;
      _sampleOutcome = outcome;
    });
    if (outcome.saved) {
      _say(tr('screen.settings.ao3.screen.the_sample_was_saved'));
    } else {
      _say(outcome.problem ?? 'The sample was not saved.', ok: false);
    }
  }

  /// Plain words for the kind of answer, so the result is easy to read.
  String _answerLabel(Ao3AnswerKind kind) => tr('sample.kind.${kind.name}');

  Future<void> _saveSettings(SyncSettings next) async {
    setState(() => _settings = next);
    await _sync?.saveSettings(next);
  }

  Future<void> _addLink() async {
    if (_blockedByDemo()) {
      return;
    }
    final String link = _linkController.text.trim();
    if (link.isEmpty) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null) {
      _say(tr('screen.settings.ao3.screen.adding_fic_is_not_switched_on'),
          ok: false);
      return;
    }
    final Work? added = await sync.addByLink(link);
    if (!mounted) {
      return;
    }
    if (added == null) {
      _say(
          'That is not a link to a fic on AO3. Copy the address from the fic page, for example https://archiveofourown.org/works/1234567.',
          ok: false);
      return;
    }
    _linkController.clear();
    _say(tr('screen.settings.ao3.screen.added_value1_to_to_be_read',
        <String, String>{'value1': added.title}));
    AppScope.of(context).libraryRevision.value++;
    await _load();
  }

  Future<void> _markNoticesRead() async {
    await _sync?.markNoticesRead();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SyncService? sync = _sync;
    // The app bar is on every state of this screen, so the back arrow is
    // always there, while the settings load and if they fail.
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.ao3.title'))),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _content(theme, sync),
    );
  }

  Widget _content(ThemeData theme, SyncService? sync) {
    // In demo mode there is no AO3 side at all: no sign-in, no sync, no
    // bookmark import, no gone check and no add by link. Only what is already
    // on this device stays: notices and past runs.
    final bool demo = AppScope.of(context).demoMode;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: <Widget>[
            if (_message != null) ...<Widget>[
              _Banner(message: _message!, ok: _messageOk),
              const SizedBox(height: 12),
            ],
            if (demo) ...<Widget>[
              _demoCard(theme),
              const SizedBox(height: 16),
              _noticesCard(theme),
              const SizedBox(height: 16),
              _runsCard(theme),
            ] else ...<Widget>[
              _connectionCard(theme),
              const SizedBox(height: 16),
              _accountCard(theme),
              const SizedBox(height: 16),
              _browserCard(theme),
              const SizedBox(height: 16),
              _syncCard(theme, sync),
              if (_conflicts > 0) ...<Widget>[
                const SizedBox(height: 16),
                _conflictCard(theme),
              ],
              const SizedBox(height: 16),
              _sampleCard(theme),
              const SizedBox(height: 16),
              _scheduleCard(theme),
              const SizedBox(height: 16),
              _extrasCard(theme),
              const SizedBox(height: 16),
              _pageImportCard(theme),
              const SizedBox(height: 16),
              _goneCard(theme),
              const SizedBox(height: 16),
              _addCard(theme),
              const SizedBox(height: 16),
              _noticesCard(theme),
              const SizedBox(height: 16),
              _runsCard(theme),
            ],
          ],
        ),
      ),
    );
  }

  /// What this page says in demo mode, in place of every AO3 action.
  Widget _demoCard(ThemeData theme) {
    return SettingsCard(
      key: const ValueKey<String>('ao3-demo-note'),
      title: tr('screen.settings.ao3.screen.demo_mode_is_on'),
      children: <Widget>[
        Text(
          tr('screen.settings.ao3.screen.ao3_is_not_used_in_the'),
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }

  /// Bookmark tag or note changes where my edit and AO3 differ.
  Widget _conflictCard(ThemeData theme) {
    return SettingsCard(
      key: const ValueKey<String>('ao3-conflict-card'),
      title: tr('screen.settings.ao3.screen.bookmark_changes_to_choose'),
      children: <Widget>[
        Text(
          tr(
            'screen.settings.ao3.screen.value1_bookmark_changes_need_my_choice',
            <String, String>{'value1': '$_conflicts'},
          ),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey<String>('open-conflicts'),
          onPressed: () async {
            await BookmarkConflictScreen.open(context);
            await _load();
          },
          icon: const Icon(Icons.compare_arrows, size: 18),
          label: Text(tr('screen.settings.ao3.screen.review_changes')),
        ),
      ],
    );
  }

  /// Page by page: read only the page I am looking at in the built-in browser.
  Widget _pageImportCard(ThemeData theme) {
    return SettingsCard(
      key: const ValueKey<String>('page-import-card'),
      title: tr('screen.settings.page.import.title'),
      children: <Widget>[
        Text(
          tr('screen.settings.page.import.this_works_even_when_ao3'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-page-import'),
              onPressed: () => PageImportScreen.open(context),
              icon: const Icon(Icons.auto_stories_outlined, size: 18),
              label: Text(tr('screen.settings.page.import.open_page_by_page')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-saved-pages-from-ao3'),
              onPressed: () => SavedPagesScreen.open(context),
              icon: const Icon(Icons.file_upload_outlined, size: 18),
              label: const Text('Import from saved pages'),
            ),
          ],
        ),
      ],
    );
  }

  /// "Check fics that may be gone": one page at a time, with a count and
  /// Stop. No fic, bookmark, note or tag is ever deleted.
  Widget _goneCard(ThemeData theme) {
    return SettingsCard(
      title: tr('screen.settings.ao3.screen.fics_that_may_be_gone'),
      children: <Widget>[
        Text(
          tr('screen.settings.ao3.screen.fic_tracker_reads_each_fic_ao3'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey<String>('open-gone-check'),
          onPressed: () => GoneCheckScreen.open(context),
          icon: const Icon(Icons.link_off, size: 18),
          label: Text(tr(
              'screen.library.gone.check.screen.check_fics_that_may_be_gone')),
        ),
      ],
    );
  }

  /// What AO3 is doing right now: a block, a session limit, or nothing.
  ///
  /// The panel reads the same queue every read uses, so it cannot say "fine"
  /// while the reader is waiting. Nothing here asks AO3 until I press a button.
  Widget _connectionCard(ThemeData theme) {
    final RequestGate? gate = _gate;
    final bool blocked = gate?.isBlocked ?? false;
    final bool limited = gate?.limitReached ?? false;
    final DateTime? until = gate?.blockedUntil;
    return SettingsCard(
      key: const ValueKey<String>('ao3-connection-card'),
      title: tr('screen.settings.ao3.screen.ao3_connection'),
      children: <Widget>[
        if (blocked) ...<Widget>[
          InfoRow(
            icon: Icons.pause_circle_outline,
            label: tr(
                'screen.settings.ao3.screen.ao3_is_waiting_value1',
                <String, String>{
                  'value1': gate?.blockedReason ??
                      tr('screen.settings.ao3.screen.ao3_asked_the_app_to_wait')
                }),
            color: theme.colorScheme.error,
          ),
          const SizedBox(height: 6),
          Text(
            tr('screen.settings.ao3.screen.it_will_try_again_at_value1',
                <String, String>{'value1': _clockText(until!)}),
            key: const ValueKey<String>('ao3-retry-at'),
            style: theme.textTheme.bodyMedium,
          ),
          if ((gate?.strikes ?? 0) > 0) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              tr('screen.settings.ao3.screen.blocked_value1_times_in_a_row',
                  <String, String>{'value1': '${gate!.strikes}'}),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ] else if (limited) ...<Widget>[
          InfoRow(
            icon: Icons.hourglass_bottom,
            label:
                tr('screen.settings.ao3.screen.this_session_reached_its_limit'),
            color: theme.colorScheme.error,
          ),
          const SizedBox(height: 4),
          Text(
            tr('screen.settings.ao3.screen.open_fic_tracker_again_to_reset_the_limit'),
            style: theme.textTheme.bodySmall,
          ),
        ] else
          InfoRow(
            icon: Icons.check_circle_outline,
            label: tr('screen.settings.ao3.screen.ao3_is_not_blocking_the_app'),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              key: const ValueKey<String>('ao3-open-browser'),
              onPressed: () async {
                await Ao3Check.open();
                // The check may have ended the wait: show that here at once,
                // not when the next timer tick comes.
                if (mounted) {
                  setState(() {});
                }
              },
              icon: const Icon(Icons.open_in_browser, size: 18),
              label: Text(tr('screen.settings.ao3.screen.open_ao3')),
            ),
            if (blocked)
              OutlinedButton.icon(
                key: const ValueKey<String>('ao3-try-now'),
                onPressed: _tryNow,
                icon: const Icon(Icons.play_arrow, size: 18),
                label: Text(tr('screen.settings.ao3.screen.try_now')),
              ),
            FilledButton.icon(
              key: const ValueKey<String>('ao3-check-connection'),
              onPressed: _checkBusy || limited ? null : _checkConnection,
              icon: _checkBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering, size: 18),
              label: Text(
                  tr('screen.settings.ao3.screen.check_connection_to_ao3')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _accountCard(ThemeData theme) {
    return SettingsCard(
      title: tr('screen.settings.ao3.screen.ao3_account'),
      children: <Widget>[
        InfoRow(
          icon: _signedIn ? Icons.check_circle : Icons.person_outline,
          label: _signedIn
              ? (_username == null || _username!.isEmpty
                  ? tr('screen.settings.ao3.screen.signed_in_to_ao3')
                  : tr('screen.settings.ao3.screen.signed_in_to_ao3_as_value1',
                      <String, String>{'value1': '$_username'}))
              : tr(
                  'screen.settings.ao3.screen.not_signed_in_your_library_still'),
          color: _signedIn ? null : theme.colorScheme.error,
        ),
        InfoRow(
          icon: Icons.lock_outline,
          label: tr('screen.settings.ao3.screen.you_type_your_ao3_name_and'),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              key: const ValueKey<String>('ao3-sign-in'),
              onPressed: _signIn,
              icon: const Icon(Icons.login),
              label: Text(_signedIn
                  ? tr('screen.settings.ao3.screen.sign_in_again')
                  : tr('screen.auth.sign.in.screen.sign_in_to_ao3')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('ao3-sign-out'),
              onPressed: _signedIn ? _signOut : null,
              icon: const Icon(Icons.logout),
              label: Text(tr('screen.settings.ao3.screen.sign_out')),
            ),
          ],
        ),
      ],
    );
  }

  /// Browser check and Reset browser data. Neither touches the library.
  Widget _browserCard(ThemeData theme) {
    return SettingsCard(
      key: const ValueKey<String>('ao3-browser-card'),
      title: 'Built-in AO3 browser',
      children: <Widget>[
        Text(
          'Check the browser, keep the sign-in between runs, or clear its '
          'browser data. Clearing browser data does not touch your library.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              key: const ValueKey<String>('open-browser-check'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => const BrowserCheckScreen(),
                ),
              ),
              icon: const Icon(Icons.travel_explore, size: 18),
              label: const Text('Browser check'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('reset-browser-data'),
              onPressed: _resetBrowserData,
              icon: const Icon(Icons.cleaning_services_outlined, size: 18),
              label: const Text('Reset browser data'),
            ),
          ],
        ),
      ],
    );
  }

  /// Clears cookies and browser storage only. The library stays untouched.
  Future<void> _resetBrowserData() async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Reset browser data?'),
        content: const Text(
          'This clears the built-in browser cookies and storage, and signs '
          'you out of AO3 there. Your library, notes, tags and shelves stay. '
          'Nothing on AO3 changes.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('reset-browser-data-yes'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Reset browser data'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    final bool ok = await resetSharedBrowserData();
    try {
      await _store.clear();
    } on Object {
      // The browser data is already cleared.
    }
    await _load();
    if (mounted) {
      _say(
        ok
            ? 'Browser data was cleared. Your library is still here.'
            : 'Browser data could not be cleared. Open Fic Tracker again.',
        ok: ok,
      );
    }
  }

  /// One button that makes one signed-in request and keeps the answer.
  ///
  /// It is here to find out what AO3 says when a sync is blocked. It saves a
  /// redacted copy, shows the kind of answer and the file path, and stops.
  Widget _sampleCard(ThemeData theme) {
    final Ao3SampleOutcome? outcome = _sampleOutcome;
    final Ao3Sample? sample = outcome?.sample;
    final File? file = outcome?.file;
    return SettingsCard(
      key: const ValueKey<String>('ao3-sample-card'),
      title: tr('screen.settings.ao3.screen.save_a_sample_for_ao3_diagnosis'),
      children: <Widget>[
        Text(
          tr('screen.settings.ao3.screen.makes_one_request_for_page_1_of'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        if (!_signedIn)
          InfoRow(
            icon: Icons.lock_outline,
            label: tr(
                'screen.settings.ao3.screen.sign_in_to_ao3_before_saving_a_sample'),
            color: theme.colorScheme.error,
          ),
        FilledButton.icon(
          key: const ValueKey<String>('ao3-sample-button'),
          onPressed: _signedIn && !_sampleBusy ? _saveSample : null,
          icon: _sampleBusy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.science_outlined, size: 18),
          label: Text(_sampleBusy
              ? tr('screen.settings.ao3.screen.saving_the_sample')
              : tr('screen.settings.ao3.screen.save_one_ao3_sample')),
        ),
        if (sample != null) ...<Widget>[
          const SizedBox(height: 10),
          InfoRow(
            icon: Icons.description_outlined,
            label: tr(
                'screen.settings.ao3.screen.answer_value1_status_value2',
                <String, String>{
                  'value1': _answerLabel(sample.kind),
                  'value2': '${sample.status}',
                }),
          ),
        ],
        if (file != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            tr('screen.settings.ao3.screen.sample_saved_to_value1',
                <String, String>{'value1': file.path}),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          SelectableText(
            file.path,
            key: const ValueKey<String>('ao3-sample-path'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            tr('screen.settings.ao3.screen.send_this_file_to_the_app_maker'),
            style: theme.textTheme.bodySmall,
          ),
        ],
        if (outcome != null &&
            !outcome.saved &&
            outcome.problem != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            outcome.problem!,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.error),
          ),
        ],
      ],
    );
  }

  Widget _syncCard(ThemeData theme, SyncService? sync) {
    return SettingsCard(
      title: tr('screen.settings.ao3.screen.import_and_sync'),
      children: <Widget>[
        Text(
          tr('screen.settings.ao3.screen.fic_tracker_reads_your_bookmarks_from'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        if (sync == null)
          InfoRow(
            icon: Icons.info_outline,
            label: tr('screen.settings.ao3.screen.sync_is_not_switched_on_in'),
          )
        else
          AnimatedBuilder(
            animation: sync,
            builder: (BuildContext context, Widget? child) {
              final SyncProgress? progress = sync.progress;
              final SyncOutcome? last = sync.lastOutcome;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (!sync.isRunning)
                    PagesPerImportControl(
                      settings: _settings ?? sync.settings,
                      onChanged: _saveSettings,
                      keyPrefix: 'import',
                      position: sync.importPosition ?? _position,
                      totalPages:
                          (sync.importPosition ?? _position)?.totalPages,
                      lastPage: (sync.importPosition ?? _position)?.lastPage,
                    ),
                  if (sync.isRunning && progress != null) ...<Widget>[
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      value: progress.total > 0
                          ? (progress.done / progress.total).clamp(0.0, 1.0)
                          : null,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      progress.total > 0
                          ? tr(
                              'screen.settings.ao3.screen.value1_value2_of_value3',
                              <String, String>{
                                  'value1': progress.message,
                                  'value2': '${progress.done}',
                                  'value3': '${progress.total}'
                                })
                          : progress.message,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (sync.isRunning)
                    Wrap(
                      spacing: 8,
                      children: <Widget>[
                        if (progress != null && progress.canPause)
                          OutlinedButton.icon(
                            key: const ValueKey<String>('sync-pause'),
                            onPressed: sync.pause,
                            icon: const Icon(Icons.pause),
                            label: Text(
                                tr('screen.reading.reading.plan.screen.pause')),
                          ),
                        if (progress != null && !progress.canPause)
                          OutlinedButton.icon(
                            key: const ValueKey<String>('sync-resume'),
                            onPressed: sync.resume,
                            icon: const Icon(Icons.play_arrow),
                            label: Text(
                                tr('screen.downloads.downloads.screen.resume')),
                          ),
                        TextButton.icon(
                          key: const ValueKey<String>('sync-cancel'),
                          onPressed: sync.cancel,
                          icon: const Icon(Icons.stop),
                          label: Text(
                              tr('screen.author.author.catalog.screen.stop')),
                        ),
                      ],
                    )
                  else ...<Widget>[
                    if ((sync.importPosition ?? _position) != null &&
                        !sync.isRunning)
                      ImportProgressPanel(
                        position: sync.importPosition ?? _position,
                        libraryCount: _libraryCount,
                        pagesPerImport:
                            (_settings ?? sync.settings).pagesPerImport,
                        busy: sync.isRunning,
                        keyPrefix: 'import',
                        onImportNext: _runImportNext,
                        onImportAllRemaining: _runImportAllRemaining,
                        onStartOver: _startImportOver,
                        onJump: _jumpImportTo,
                      ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        FilledButton.icon(
                          key: const ValueKey<String>('import-all'),
                          onPressed:
                              (_settings ?? sync.settings).pagesPerImport > 0
                                  ? _runImportNext
                                  : _runImport,
                          icon: const Icon(Icons.download),
                          label: (_settings ?? sync.settings).pagesPerImport > 0
                              ? Text(tr(
                                  'import.pages.next_button', <String, String>{
                                  'value1':
                                      '${(_settings ?? sync.settings).pagesPerImport}',
                                }))
                              : Text(tr(
                                  'screen.settings.ao3.screen.import_all_my_bookmarks_32')),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey<String>('sync-now'),
                          onPressed: () => _runSync(full: false),
                          icon: const Icon(Icons.sync),
                          label:
                              Text(tr('screen.settings.ao3.screen.sync_now')),
                        ),
                        TextButton.icon(
                          key: const ValueKey<String>('full-sync'),
                          onPressed: () => _runSync(full: true),
                          icon: const Icon(Icons.refresh),
                          label:
                              Text(tr('screen.settings.ao3.screen.full_sync')),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    last == null
                        ? tr('screen.settings.ao3.screen.last_sync_not_yet')
                        : tr(
                            'screen.settings.ao3.screen.last_sync_value1_value2',
                            <String, String>{
                                'value1': _dateText(
                                    last.finishedAt ?? last.startedAt),
                                'value2': _lastChangeText(last)
                              }),
                    key: const ValueKey<String>('last-sync-line'),
                    style: theme.textTheme.bodySmall,
                  ),
                  if (last?.error != null && last!.error!.isNotEmpty)
                    Text(
                      last.error!,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.error),
                    ),
                ],
              );
            },
          ),
        const SizedBox(height: 6),
        Text(
          tr('screen.settings.ao3.screen.routine_sync_reads_your_bookmark_pages'),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _scheduleCard(ThemeData theme) {
    final SyncSettings? settings = _settings;
    return SettingsCard(
      title: tr('screen.settings.ao3.screen.schedule'),
      children: <Widget>[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('sync-on-open'),
          value: settings?.syncOnOpen ?? true,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(syncOnOpen: value)),
          title: Text(tr('screen.settings.ao3.screen.sync_when_the_app_opens')),
        ),
        DropdownButtonFormField<int>(
          key: const ValueKey<String>('sync-every'),
          initialValue: settings?.everyHours ?? 24,
          decoration: InputDecoration(
            labelText:
                tr('screen.settings.ao3.screen.sync_while_the_app_is_open'),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          items: <DropdownMenuItem<int>>[
            DropdownMenuItem<int>(
                value: 24,
                child: Text(tr('screen.settings.ao3.screen.every_24_hours'))),
            DropdownMenuItem<int>(
                value: 12,
                child: Text(tr('screen.settings.ao3.screen.every_12_hours'))),
            DropdownMenuItem<int>(
                value: 6,
                child: Text(tr('screen.settings.ao3.screen.every_hours'))),
            DropdownMenuItem<int>(
                value: 1,
                child: Text(tr('screen.settings.ao3.screen.every_hour'))),
            DropdownMenuItem<int>(
                value: 0,
                child: Text(tr('screen.work.podfic.player.screen.off'))),
          ],
          onChanged: settings == null
              ? null
              : (int? value) {
                  if (value != null) {
                    _saveSettings(settings.copyWith(everyHours: value));
                  }
                },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('sync-wifi-only'),
          value: settings?.wifiOnly ?? false,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(wifiOnly: value)),
          title: Text(tr('screen.settings.ao3.screen.only_on_wi_fi')),
          subtitle: Text(
              tr('screen.settings.ao3.screen.saved_mobile_data_on_phone_sync')),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('sync-background'),
          value: settings?.background ?? true,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(background: value)),
          title: Text(tr('screen.settings.ao3.screen.run_in_the_background')),
          subtitle: Text(
            tr('screen.settings.ao3.screen.sync_runs_while_fic_tracker_is'),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('sync-notices'),
          value: settings?.notices ?? true,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(notices: value)),
          title: Text(
              tr('screen.settings.ao3.screen.tell_me_about_new_chapters_and')),
          subtitle: Text(
            tr('screen.settings.ao3.screen.new_chapters_on_fics_that_are'),
          ),
        ),
        Text(
          tr('screen.settings.ao3.screen.ao3_allows_one_request_at_time'),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _extrasCard(ThemeData theme) {
    final SyncSettings? settings = _settings;
    return SettingsCard(
      title: tr('screen.settings.ao3.screen.extra_lists'),
      children: <Widget>[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('import-history'),
          value: settings?.importHistory ?? false,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(importHistory: value)),
          title: Text(tr('screen.settings.ao3.screen.read_my_ao3_history')),
          subtitle: Text(
            tr('screen.settings.ao3.screen.history_never_marks_story_as_read'),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('import-marked-later'),
          value: settings?.importMarkedForLater ?? false,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(importMarkedForLater: value)),
          title:
              Text(tr('screen.settings.ao3.screen.put_marked_for_later_in_to')),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('check-authors'),
          value: settings?.checkFollowedAuthors ?? false,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(checkFollowedAuthors: value)),
          title: Text(
              tr('screen.settings.ao3.screen.look_for_new_fics_by_authors')),
          subtitle: Text(tr(
              'screen.settings.ao3.screen.each_author_costs_one_more_request')),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('import-history-now'),
              onPressed: settings == null ? null : _runHistory,
              icon: const Icon(Icons.history),
              label: Text(tr('screen.settings.ao3.screen.read_my_history_now')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('check-authors-now'),
              onPressed: settings == null ? null : _checkAuthors,
              icon: const Icon(Icons.group_outlined),
              label: Text(
                  tr('screen.settings.ao3.screen.check_authors_follow_now')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _addCard(ThemeData theme) {
    return SettingsCard(
      title: tr('screen.settings.ao3.screen.add_fic'),
      children: <Widget>[
        Text(
          tr('screen.settings.ao3.screen.paste_link_to_fic_on_ao3'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('add-link-field'),
          controller: _linkController,
          decoration: InputDecoration(
            labelText: tr('screen.settings.ao3.screen.link_to_fic'),
            hintText: 'https://archiveofourown.org/works/1234567',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (_) => _addLink(),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const ValueKey<String>('add-link-button'),
            onPressed: _addLink,
            icon: const Icon(Icons.add),
            label: Text(tr('screen.settings.ao3.screen.add_to_to_be_read')),
          ),
        ),
      ],
    );
  }

  Widget _noticesCard(ThemeData theme) {
    return SettingsCard(
      title: tr('screen.settings.ao3.screen.notices'),
      children: <Widget>[
        if (_notices.isEmpty)
          Text(tr('screen.settings.ao3.screen.nothing_new_yet'),
              style: theme.textTheme.bodyMedium)
        else
          ..._notices.take(8).map(
                (Notice notice) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        notice.isRead
                            ? Icons.mark_email_read_outlined
                            : Icons.mark_email_unread_outlined,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(notice.title,
                                style: theme.textTheme.bodyMedium),
                            Text(
                              tr(
                                  'screen.looking.looking.back.screen.value1_value2',
                                  <String, String>{
                                    'value1': _noticeKindLabel(notice.kind),
                                    'value2': _dateText(notice.createdAt)
                                  }),
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey<String>('mark-notices-read'),
            onPressed: _notices.isEmpty ? null : _markNoticesRead,
            child: Text(tr('screen.settings.ao3.screen.mark_all_as_read')),
          ),
        ),
      ],
    );
  }

  Widget _runsCard(ThemeData theme) {
    return SettingsCard(
      title: tr('screen.settings.ao3.screen.recent_syncs'),
      children: <Widget>[
        if (_runs.isEmpty)
          Text(tr('screen.settings.ao3.screen.no_syncs_yet'),
              style: theme.textTheme.bodyMedium)
        else
          ..._runs.map(
            (SyncRunRecord run) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                tr(
                    'screen.settings.ao3.screen.run_history_line',
                    <String, String>{
                      'value1': _dateText(run.startedAt),
                      'value2': _kindLabel(run.kind),
                      'value3': '${run.pagesRead}',
                      'value4': '${run.worksNew}',
                      'value5': '${run.worksChanged}',
                      'value6': '${run.worksSkipped}',
                      'value7': run.error == null || run.error!.isEmpty
                          ? ''
                          : tr('screen.export.import.screen.value1',
                              <String, String>{'value1': '${run.error}'})
                    }),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ),
      ],
    );
  }

  String _lastChangeText(SyncOutcome outcome) {
    return tr(
        'screen.settings.ao3.screen.value1_new_value2_changed_value3_pages',
        <String, String>{
          'value1': '${outcome.worksNew}',
          'value2': '${outcome.worksChanged}',
          'value3': '${outcome.pagesRead}'
        });
  }

  static String _dateText(DateTime? value) {
    if (value == null) {
      return 'never';
    }
    return DateFormat.yMMMd().add_Hm().format(value.toLocal());
  }

  static String _kindLabel(SyncKind kind) {
    switch (kind) {
      case SyncKind.importAll:
      case SyncKind.bookmarksOnly:
        return tr('help.import.topic');
      case SyncKind.routine:
        return tr('screen.settings.ao3.screen.routine_sync');
      case SyncKind.full:
        return tr('screen.settings.ao3.screen.full_sync');
      case SyncKind.history:
        return tr('screen.settings.ao3.screen.history');
      case SyncKind.authorCheck:
        return tr('screen.settings.ao3.screen.authors');
    }
  }

  static String _noticeKindLabel(NoticeKind kind) {
    switch (kind) {
      case NoticeKind.newChapter:
        return tr('screen.settings.ao3.screen.new_chapter');
      case NoticeKind.newWorkByAuthor:
        return tr('screen.settings.ao3.screen.new_fic');
      case NoticeKind.workHidden:
        return tr('screen.settings.ao3.screen.no_longer_shown');
      case NoticeKind.workDeleted:
        return tr('screen.settings.ao3.screen.removed_from_ao3');
      case NoticeKind.chapterEdited:
        return tr('screen.settings.ao3.screen.chapter_edited');
      case NoticeKind.chapterRemoved:
        return tr('screen.settings.ao3.screen.chapter_missing');
    }
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message, required this.ok});

  final String message;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = ok
        ? theme.colorScheme.surfaceContainerHighest
        : theme.colorScheme.errorContainer;
    final Color text =
        ok ? theme.colorScheme.onSurface : theme.colorScheme.onErrorContainer;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(message,
            style: theme.textTheme.bodyMedium?.copyWith(color: text)),
      ),
    );
  }
}
