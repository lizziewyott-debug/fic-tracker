/// Start-up with profiles: unlock, open, and switch.
///
/// The app opens one profile at a time. A locked profile asks for its PIN
/// first, and the library is not opened until the PIN is right.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'app.dart';
import 'app_runtime.dart';
import 'core/db/app_database.dart';
import 'core/demo/demo_library.dart';
import 'core/profiles/profile_store.dart';
import 'core/safety/safe_mode.dart';
import 'core/sync/status_choice_queue.dart';
import 'core/sync/status_choice_store.dart';
import 'core/sync/sync_models.dart';
import 'core/windows/windows_extras.dart';
import 'core/windows/windows_platform.dart';
import 'ui/common/quick_add_dialog.dart';
import 'ui/settings/status_choice_screen.dart';

/// The whole app: one profile at a time, with a way to switch.
class ProfileGate extends StatefulWidget {
  const ProfileGate({
    super.key,
    required this.store,
    required this.appVersion,
    required this.first,
    this.portable = false,
  });

  final ProfileStore store;
  final String appVersion;
  final Profile first;

  /// True when this is the portable Windows copy that keeps data next to
  /// the app.
  final bool portable;

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  late Profile _profile = widget.first;
  late List<Profile> _profiles = <Profile>[widget.first];
  AppRuntime? _runtime;
  bool _locked = false;
  bool _busy = true;
  String? _problem;

  /// True while the made-up demo library is open.
  bool _demo = false;

  /// True when this library opened in safe mode.
  bool _safeMode = false;

  /// The question about safe mode is asked once per run.
  bool _safeOffered = false;

  /// The profile to go back to when demo mode ends.
  Profile? _returnTo;

  /// The library that owns the queued status-choice offers.
  AppRuntime? _statusOfferRuntime;

