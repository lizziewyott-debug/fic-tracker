/// The always-there Sync button, its status line, its menu and its panel.
///
/// Stage 1 runs the existing sync: one tap starts a routine sync, and a full
/// sync lives in the small menu. Pending bookmark tag edits are never sent by
/// a sync; they still need "Save to AO3". Nothing here makes AO3 requests of
/// its own.
library;

import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../app.dart';
import '../../core/ao3/diagnose/ao3_sample_service.dart';
import '../../core/ao3/fetch/ao3_source_status.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/strings.dart';
import '../../core/sync/import_page_math.dart';
import '../../core/sync/page_import_position.dart';
import '../../core/sync/sync_models.dart';
import '../../core/sync/sync_service.dart';
import '../../core/tags/tag_edit_store.dart';
import '../auth/sign_in_screen.dart';
import '../common/ao3_check_overlay.dart';
import '../library/gone_check_screen.dart';
import '../settings/backup_screen.dart';
import '../settings/page_import_screen.dart';
import '../settings/saved_pages_screen.dart';
import '../settings/sync_settings_screen.dart';
import '../sync/connect_ao3_guide.dart';
import '../sync/sync_report_screen.dart';

class SyncButton extends StatefulWidget {
  const SyncButton({
    super.key,
    this.compact = false,
    this.showStatusLine = true,
  });

  /// Icon only, for a collapsed rail or a phone top bar.
  final bool compact;

  /// The status line under the button. Off in the More menu and top bars.
  final bool showStatusLine;

  @override
  State<SyncButton> createState() => SyncButtonState();
}

