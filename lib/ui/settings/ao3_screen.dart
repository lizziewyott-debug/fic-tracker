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

  /// The session store: a test's fake, the app's store (encrypted storage on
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
        _message = 'The AO3 settings could not be read: $error';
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
    if (!mounted || _demoBlocksAo3(context)) {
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
      _say('Signed in to AO3.');
    } else if (result.username != null) {
      // Windows keeps the session inside the built-in browser, where AO3's
      // own cookie lives. The app only notes who is signed in.
      await _store.save(Ao3Session(
        cookie: 'built-in-browser',
        username: result.username,
        savedAt: DateTime.now(),
        lastCheckedAt: DateTime.now(),
      ));
      _say('Signed in to AO3 as ${result.username}.');
    } else if (result.problem != null) {
      _say(result.problem!, ok: false);
    } else {
      _say('Canceled. Nothing was changed.');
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
        title: const Text('Sign out of AO3?'),
        content: const Text(
          'This deletes the saved AO3 session on this device. Your library and '
          'your downloaded stories stay exactly as they are. Sync will ask you '
          'to sign in again.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep me signed in'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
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
        title: const Text('Import all my bookmarks?'),
        content: const Text(
          'Fic Tracker reads every page of your bookmarks, then each fic page, '
          'one request at a time and at least 5 seconds apart. AO3 asks for '
          'that, so a big library takes a long time. You can pause or stop at '
          'any time.\n\n'
          'A backup of your library is made first. Nothing is sent to AO3.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Start the import'),
          ),
        ],
      ),
    );
    return go == true;
  }

  Future<void> _runImport() async {
    if (!mounted || _demoBlocksAo3(context)) {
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

  /// True in demo mode, where AO3 must not be asked anything. Every action
  /// that would send an AO3 request goes through here first: sign-in, import,
  /// sync, history, author check, the gone check and adding a fic by link.
  bool _demoBlocksAo3(BuildContext context) {
    if (!AppScope.of(context).demoMode) {
      return false;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Demo mode is on, so AO3 is not used. Leave demo mode to '
            'sync your own fics.'),
      ));
    return true;
  }

  Future<void> _runSync({required bool full}) async {
    if (!mounted || _demoBlocksAo3(context)) {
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
    if (!mounted || _demoBlocksAo3(context)) {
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
    if (!mounted || _demoBlocksAo3(context)) {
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
      _say(
          'AO3 needs you to sign in again. Bookmarks that are private need a '
          'session.',
          ok: false);
      return;
    }
    if (outcome.stopped || outcome.paused) {
      _say('Stopped. Everything read so far is saved. Start it again when you '
          'are ready.');
      return;
    }
    final String? error = outcome.error;
    if (error != null && error.isNotEmpty) {
      _say(error, ok: false);
      return;
    }
    _say('Done. ${outcome.worksNew} new, ${outcome.worksChanged} changed, '
        '${outcome.worksFlagged} no longer shown by AO3, '
        '${outcome.noticesMade} notices.');
  }

  Future<void> _saveSettings(SyncSettings next) async {
    setState(() => _settings = next);
    await _sync?.saveSettings(next);
  }

  Future<void> _addLink() async {
    if (!mounted || _demoBlocksAo3(context)) {
      return;
    }
    final String link = _linkController.text.trim();
    if (link.isEmpty) {
      return;
    }
    final SyncService? sync = _sync;
    if (sync == null) {
      _say('Adding a fic is not switched on in this build yet.', ok: false);
      return;
    }
    final Work? added = await sync.addByLink(link);
    if (!mounted) {
      return;
    }
    if (added == null) {
      _say(
          'That is not a link to a fic on AO3. Copy the address from the '
          'fic page, for example https://archiveofourown.org/works/1234567.',
          ok: false);
      return;
    }
    _linkController.clear();
    _say('Added "${added.title}" to To Be Read. Nothing was sent to AO3.');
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
      appBar: AppBar(title: const Text('AO3 and sync')),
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
      title: 'Demo mode is on',
      children: <Widget>[
        Text(
          'AO3 is not used in the demo library. There is no sign-in, no sync '
          'and no import here, so the made-up fics never ask AO3 anything and '
          'no AO3 account is part of them. Leave demo mode to use your own '
          'library and AO3 again.',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }

  /// "Check fics that may be gone": one page at a time, with a count and
  /// Stop. No fic, bookmark, note or tag is ever deleted.
  Widget _goneCard(ThemeData theme) {
    return SettingsCard(
      title: 'Fics that may be gone',
      children: <Widget>[
        Text(
          'Fic Tracker reads each fic\'s AO3 page once, oldest check first, and '
          'says whether AO3 still shows it. It waits at least 5 seconds between '
          'AO3 requests and obeys AO3 when it asks the app to wait. A fic that '
          'is gone is only flagged: your bookmark, notes and tags stay.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey<String>('open-gone-check'),
          onPressed: () => GoneCheckScreen.open(context),
          icon: const Icon(Icons.link_off, size: 18),
          label: const Text('Check fics that may be gone'),
        ),
      ],
    );
  }

  Widget _accountCard(ThemeData theme) {
    return SettingsCard(
      title: 'AO3 account',
      children: <Widget>[
        InfoRow(
          icon: _signedIn ? Icons.check_circle : Icons.person_outline,
          label: _signedIn
              ? (_username == null || _username!.isEmpty
                  ? 'Signed in to AO3.'
                  : 'Signed in to AO3 as $_username.')
              : 'Not signed in. Your library still works offline.',
          color: _signedIn ? null : theme.colorScheme.error,
        ),
        const InfoRow(
          icon: Icons.lock_outline,
          label: 'You type your AO3 name and password on AO3\'s own page. '
              'Fic Tracker keeps only the session, in encrypted storage on this '
              'device. The password is never stored.',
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
              label: Text(_signedIn ? 'Sign in again' : 'Sign in to AO3'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('ao3-sign-out'),
              onPressed: _signedIn ? _signOut : null,
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _syncCard(ThemeData theme, SyncService? sync) {
    return SettingsCard(
      title: 'Import and sync',
      children: <Widget>[
        Text(
          'Fic Tracker reads your bookmarks from AO3. It never changes them, '
          'never posts anything and never deletes a bookmark.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        if (sync == null)
          const InfoRow(
            icon: Icons.info_outline,
            label: 'Sync is not switched on in this build yet.',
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
                          ? '${progress.message} (${progress.done} of ${progress.total})'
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
                            label: const Text('Pause'),
                          ),
                        if (progress != null && !progress.canPause)
                          OutlinedButton.icon(
                            key: const ValueKey<String>('sync-resume'),
                            onPressed: sync.resume,
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('Resume'),
                          ),
                        TextButton.icon(
                          key: const ValueKey<String>('sync-cancel'),
                          onPressed: sync.cancel,
                          icon: const Icon(Icons.stop),
                          label: const Text('Stop'),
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
                          label: const Text('Import all my bookmarks'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey<String>('sync-now'),
                          onPressed: () => _runSync(full: false),
                          icon: const Icon(Icons.sync),
                          label: const Text('Sync now'),
                        ),
                        TextButton.icon(
                          key: const ValueKey<String>('full-sync'),
                          onPressed: () => _runSync(full: true),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Full sync'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    last == null
                        ? 'Last sync: not yet.'
                        : 'Last sync: ${_dateText(last.finishedAt ?? last.startedAt)}'
                            '${_lastChangeText(last)}',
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
          'A routine sync reads your bookmark pages and a few fics. A full sync '
          'reads every fic page, so it finds edits, new chapters and fics AO3 '
          'no longer shows. It takes minutes.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _scheduleCard(ThemeData theme) {
    final SyncSettings? settings = _settings;
    return SettingsCard(
      title: 'Schedule',
      children: <Widget>[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('sync-on-open'),
          value: settings?.syncOnOpen ?? true,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(syncOnOpen: value)),
          title: const Text('Sync when the app opens'),
        ),
        DropdownButtonFormField<int>(
          key: const ValueKey<String>('sync-every'),
          initialValue: settings?.everyHours ?? 24,
          decoration: const InputDecoration(
            labelText: 'Sync while the app is open',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: const <DropdownMenuItem<int>>[
            DropdownMenuItem<int>(value: 24, child: Text('Every 24 hours')),
            DropdownMenuItem<int>(value: 12, child: Text('Every 12 hours')),
            DropdownMenuItem<int>(value: 6, child: Text('Every 6 hours')),
            DropdownMenuItem<int>(value: 1, child: Text('Every hour')),
            DropdownMenuItem<int>(value: 0, child: Text('Off')),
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
          title: const Text('Only on Wi-Fi'),
          subtitle: const Text(
              'Saved mobile data. On a phone, sync waits for Wi-Fi.'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('sync-background'),
          value: settings?.background ?? true,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(background: value)),
          title: const Text('Run in the background'),
          subtitle: const Text(
            'Sync runs while Fic Tracker is open, and stops when you close it. '
            'It never runs behind your back.',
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
          title: const Text('Tell me about new chapters and new fics'),
          subtitle: const Text(
            'New chapters on fics that are not finished, and new fics by '
            'authors you follow.',
          ),
        ),
        Text(
          'AO3 allows one request at a time and at least 5 seconds apart. Fic '
          'Tracker always waits, so a sync never floods AO3.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _extrasCard(ThemeData theme) {
    final SyncSettings? settings = _settings;
    return SettingsCard(
      title: 'Extra lists',
      children: <Widget>[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('import-history'),
          value: settings?.importHistory ?? false,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(importHistory: value)),
          title: const Text('Read my AO3 history'),
          subtitle: const Text(
            'History never marks a story as Read by itself. It only records where '
            'you stopped. If history is turned off in your AO3 settings, Fic '
            'Tracker tells you and imports nothing.',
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
          title: const Text('Put Marked for Later in To Be Read'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          key: const ValueKey<String>('check-authors'),
          value: settings?.checkFollowedAuthors ?? false,
          onChanged: settings == null
              ? null
              : (bool value) =>
                  _saveSettings(settings.copyWith(checkFollowedAuthors: value)),
          title: const Text('Look for new fics by authors I follow'),
          subtitle: const Text(
              'Each author costs one more request, so this is off by default.'),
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
              label: const Text('Read my history now'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('check-authors-now'),
              onPressed: settings == null ? null : _checkAuthors,
              icon: const Icon(Icons.group_outlined),
              label: const Text('Check authors I follow now'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _addCard(ThemeData theme) {
    return SettingsCard(
      title: 'Add a fic',
      children: <Widget>[
        Text(
          'Paste a link to a fic on AO3. Fic Tracker adds it to To Be Read and '
          'fills in the details. Nothing is sent to AO3.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('add-link-field'),
          controller: _linkController,
          decoration: const InputDecoration(
            labelText: 'Link to a fic',
            hintText: 'https://archiveofourown.org/works/1234567',
            border: OutlineInputBorder(),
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
            label: const Text('Add to To Be Read'),
          ),
        ),
      ],
    );
  }

  Widget _noticesCard(ThemeData theme) {
    return SettingsCard(
      title: 'Notices',
      children: <Widget>[
        if (_notices.isEmpty)
          Text('Nothing new yet.', style: theme.textTheme.bodyMedium)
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
                              '${_noticeKindLabel(notice.kind)} '
                              '${_dateText(notice.createdAt)}',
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
            child: const Text('Mark all as read'),
          ),
        ),
      ],
    );
  }

  Widget _runsCard(ThemeData theme) {
    return SettingsCard(
      title: 'Recent syncs',
      children: <Widget>[
        if (_runs.isEmpty)
          Text('No syncs yet.', style: theme.textTheme.bodyMedium)
        else
          ..._runs.map(
            (SyncRunRecord run) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                '${_dateText(run.startedAt)} · ${_kindLabel(run.kind)} · '
                '${run.worksNew} new, ${run.worksChanged} changed'
                '${run.error == null || run.error!.isEmpty ? '' : ' · ${run.error}'}',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ),
      ],
    );
  }

  String _lastChangeText(SyncOutcome outcome) {
    return ' · ${outcome.worksNew} new, ${outcome.worksChanged} changed, '
        '${outcome.pagesRead} pages read';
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
        return 'Import';
      case SyncKind.routine:
        return 'Routine sync';
      case SyncKind.full:
        return 'Full sync';
      case SyncKind.history:
        return 'History';
      case SyncKind.authorCheck:
        return 'Authors';
    }
  }

  static String _noticeKindLabel(NoticeKind kind) {
    switch (kind) {
      case NoticeKind.newChapter:
        return 'New chapter:';
      case NoticeKind.newWorkByAuthor:
        return 'New fic:';
      case NoticeKind.workHidden:
        return 'No longer shown:';
      case NoticeKind.workDeleted:
        return 'Removed from AO3:';
      case NoticeKind.chapterEdited:
        return 'Chapter edited:';
      case NoticeKind.chapterRemoved:
        return 'Chapter missing:';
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
