/// Settings: the AO3 account, import and sync.
///
/// Everything on this screen talks to AO3 in one way only, AO3 to the app. The
/// screen never sends a change to AO3, and it has no delete action.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/auth/secure_session_store.dart';
import '../../core/auth/session.dart';
import '../../core/models/work.dart';
import '../../core/sync/sync_models.dart';
import '../../core/sync/sync_service.dart';
import '../auth/sign_in_screen.dart';
import '../library/gone_check_screen.dart';
import 'settings_widgets.dart';
import '../../core/i18n/strings.dart';

/// The AO3 and sync settings, in the same card style as the other settings.
class Ao3Screen extends StatefulWidget {
  const Ao3Screen({super.key, this.sessionStore});

  /// Where the session is kept. A test passes a fake.
  final SessionStore? sessionStore;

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
  String? _message;
  bool _messageOk = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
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
            <String, String>{'value1': '$error'});
      });
    }
  }

  Future<void> _read() async {
    if (!mounted) {
      return;
    }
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
    final List<SyncRunRecord> runs = await sync.recentRuns(limit: 5);
    final List<Notice> notices = await sync.notices();
    if (!mounted) {
      return;
    }
    setState(() {
      _settings = sync.settings;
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
    await _load();
  }

  Future<bool> _confirmImport() async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('screen.settings.ao3.screen.import_all_my_bookmarks')),
        content: Text(
          tr('screen.settings.ao3.screen.fic_tracker_reads_every_page_of'),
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

  Future<void> _runImport() async {
    if (_blockedByDemo()) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null || !await _confirmImport() || !mounted) {
      return;
    }
    final SyncOutcome outcome = await sync.importAll();
    _report(outcome);
    await _load();
  }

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
              _accountCard(theme),
              const SizedBox(height: 16),
              _syncCard(theme, sync),
              const SizedBox(height: 16),
              _scheduleCard(theme),
              const SizedBox(height: 16),
              _extrasCard(theme),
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
                  if (progress != null) ...<Widget>[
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
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        FilledButton.icon(
                          key: const ValueKey<String>('import-all'),
                          onPressed: _runImport,
                          icon: const Icon(Icons.download),
                          label: Text(tr(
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
                    'screen.settings.ao3.screen.value1_value2_value3_new_value4_changed',
                    <String, String>{
                      'value1': _dateText(run.startedAt),
                      'value2': _kindLabel(run.kind),
                      'value3': '${run.worksNew}',
                      'value4': '${run.worksChanged}',
                      'value5': run.error == null || run.error!.isEmpty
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