  late final StatusChoiceQueue<NavigatorState> _statusOffers =
      StatusChoiceQueue<NavigatorState>(
    isActive: _canOfferStatusChoices,
    navigatorReady: appNavigatorReady,
    navigator: _readyNavigator,
    answered: _answeredStatusChoiceIds,
    show: _pushStatusChoice,
  );

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    final AppRuntime? runtime = _runtime;
    _runtime = null;
    _statusOfferRuntime = null;
    _statusOffers.dispose();
    runtime?.close();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    final List<Profile> all = await widget.store.list();
    final Profile current = await widget.store.current();
    if (!mounted) {
      return;
    }
    setState(() {
      _profiles = all;
      _profile = current;
      _locked = current.isLocked;
      _busy = false;
    });
    if (!current.isLocked) {
      await _open(current);
    }
  }

  Future<void> _open(Profile profile) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    final SafeModeStore safe = SafeModeStore(
      rootFolder: widget.store.folderFor(profile.id),
    );
    bool safeOn = await safe.isOn();
    // Two starts in a row that did not finish are a good reason to offer safe
    // mode. The question is asked once per run.
    if (!safeOn && !_demo && !_safeOffered && await safe.shouldOffer()) {
      _safeOffered = true;
      if (mounted) {
        final bool? useSafe = await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: const Text('Open in safe mode?'),
            content: const Text(
              'The last two starts did not finish. Safe mode opens the library '
              'with syncing, background work, automatic downloads and '
              'add-ons off, so you can fix the problem or restore a backup.\n\n'
              'You can turn safe mode off again in Settings, then Help and '
              'safety.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Open normally'),
              ),
              FilledButton(
                key: const ValueKey<String>('safe-mode-offer-yes'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Open in safe mode'),
              ),
            ],
          ),
        );
        if (useSafe == true) {
          await safe.setOn(true);
          safeOn = true;
        } else {
          await safe.markOpenedOk();
        }
      }
    }
    try {
      if (!_demo) {
        await safe.markOpenStarted();
      }
      final String? icon = _trayIconPath();
      final AppRuntime runtime = await openAppRuntime(
        profile: profile,
        profiles: widget.store,
        appVersion: widget.appVersion,
        windowsHost: icon == null ? null : TrayWindowsHost(trayIconPath: icon),
        safeMode: safeOn,
        portable: widget.portable,
      );
      if (!_demo) {
        await safe.markOpenedOk();
      }
      if (!mounted) {
        await runtime.close();
        return;
      }
      final WindowsExtras extras = runtime.windowsExtras;
      extras.onQuickAdd = _quickAdd;
      extras.onTrayOpen = () {
        showWindowsWindow();
      };
      extras.onTrayQuit = () {
        quitWindowsApp();
      };
      await extras.apply();
      if (icon != null) {
        await _startWindowsExtras(icon);
      }
      setState(() {
        _runtime = runtime;
        _safeMode = safeOn;
        _locked = false;
        _busy = false;
      });
      runtime.syncService.onStatusChoice =
          (SyncOutcome outcome) => _offerStatusChoices(runtime, outcome);
    } on NewerDatabaseVersion catch (error) {
      setState(() {
        _busy = false;
        _problem = error.toString();
      });
    } on Object catch (error) {
      setState(() {
        _busy = false;
        _problem = 'Fic Tracker could not open this library.\n\n$error';
      });
    }
  }

  /// The icon file that sits next to the program. Null when this is not
  /// Windows, or the file is not there.
  String? _trayIconPath() {
    if (!Platform.isWindows) {
      return null;
    }
    final String icon =
        p.join(p.dirname(Platform.resolvedExecutable), 'app_icon.ico');
    return File(icon).existsSync() ? icon : null;
  }

  /// The window side: the close button hides the app when the tray is on.
  Future<void> _startWindowsExtras(String icon) async {
    if (!Platform.isWindows) {
      return;
    }
    try {
      await prepareWindowsWindow(
        iconPath: icon,
        shouldHide: () => WindowsExtras.shared?.values.tray ?? false,
      );
    } on Object {
      // A missing tray is not worth stopping the app for.
    }
  }

  /// Offers a reading status for fics whose AO3 bookmark has no status tag.
  ///
  /// A sync can finish before the first screen is ready, so wait for the
  /// navigator. A problem here never changes what the sync did.
  void _offerStatusChoices(AppRuntime runtime, SyncOutcome outcome) {
    if (_demo ||
        _safeMode ||
        outcome.untaggedWorkIds.isEmpty ||
        !identical(_runtime, runtime)) {
      return;
    }
    _statusOfferRuntime = runtime;
    unawaited(_statusOffers.offer(outcome.untaggedWorkIds));
  }

  /// True while the status-choice offers belong to the open library.
  bool _canOfferStatusChoices() {
    final AppRuntime? runtime = _statusOfferRuntime;
    return mounted &&
        !_demo &&
        !_safeMode &&
        runtime != null &&
        identical(_runtime, runtime);
  }

  /// The navigator, or null while the first screen is not ready.
  NavigatorState? _readyNavigator() {
    final BuildContext? context = appNavigatorKey.currentContext;
    final NavigatorState? found = appNavigatorKey.currentState;
    if (context != null && context.mounted && found != null) {
      return found;
    }
    return null;
  }

  Future<Set<int>> _answeredStatusChoiceIds() async {
    final AppRuntime? runtime = _statusOfferRuntime;
    if (runtime == null) {
      return <int>{};
    }
    return StatusChoiceStore(runtime.settings).answered();
  }

  Future<void> _pushStatusChoice(
    NavigatorState navigator,
    List<int> workIds,
  ) {
    return navigator.push<void>(MaterialPageRoute<void>(
      builder: (BuildContext context) => StatusChoiceScreen(workIds: workIds),
    ));
  }

  void _clearStatusOffers() {
    _statusOfferRuntime = null;
    _statusOffers.clear();
  }

  /// The hotkey and the tray menu both open the same small box.
  void _quickAdd() {
    final AppRuntime? runtime = _runtime;
    final BuildContext? context = appNavigatorKey.currentContext;
    if (runtime == null || context == null) {
      return;
    }
    showQuickAddDialog(context, runtime.syncService);
  }

  Future<void> _unlock(String pin) async {
    final bool ok = await widget.store.checkPin(_profile.id, pin);
    if (!mounted) {
      return;
    }
    if (!ok) {
      setState(() => _problem = 'That is not the PIN for this profile.');
      return;
    }
    await _open(_profile);
  }

  Future<void> _switch(String id) async {
    if (id == _profile.id) {
      return;
    }
    final AppRuntime? old = _runtime;
    setState(() {
      _runtime = null;
      _busy = true;
    });
    _clearStatusOffers();
    await old?.close();
    await widget.store.switchTo(id);
    final List<Profile> all = await widget.store.list();
    final Profile? next =
        all.where((Profile profile) => profile.id == id).firstOrNull;
    if (!mounted || next == null) {
      return;
    }
    setState(() {
      _profiles = all;
      _profile = next;
      _locked = next.isLocked;
      _busy = false;
    });
    if (!next.isLocked) {
      await _open(next);
    }
  }

  /// Opens a new made-up library. My own library is closed first, and its
  /// folder is never touched.
  Future<void> _enterDemo() async {
    if (_demo) {
      return;
    }
    final AppRuntime? old = _runtime;
    _returnTo = old?.profile ?? _profile;
    setState(() {
      _runtime = null;
      _busy = true;
      _problem = null;
    });
    _clearStatusOffers();
    await old?.close();
    try {
      await DemoLibrary.freshRoot(widget.store.rootFolder);
      final Profile demo = DemoLibrary.profile();
      final AppRuntime runtime = await openAppRuntime(
        profile: demo,
        profiles: DemoLibrary.store(widget.store.rootFolder),
        appVersion: widget.appVersion,
        // No Windows host: demo mode must not change the real tray, the real
        // "start with Windows" entry or the real hotkey.
        windowsHost: null,
        // A made-up library asks AO3 nothing: no timer, no sync on open.
        enableSync: false,
        portable: widget.portable,
      );
      await DemoLibrary.fill(runtime.database);
      runtime.libraryRevision.value++;
      await runtime.syncService.saveSettings(const SyncSettings(
        everyHours: 0,
        syncOnOpen: false,
        background: false,
        notices: false,
      ));
      // The hotkey opens no AO3 box in demo mode either.
      runtime.windowsExtras.onQuickAdd = null;
      await runtime.windowsExtras.apply();
      if (!mounted) {
        await runtime.close();
        return;
      }
      setState(() {
        _runtime = runtime;
        _demo = true;
        _locked = false;
        _busy = false;
        _problem = null;
      });
    } on Object catch (error) {
      setState(() {
        _busy = false;
        _demo = false;
        _problem = 'The demo library could not open.\n\n$error';
      });
    }
  }

  /// Closes the demo library and opens my own profile again.
  Future<void> _leaveDemo() async {
    final Profile back = _returnTo ?? _profile;
    final AppRuntime? old = _runtime;
    setState(() {
      _runtime = null;
      _demo = false;
      _busy = true;
      _problem = null;
    });
    _clearStatusOffers();
    await old?.close();
    if (!mounted) {
      return;
    }
    setState(() => _profile = back);
    if (back.isLocked) {
      setState(() {
        _locked = true;
        _busy = false;
      });
      return;
    }
    await _open(back);
  }

  Future<void> _reloadProfiles() async {
    final List<Profile> all = await widget.store.list();
    final Profile current = await widget.store.current();
    if (!mounted) {
      return;
    }
    setState(() {
      _profiles = all;
      if (current.id == _profile.id) {
        _profile = current;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppRuntime? runtime = _runtime;
    if (runtime != null && !_locked) {
      return FicTrackerApp(
        key: ValueKey<String>('profile-${runtime.profile.id}'),
        database: runtime.database,
        workDao: runtime.workDao,
        settingsDao: runtime.settings,
        backupService: runtime.backups,
        themes: runtime.themes,
        rootFolder: runtime.rootFolder,
        appVersion: widget.appVersion,
        libraryRevision: runtime.libraryRevision,
        startupNotice: runtime.startupNotice,
        syncService: runtime.syncService,
        ao3SessionStore: runtime.sessionStore,
        updates: runtime.updates,
        downloads: runtime.downloads,
        downloadQueue: runtime.downloadQueue,
        downloadStore: runtime.downloadStore,
        readerStore: runtime.readerStore,
        profile: runtime.profile,
        profiles: _demo ? <Profile>[runtime.profile] : _profiles,
        profileStore: _demo ? null : widget.store,
        onSwitchProfile: _demo ? null : _switch,
        onProfilesChanged: _demo ? null : _reloadProfiles,
        demoMode: _demo,
        safeMode: _safeMode,
        onEnterDemo: _enterDemo,
        onLeaveDemo: _leaveDemo,
        language: runtime.language,
        windowsExtras: runtime.windowsExtras,
        portable: runtime.portable,
      );
    }
    if (_locked) {
      return _UnlockScreen(
        profile: _profile,
        problem: _problem,
        onUnlock: _unlock,
        onSwitch: _profiles.length > 1 ? _switch : null,
        profiles: _profiles,
      );
    }
    return _StartupScreen(
      busy: _busy,
      problem: _problem,
      onTryAgain: () => _open(_profile),
    );
  }
}

class _StartupScreen extends StatelessWidget {
  const _StartupScreen({
    required this.busy,
    required this.problem,
    required this.onTryAgain,
  });

  final bool busy;
  final String? problem;
  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: problem == null
                  ? const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.error_outline,
                            size: 48,
                            color: Theme.of(context).colorScheme.error),
                        const SizedBox(height: 12),
                        Text(
                          'Fic Tracker could not start',
                          style: Theme.of(context).textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        Text(problem!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: onTryAgain,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The PIN question for a locked profile.
class _UnlockScreen extends StatefulWidget {
  const _UnlockScreen({
    required this.profile,
    required this.problem,
    required this.onUnlock,
    required this.onSwitch,
    required this.profiles,
  });

  final Profile profile;
  final String? problem;
  final Future<void> Function(String pin) onUnlock;
  final Future<void> Function(String id)? onSwitch;
  final List<Profile> profiles;

  @override
  State<_UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<_UnlockScreen> {
  final TextEditingController _pin = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String pin = _pin.text.trim();
    if (pin.isEmpty || _busy) {
      return;
    }
    setState(() => _busy = true);
    await widget.onUnlock(pin);
    if (mounted) {
      setState(() => _busy = false);
      _pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Icon(Icons.lock_outline, size: 48),
                  const SizedBox(height: 12),
                  Text(
                    '${widget.profile.name} is locked',
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Type the PIN for this profile. The library stays closed '
                    'until the PIN is right.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const ValueKey<String>('profile-pin-field'),
                    controller: _pin,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(12),
                    ],
                    decoration: const InputDecoration(labelText: 'PIN'),
                    onSubmitted: (String _) => _submit(),
                  ),
                  if (widget.problem != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      widget.problem!,
                      key: const ValueKey<String>('profile-pin-problem'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const ValueKey<String>('profile-unlock'),
                    onPressed: _busy ? null : _submit,
                    child: const Text('Unlock'),
                  ),
                  if (widget.onSwitch != null) ...<Widget>[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () async {
                        final String? other = await showDialog<String>(
                          context: context,
                          builder: (BuildContext context) => SimpleDialog(
                            title: const Text('Open another profile'),
                            children: <Widget>[
                              for (final Profile profile in widget.profiles)
                                SimpleDialogOption(
                                  onPressed: () =>
                                      Navigator.of(context).pop(profile.id),
                                  child: Text(
                                    profile.id == widget.profile.id
                                        ? '${profile.name} (this one)'
                                        : profile.name,
                                  ),
                                ),
                            ],
                          ),
                        );
                        if (other != null &&
                            other != widget.profile.id &&
                            widget.onSwitch != null) {
                          await widget.onSwitch!(other);
                        }
                      },
                      child: const Text('Open another profile'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