class SyncButtonState extends State<SyncButton> {
  SyncService? _service;
  Timer? _tick;
  bool _signedIn = false;
  bool _needsCheck = false;
  bool _blocked = false;
  bool _needsSignInLast = false;
  bool _failedLast = false;
  SyncRunRecord? _lastRun;
  int _unreadNotices = 0;
  int _pendingEdits = 0;
  int _failedDownloads = 0;
  bool _wasRunning = false;
  bool _tryAnotherWay = false;
  ImportPosition? _importPosition;
  int _importCount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final AppScope scope = AppScope.of(context);
    final SyncService? service = scope.syncService;
    if (service != _service) {
      _service?.removeListener(_serviceChanged);
      _service = service;
      _service?.addListener(_serviceChanged);
      _loadStatus();
    }
    _tick ??= Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _service?.removeListener(_serviceChanged);
    _tick?.cancel();
    super.dispose();
  }

  void _serviceChanged() {
    if (!mounted) {
      return;
    }
    final bool running = _service?.isRunning ?? false;
    if (_wasRunning && !running) {
      _loadStatus();
      final SyncOutcome? outcome = _service?.lastOutcome;
      if (outcome != null) {
        _announceOutcome(outcome);
        if (outcome.needsSignIn) {
          _say(tr('shell.sync.needs_attention'), ok: false);
        } else if (outcome.error != null) {
          _say(tr('shell.sync.error_announce'), ok: false);
        }
      }
    }
    _wasRunning = running;
    setState(() {});
  }

  Future<void> _loadStatus() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final SyncService? service = scope.syncService;
    bool signedIn = false;
    bool needsCheck = false;
    bool blocked = false;
    bool needsSignInLast = false;
    bool failedLast = false;
    SyncRunRecord? lastRun;
    int unread = 0;
    int pending = 0;
    int failedDownloads = 0;
    ImportPosition? importPosition;
    int importCount = 0;
    if (service != null) {
      try {
        signedIn = await service.isSignedIn();
      } on Object {
        signedIn = false;
      }
      try {
        final dynamic gate = gateOf(service.source);
        if (gate != null) {
          blocked = gate.isBlocked == true;
          needsCheck = gate.blockedReason == 'challenge';
        }
      } on Object {
        blocked = false;
        needsCheck = false;
      }
      try {
        final List<SyncRunRecord> runs = await service.recentRuns(limit: 1);
        lastRun = runs.isEmpty ? null : runs.first;
        failedLast = lastRun?.state == 'failed' || lastRun?.state == 'stopped';
        needsSignInLast = service.lastOutcome?.needsSignIn == true ||
            (lastRun?.state == 'failed' &&
                (lastRun?.error ?? '').toLowerCase().contains('sign'));
      } on Object {
        lastRun = null;
      }
      try {
        unread = await service.unreadNoticeCount();
      } on Object {
        unread = 0;
      }
      try {
        importPosition = await service.refreshImportPosition();
        if (importPosition != null && importPosition.hasRemaining) {
          importCount = (await scope.workDao.all()).length;
        }
      } on Object {
        importPosition = null;
      }
    }
    try {
      pending =
          (await TagEditStore.fromAppDatabase(scope.database).waiting()).length;
    } on Object {
      pending = 0;
    }
    try {
      failedDownloads = (await scope.downloadQueue.latestJob())?.failed ?? 0;
    } on Object {
      failedDownloads = 0;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _signedIn = signedIn;
      _needsCheck = needsCheck;
      _blocked = blocked;
      _needsSignInLast = needsSignInLast;
      _failedLast = failedLast;
      _lastRun = lastRun;
      _unreadNotices = unread;
      _pendingEdits = pending;
      _failedDownloads = failedDownloads;
      _importPosition = importPosition;
      _importCount = importCount;
    });
  }

  void _announce(String message) {
    if (message.trim().isEmpty) {
      return;
    }
    try {
      SemanticsService.announce(message, Directionality.of(context));
    } on Object {
      // A screen reader is a help, never a reason to fail a sync.
    }
  }

  void _announceOutcome(SyncOutcome outcome) {
    if (outcome.isSuccess) {
      _announce(tr('shell.sync.finish_announce'));
    } else if (outcome.needsSignIn) {
      _announce(tr('shell.sync.sign_in_to_sync'));
    } else if (outcome.error != null) {
      _announce(tr('shell.sync.error_announce'));
    }
  }

  void _say(String message, {bool ok = true}) {
    if (!mounted) {
      return;
    }
    final ThemeData theme = Theme.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: ok ? null : theme.colorScheme.errorContainer,
      duration: Duration(seconds: ok ? 3 : 6),
    ));
  }

  bool get _blockedByMode {
    final AppScope scope = AppScope.of(context);
    return scope.demoMode || scope.safeMode;
  }

  /// Starts a routine or full sync, for the shell's keyboard shortcut.
  Future<void> triggerSync({bool full = false}) => _start(full: full);

  /// Opens the small menu, for the shell's keyboard help or tests.
  Future<void> openMenu() => _showMenu();

  Future<void> _start({bool full = false}) async {
    final AppScope scope = AppScope.of(context);
    final SyncService? service = scope.syncService;
    if (service == null) {
      _say(tr('shell.sync.off'));
      return;
    }
    if (_blockedByMode) {
      _say(
        tr(scope.safeMode
            ? 'shell.sync.blocked_safe'
            : 'shell.sync.blocked_demo'),
        ok: false,
      );
      return;
    }
    if (service.needsFix) {
      await _fixIt(service);
      return;
    }
    if (!_signedIn) {
      await _openGuide();
      return;
    }
    if (_needsCheck) {
      await _completeAo3Check();
      return;
    }
    if (_blocked) {
      await _showPanel();
      return;
    }
    if (service.isRunning) {
      await _showPanel();
      return;
    }
    if (!full) {
      final ImportPosition? pos = await service.refreshImportPosition();
      if (pos != null && pos.hasRemaining) {
        _announce(tr('shell.sync.start_announce'));
        unawaited(_runOutcome(service, service.continueImport()));
        return;
      }
    }
    _announce(tr('shell.sync.start_announce'));
    unawaited(_runSync(service, full: full));
  }

  Future<void> _runSync(SyncService service, {required bool full}) async {
    await _runOutcome(service, service.syncNow(full: full));
  }

  Future<void> _runOutcome(
      SyncService service, Future<SyncOutcome> future) async {
    try {
      final SyncOutcome outcome = await future;
      if (!mounted) {
        return;
      }
      _tryAnotherWay = outcome.error != null &&
          !outcome.needsSignIn &&
          (outcome.kind == SyncKind.importAll ||
              outcome.kind == SyncKind.bookmarksOnly ||
              outcome.kind == SyncKind.full);
      _announceOutcome(outcome);
      if (outcome.needsSignIn) {
        _say(tr('shell.sync.needs_attention'), ok: false);
      } else if (outcome.error != null) {
        _say('${tr('shell.sync.error_announce')} ${outcome.error}', ok: false);
      }
      await _loadStatus();
      if (mounted) {
        setState(() {});
      }
    } on Object {
      if (mounted) {
        _announce(tr('shell.sync.error_announce'));
        _say(tr('shell.sync.error_announce'), ok: false);
      }
    }
  }

  Future<void> _openGuide() async {
    if (!mounted) {
      return;
    }
    final ConnectGuideResult? result =
        await Navigator.of(context).push<ConnectGuideResult>(
      MaterialPageRoute<ConnectGuideResult>(
        builder: (BuildContext _) => const ConnectAo3Guide(),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    final SyncService? service = _service;
    if (service == null || _blockedByMode) {
      return;
    }
    await _loadStatus();
    if (!mounted) {
      return;
    }
    if (service.isRunning) {
      await _showPanel();
      return;
    }
    _announce(tr('shell.sync.start_announce'));
    unawaited(_runOutcome(
      service,
      result.everything ? service.importAll() : service.importBookmarksOnly(),
    ));
    await _showPanel();
  }

  /// Opens the browser for a sign-in page or an AO3 check, then lets the
  /// waiting sync carry on from where it stopped.
  Future<void> _fixIt(SyncService service) async {
    final String? kind = service.fixKind;
    if (kind == 'signIn') {
      final AppScope scope = AppScope.of(context);
      final SessionStore? store = scope.ao3SessionStore;
      if (store != null) {
        final Ao3SignInResult? result =
            await Navigator.of(context).push<Ao3SignInResult>(
          MaterialPageRoute<Ao3SignInResult>(
            builder: (BuildContext _) => SignInScreen(store: store),
          ),
        );
        if (!mounted) {
          return;
        }
        if (result != null &&
            result.session == null &&
            result.username != null) {
          await store.save(Ao3Session(
            cookie: 'built-in-browser',
            username: result.username!,
            savedAt: DateTime.now(),
            lastCheckedAt: DateTime.now(),
          ));
        }
        await _loadStatus();
      }
    } else if (Ao3CheckBrowser().supported) {
      await Ao3Check.open();
    }
    if (!mounted) {
      return;
    }
    if (service.needsFix) {
      service.continueAfterFix();
      _say(tr('shell.sync.fix_continue'));
    }
  }

  Future<void> _signInAndSync() async {
    await _openGuide();
  }

  Future<void> _completeAo3Check() async {
    if (Ao3CheckBrowser().supported) {
      await Ao3Check.open();
      if (!mounted) {
        return;
      }
      _needsCheck = false;
      _blocked = false;
      await _loadStatus();
      if (mounted && _signedIn && (_service?.isRunning ?? false) == false) {
        await _start();
      }
    } else {
      // No built-in browser on this build: open the Sync settings instead.
      if (mounted) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => const SyncSettingsScreen(),
          ),
        );
        await _loadStatus();
      }
    }
  }

  Future<void> _pauseOrResume() async {
    final SyncService? service = _service;
    if (service == null || !service.isRunning) {
      return;
    }
    if (service.isPaused) {
      service.resume();
      _announce(tr('shell.sync.resume'));
    } else {
      service.pause();
      _announce(tr('shell.sync.pause'));
    }
    setState(() {});
  }

  Future<void> _cancel() async {
    final SyncService? service = _service;
    if (service == null || !service.isRunning) {
      return;
    }
    service.cancel();
    _announce(tr('shell.sync.cancel_done'));
    setState(() {});
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => const SyncSettingsScreen(),
      ),
    );
    await _loadStatus();
  }

  Future<void> _saveSample() async {
    final AppScope scope = AppScope.of(context);
    final SyncService? service = scope.syncService;
    if (service == null) {
      _say(tr('shell.sync.off'), ok: false);
      return;
    }
    final String? username = await service.signedInUsername();
    final Ao3SampleService sample = Ao3SampleService(
      source: service.source,
      folder: Ao3SampleService.folderIn(scope.rootFolder),
      username: username,
    );
    final Ao3SampleOutcome outcome = await sample.captureBookmarks();
    if (!mounted) {
      return;
    }
    _say(
      outcome.saved
          ? tr('sync.settings.sample_saved')
          : (outcome.problem ?? tr('sync.settings.sample_failed')),
      ok: outcome.saved,
    );
  }

  /// The extra actions, kept out of the progress panel.
  Future<void> _showMoreOptions({bool tryAnotherWay = false}) async {
    if (!mounted) {
      return;
    }
    final SyncService? service = _service;
    final bool running = service?.isRunning ?? false;
    final bool signedIn = _signedIn;
    final bool off = _blockedByMode;
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheet) {
        Widget item(String value, IconData icon, String label,
            {bool enabled = true}) {
          return ListTile(
            key: ValueKey<String>('more-$value'),
            enabled: enabled,
            leading: Icon(icon),
            title: Text(label),
            onTap: enabled ? () => Navigator.of(sheet).pop(value) : null,
          );
        }

        final List<Widget> items = tryAnotherWay
            ? <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(tr('shell.sync.try_another_way_body')),
                ),
                item('page-import', Icons.article_outlined,
                    tr('sync.settings.tool_page_by_page')),
                item('saved-pages', Icons.folder_open,
                    tr('sync.settings.tool_saved_pages')),
              ]
            : <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(tr('shell.sync.more_title'),
                      style: Theme.of(sheet).textTheme.titleMedium),
                ),
                if (_importPosition != null && _importPosition!.hasRemaining)
                  item(
                    'continue-import',
                    Icons.download_outlined,
                    continueImportLabel(
                      pagesPerImport: service?.settings.pagesPerImport ?? 0,
                      pagesLeft: _importPosition!.pagesLeft,
                      topPending: _importPosition!.topPending,
                    ),
                    enabled: !off && !running,
                  ),
                item('import-all', Icons.download_outlined,
                    tr('sync.settings.tool_import_all'),
                    enabled: !off && !running),
                item('full-sync', Icons.sync_alt, tr('shell.sync.full'),
                    enabled: !off && !running && signedIn),
                item('gone-check', Icons.search_off,
                    tr('sync.settings.tool_gone'),
                    enabled: !off && !running),
                const Divider(height: 1),
                item('page-import', Icons.article_outlined,
                    tr('sync.settings.tool_page_by_page'),
                    enabled: !off),
                item('saved-pages', Icons.folder_open,
                    tr('sync.settings.tool_saved_pages'),
                    enabled: !off),
                const Divider(height: 1),
                item('report', Icons.receipt_long_outlined,
                    tr('shell.sync.report')),
                item('authors', Icons.people_outline,
                    tr('sync.settings.tool_authors'),
                    enabled: !off && !running && signedIn),
                item('settings', Icons.settings_outlined,
                    tr('shell.sync.settings')),
                item(
                    'backups', Icons.backup_outlined, tr('shell.sync.backups')),
                item('sample', Icons.science_outlined,
                    tr('sync.settings.tool_sample'),
                    enabled: !off && !running && signedIn),
                const SizedBox(height: 8),
              ];
        return SafeArea(
          child: SingleChildScrollView(
            key: const ValueKey<String>('sync-more-sheet'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: items,
            ),
          ),
        );
      },
    );
    if (!mounted || picked == null) {
      return;
    }
    await _handleMore(picked);
  }

  Future<void> _handleMore(String picked) async {
    final SyncService? service = _service;
    switch (picked) {
      case 'continue-import':
        if (service == null) {
          return;
        }
        _announce(tr('shell.sync.start_announce'));
        unawaited(_runOutcome(service, service.continueImport()));
      case 'import-all':
        if (service == null) {
          return;
        }
        _announce(tr('shell.sync.start_announce'));
        unawaited(_runOutcome(service, service.importAll()));
      case 'full-sync':
        await _start(full: true);
      case 'gone-check':
        await GoneCheckScreen.open(context);
      case 'page-import':
        await PageImportScreen.open(context);
      case 'saved-pages':
        await SavedPagesScreen.open(context);
      case 'report':
        await SyncReportScreen.open(context);
      case 'authors':
        if (service == null) {
          return;
        }
        await _runOutcome(service, service.checkFollowedAuthors());
      case 'settings':
        await _openSettings();
      case 'backups':
        await _openBackups();
      case 'sample':
        await _saveSample();
    }
  }

  Future<void> _openBackups() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => const BackupScreen(),
      ),
    );
  }

  Future<void> _showPanel() async {
    if (!mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        final AppScope scope = AppScope.of(sheetContext);
        final SyncService? service = scope.syncService;
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            Widget content;
            if (service == null) {
              content = Text(tr('shell.sync.off'));
            } else {
              content = ListenableBuilder(
                listenable: service,
                builder: (BuildContext context, Widget? _) =>
                    _panelBody(context, service, setSheetState),
              );
            }
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            tr('shell.sync.panel_title'),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          key: const ValueKey<String>('sync-panel-close'),
                          tooltip: tr('shell.sync.close'),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: SingleChildScrollView(
                        key: const ValueKey<String>('sync-panel'),
                        child: content,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    await _loadStatus();
  }

  Widget _panelBody(
    BuildContext context,
    SyncService service,
    StateSetter setSheetState,
  ) {
    final ThemeData theme = Theme.of(context);
    final SyncProgress? progress = service.progress;
    final List<Widget> rows = <Widget>[];
    if (!_signedIn) {
      rows.add(Text(tr('shell.sync.signed_in_needed')));
      rows.add(const SizedBox(height: 10));
      rows.add(FilledButton.icon(
        key: const ValueKey<String>('sync-panel-sign-in'),
        onPressed: () async {
          Navigator.of(context).pop();
          await _signInAndSync();
        },
        icon: const Icon(Icons.login),
        label: Text(tr('shell.sync.sign_in_button')),
      ));
      rows.add(const SizedBox(height: 10));
    }
    if (service.needsFix) {
      rows.add(Card(
        color: theme.colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                progress?.message.trim().isNotEmpty == true
                    ? progress!.message
                    : tr('shell.sync.fix_needed'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const ValueKey<String>('sync-fix-it'),
                onPressed: () async {
                  Navigator.of(context).pop();
                  await _fixIt(service);
                },
                icon: const Icon(Icons.build_outlined),
                label: Text(tr('shell.sync.fix_button')),
              ),
            ],
          ),
        ),
      ));
      rows.add(const SizedBox(height: 10));
    }
    if (_needsCheck) {
      rows.add(Card(
        color: theme.colorScheme.errorContainer,
        child: ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(tr('shell.sync.complete_check')),
          trailing: FilledButton(
            key: const ValueKey<String>('sync-panel-check'),
            onPressed: () async {
              Navigator.of(context).pop();
              await _completeAo3Check();
            },
            child: Text(tr('shell.sync.complete_check_button')),
          ),
        ),
      ));
      rows.add(const SizedBox(height: 10));
    }
    final ImportPosition? pendingPos =
        service.importPosition ?? _importPosition;
    if (!service.isRunning && pendingPos != null && pendingPos.hasRemaining) {
      rows.add(Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(importProgressText(pendingPos, libraryCount: _importCount)),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const ValueKey<String>('sync-panel-continue'),
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(_runOutcome(service, service.continueImport()));
                },
                icon: const Icon(Icons.download_outlined),
                label: Text(continueImportLabel(
                  pagesPerImport: service.settings.pagesPerImport,
                  pagesLeft: pendingPos.pagesLeft,
                  topPending: pendingPos.topPending,
                )),
              ),
            ],
          ),
        ),
      ));
      rows.add(const SizedBox(height: 10));
    }
    if (service.isRunning) {
      final double? value =
          progress != null && progress.total > 0 ? progress.fraction : null;
      final String message = progress?.message.trim().isNotEmpty == true
          ? progress!.message
          : (service.isPaused
              ? tr('shell.sync.paused')
              : tr('shell.sync.running'));
      rows.add(LinearProgressIndicator(value: value));
      rows.add(const SizedBox(height: 8));
      rows.add(Text(message));
      if (progress != null && progress.total > 0) {
        rows.add(Text(tr('shell.sync.progress_value', <String, String>{
          'value1': '${progress.done}',
          'value2': '${progress.total}',
        })));
      }
      rows.add(const SizedBox(height: 10));
      rows.add(Row(
        children: <Widget>[
          FilledButton.icon(
            key: const ValueKey<String>('sync-pause'),
            onPressed: () {
              _pauseOrResume();
              setSheetState(() {});
            },
            icon: Icon(service.isPaused ? Icons.play_arrow : Icons.pause),
            label: Text(tr(
                service.isPaused ? 'shell.sync.resume' : 'shell.sync.pause')),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-cancel'),
            onPressed: () {
              _cancel();
              setSheetState(() {});
            },
            icon: const Icon(Icons.stop),
            label: Text(tr('shell.sync.cancel')),
          ),
        ],
      ));
    }
    final SyncOutcome? outcome = service.lastOutcome;
    if (outcome != null && !service.isRunning) {
      rows.add(const SizedBox(height: 12));
      rows.add(Text(
        outcome.summary,
        style: theme.textTheme.bodyMedium,
      ));
    }
    rows.add(const SizedBox(height: 12));
    rows.add(Text(
      tr('shell.sync.latest'),
      style: theme.textTheme.titleMedium,
    ));
    rows.add(const SizedBox(height: 6));
    if (_lastRun == null) {
      rows.add(Text(tr('shell.sync.no_runs')));
    } else {
      final SyncRunRecord run = _lastRun!;
      rows.add(Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(run.kind.label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600)),
              Text(_timeLine(run)),
              Text(tr('shell.sync.run_counts', <String, String>{
                'value1': '${run.pagesRead}',
                'value2': '${run.worksSeen}',
                'value3': '${run.worksNew}',
                'value4': '${run.worksChanged}',
                'value5': '${run.worksFlagged}',
              })),
              if (run.error != null && run.error!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr('shell.sync.error_with_value',
                        <String, String>{'value1': run.error!}),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ));
    }
    rows.add(const SizedBox(height: 8));
    if (_tryAnotherWay && !service.isRunning) {
      rows.add(OutlinedButton.icon(
        key: const ValueKey<String>('sync-try-another-way'),
        onPressed: () {
          Navigator.of(context).pop();
          _showMoreOptions(tryAnotherWay: true);
        },
        icon: const Icon(Icons.alt_route),
        label: Text(tr('shell.sync.try_another_way')),
      ));
      rows.add(const SizedBox(height: 8));
    }
    rows.add(Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        FilledButton.icon(
          key: const ValueKey<String>('sync-panel-more'),
          onPressed: () {
            Navigator.of(context).pop();
            _showMoreOptions();
          },
          icon: const Icon(Icons.more_horiz),
          label: Text(tr('shell.sync.more_options')),
        ),
        OutlinedButton.icon(
          key: const ValueKey<String>('sync-open-report'),
          onPressed: () {
            Navigator.of(context).pop();
            SyncReportScreen.open(context);
          },
          icon: const Icon(Icons.receipt_long_outlined),
          label: Text(tr('shell.sync.report')),
        ),
      ],
    ));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Future<void> _showMenu({Offset? at}) async {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    final Offset position = at ??
        (box == null
            ? const Offset(80, 120)
            : box.localToGlobal(Offset(0, box.size.height)));
    final SyncService? service = _service;
    final bool running = service?.isRunning ?? false;
    final bool paused = service?.isPaused ?? false;
    final String? picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx + 1,
        position.dy + 1,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'quick',
          enabled: !running && _service != null,
          child: Row(children: <Widget>[
            const Icon(Icons.sync, size: 18),
            const SizedBox(width: 8),
            Flexible(child: Text(tr('shell.sync.quick'))),
          ]),
        ),
        PopupMenuItem<String>(
          value: 'full',
          enabled: !running && _service != null,
          child: Row(children: <Widget>[
            const Icon(Icons.sync_alt, size: 18),
            const SizedBox(width: 8),
            Flexible(child: Text(tr('shell.sync.full'))),
          ]),
        ),
        if (running)
          PopupMenuItem<String>(
            value: paused ? 'resume' : 'pause',
            child: Row(children: <Widget>[
              Icon(paused ? Icons.play_arrow : Icons.pause, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child:
                    Text(tr(paused ? 'shell.sync.resume' : 'shell.sync.pause')),
              ),
            ]),
          ),
        if (running)
          PopupMenuItem<String>(
            value: 'cancel',
            child: Row(children: <Widget>[
              const Icon(Icons.stop, size: 18),
              const SizedBox(width: 8),
              Flexible(child: Text(tr('shell.sync.cancel'))),
            ]),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: 'report',
          child: Row(children: <Widget>[
            const Icon(Icons.receipt_long_outlined, size: 18),
            const SizedBox(width: 8),
            Flexible(child: Text(tr('shell.sync.report'))),
          ]),
        ),
        PopupMenuItem<String>(
          value: 'settings',
          child: Row(children: <Widget>[
            const Icon(Icons.settings_outlined, size: 18),
            const SizedBox(width: 8),
            Flexible(child: Text(tr('shell.sync.settings'))),
          ]),
        ),
        PopupMenuItem<String>(
          key: const ValueKey<String>('sync-menu-more'),
          value: 'more',
          child: Row(children: <Widget>[
            const Icon(Icons.more_horiz, size: 18),
            const SizedBox(width: 8),
            Flexible(child: Text(tr('shell.sync.more_options'))),
          ]),
        ),
      ],
    );
    if (!mounted || picked == null) {
      return;
    }
    switch (picked) {
      case 'quick':
        await _start();
      case 'full':
        await _start(full: true);
      case 'pause':
      case 'resume':
        await _pauseOrResume();
      case 'cancel':
        await _cancel();
      case 'report':
        await SyncReportScreen.open(context);
      case 'settings':
        await _openSettings();
      case 'more':
        await _showMoreOptions();
    }
  }

  String _ago(DateTime? when) {
    if (when == null) {
      return tr('shell.sync.never_synced');
    }
    final Duration diff = DateTime.now().difference(when);
    if (diff.inMinutes < 1) {
      return tr('shell.sync.synced_just_now');
    }
    if (diff.inHours < 1) {
      return tr('shell.sync.synced_minutes_ago',
          <String, String>{'value1': '${diff.inMinutes}'});
    }
    if (diff.inDays < 1) {
      return tr('shell.sync.synced_hours_ago',
          <String, String>{'value1': '${diff.inHours}'});
    }
    return tr('shell.sync.synced_days_ago',
        <String, String>{'value1': '${diff.inDays}'});
  }

  String _timeLine(SyncRunRecord run) {
    final String when = _ago(run.finishedAt ?? run.startedAt);
    return when;
  }

  String _statusText() {
    if (_service == null) {
      return tr('shell.sync.off');
    }
    if (_service!.needsFix) {
      return tr('shell.sync.fix_needed');
    }
    if (_service!.isRunning) {
      final SyncProgress? progress = _service!.progress;
      if (_service!.isPaused) {
        return tr('shell.sync.paused');
      }
      final String message = progress?.message.trim() ?? '';
      if (message.isNotEmpty) {
        if (progress != null && progress.total > 0) {
          return tr('shell.sync.live_with_pages', <String, String>{
            'value1': message,
            'value2': '${progress.done}',
            'value3': '${progress.total}',
          });
        }
        return message;
      }
      if (progress != null && progress.total > 0) {
        return tr('shell.sync.progress_value', <String, String>{
          'value1': '${progress.done}',
          'value2': '${progress.total}',
        });
      }
      return tr('shell.sync.running');
    }
    if (_needsCheck) {
      return tr('shell.sync.complete_check');
    }
    if (_blocked ||
        _needsSignInLast ||
        _failedLast ||
        _service!.lastOutcome?.error != null) {
      return tr('shell.sync.needs_attention');
    }
    if (!_signedIn) {
      return tr('shell.sync.sign_in_to_sync');
    }
    if (_importPosition != null && _importPosition!.hasRemaining) {
      return importProgressText(_importPosition!, libraryCount: _importCount);
    }
    return _ago(_lastRun?.finishedAt ?? _lastRun?.startedAt);
  }

  String _buttonLabel() {
    if (_service == null) {
      return tr('shell.sync.off');
    }
    if (_service!.needsFix) {
      return tr('shell.sync.fix_button');
    }
    if (_service!.isRunning) {
      return tr('shell.sync.running');
    }
    if (_needsCheck) {
      return tr('shell.sync.complete_check');
    }
    if (_blocked) {
      return tr('shell.sync.needs_attention');
    }
    if (!_signedIn) {
      return tr('shell.sync.sign_in');
    }
    if (_importPosition != null && _importPosition!.hasRemaining) {
      return continueImportLabel(
        pagesPerImport: _service!.settings.pagesPerImport,
        pagesLeft: _importPosition!.pagesLeft,
        topPending: _importPosition!.topPending,
      );
    }
    return tr('shell.sync.button');
  }

  int get _problemCount {
    int count = 0;
    if (_needsSignInLast || _failedLast) {
      count++;
    }
    if (_blocked || _failedDownloads > 0) {
      count++;
    }
    if (_pendingEdits > 0) {
      count++;
    }
    return count;
  }

  /// A badge count other widgets can use for the Library icon.
  int get unreadNotices => _unreadNotices;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SyncService? service = _service;
    final bool running = service?.isRunning ?? false;
    final SyncProgress? progress = service?.progress;
    final bool paused = service?.isPaused ?? false;
    final bool showSignIn = _signedIn == false && service != null;
    final bool check = _needsCheck;
    final String label = _buttonLabel();
    final String status = _statusText();
    final double? ring = running && progress != null && progress.total > 0
        ? progress.fraction
        : null;

    final Widget buttonCore = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: 20,
          height: 20,
          child: running && ring != null
              ? CircularProgressIndicator(value: ring, strokeWidth: 2.5)
              : Icon(
                  check
                      ? Icons.verified_user_outlined
                      : showSignIn
                          ? Icons.login
                          : Icons.sync,
                  size: 20,
                ),
        ),
        if (!widget.compact) ...<Widget>[
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ],
      ],
    );

    void onMainPressed() {
      if (running && !(service?.needsFix ?? false)) {
        _showPanel();
      } else if (service?.needsFix ?? false) {
        if (running) {
          _showPanel();
        } else {
          _fixIt(service!);
        }
      } else if (showSignIn) {
        _openGuide();
      } else if (check) {
        _completeAo3Check();
      } else {
        _start();
      }
    }

    final Widget mainButton = MergeSemantics(
      child: Semantics(
        label: label,
        hint: status,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: FilledButton(
            key: const ValueKey<String>('sync-button-main'),
            onPressed: onMainPressed,
            style: FilledButton.styleFrom(
              padding: widget.compact
                  ? const EdgeInsets.all(6)
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              minimumSize: widget.compact ? const Size(40, 40) : null,
              tapTargetSize:
                  widget.compact ? MaterialTapTargetSize.shrinkWrap : null,
            ),
            child: widget.compact
                ? Badge(
                    isLabelVisible: _problemCount > 0 || _unreadNotices > 0,
                    label:
                        Text('${_problemCount + (_unreadNotices > 0 ? 1 : 0)}'),
                    child: buttonCore,
                  )
                : buttonCore,
          ),
        ),
      ),
    );

    if (widget.compact) {
      return GestureDetector(
        onSecondaryTapDown: (TapDownDetails details) =>
            _showMenu(at: details.globalPosition),
        onLongPressStart: (LongPressStartDetails details) =>
            _showMenu(at: details.globalPosition),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            keyedSubtree(mainButton),
            IconButton(
              key: const ValueKey<String>('sync-button-menu'),
              tooltip: tr('shell.sync.more_options'),
              onPressed: () => _showMenu(),
              icon: const Icon(Icons.arrow_drop_down),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 24, height: 40),
              style: IconButton.styleFrom(
                minimumSize: const Size(24, 40),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GestureDetector(
          onSecondaryTapDown: (TapDownDetails details) =>
              _showMenu(at: details.globalPosition),
          onLongPressStart: (LongPressStartDetails details) =>
              _showMenu(at: details.globalPosition),
          child: Row(
            children: <Widget>[
              Expanded(child: keyedSubtree(mainButton)),
              IconButton(
                key: const ValueKey<String>('sync-button-menu'),
                tooltip: tr('shell.sync.more_options'),
                onPressed: () => _showMenu(),
                icon: const Icon(Icons.arrow_drop_down),
              ),
            ],
          ),
        ),
        if (widget.showStatusLine) ...<Widget>[
          const SizedBox(height: 2),
          InkWell(
            key: const ValueKey<String>('sync-status-line'),
            borderRadius: BorderRadius.circular(6),
            onTap: _showPanel,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: <Widget>[
                  Icon(
                    paused
                        ? Icons.pause_circle_outline
                        : running
                            ? Icons.autorenew
                            : (_needsSignInLast || _failedLast)
                                ? Icons.error_outline
                                : Icons.cloud_done_outlined,
                    size: 14,
                    color: (_needsSignInLast || _failedLast) && !running
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: (_needsSignInLast || _failedLast) && !running
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget keyedSubtree(Widget child) => child;
}

/// A small Sync button for a phone top bar. It is the same widget, icon only.
class SyncBarButton extends StatelessWidget {
  const SyncBarButton({super.key});

  @override
  Widget build(BuildContext context) {
    return const SyncButton(compact: true, showStatusLine: false);
  }
}

/// True on Android, where a long press opens the menu too.
bool get isAndroidPhone => defaultTargetPlatform == TargetPlatform.android;
