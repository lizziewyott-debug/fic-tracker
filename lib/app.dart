/// The app widget, the shared scope and the start-up notice bar.
library;

import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/auth/session.dart';
import 'core/backup/backup_service.dart';
import 'core/db/app_database.dart';
import 'core/db/dao/settings_dao.dart';
import 'core/db/dao/work_dao.dart';
import 'core/downloads/download_queue.dart';
import 'core/downloads/download_service.dart';
import 'core/downloads/download_store.dart';
import 'core/reader/reader_store.dart';
import 'core/ficsync/sync_service.dart';
import 'core/i18n/strings.dart';
import 'core/profiles/profile_store.dart';
import 'core/sync/sync_service.dart';
import 'core/updates/update_controller.dart';
import 'core/windows/windows_extras.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'ui/library/library_screen.dart';
import 'ui/command/command_palette_screen.dart';
import 'ui/common/android_ao3_browser.dart';
import 'ui/common/ao3_browser.dart';
import 'ui/common/ao3_check_overlay.dart';
import 'ui/auth/sign_in_screen.dart';
import 'ui/updates/update_prompt.dart';
import 'ui/settings/settings_screen.dart';

/// Everything the screens need, passed down through the widget tree.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.database,
    required this.workDao,
    required this.settingsDao,
    required this.backupService,
    required this.themes,
    required this.rootFolder,
    required this.appVersion,
    required this.libraryRevision,
    this.startupNotice,
    this.syncService,
    this.ao3SessionStore,
    this.updates,
    this.profile,
    this.profiles = const <Profile>[],
    this.profileStore,
    this.onSwitchProfile,
    this.onProfilesChanged,
    this.language,
    this.windowsExtras,
    this.demoMode = false,
    this.safeMode = false,
    this.onEnterDemo,
    this.onLeaveDemo,
    required this.downloads,
    required this.downloadQueue,
    required this.downloadStore,
    required this.readerStore,
    required super.child,
  });

  final AppDatabase database;
  final WorkDao workDao;
  final SettingsDao settingsDao;
  final BackupService backupService;
  final ThemeController themes;

  /// Folder where the app keeps its own files (library, backups, logs).
  final String rootFolder;

  final String appVersion;

  /// Bump this to tell every screen to read the library again, for example
  /// after sample data was added or a backup was restored.
  final ValueNotifier<int> libraryRevision;

  /// A plain message about start-up, for example a restored copy.
  final String? startupNotice;

  /// Import and AO3 sync. Null until start-up passes it in.
  final SyncService? syncService;

  /// Where the AO3 session is kept: encrypted storage on Android, the
  /// built-in browser session on Windows.
  final SessionStore? ao3SessionStore;

  /// Saving AO3's own story files, and their checks.
  final DownloadService downloads;

  /// The download queue, which keeps its place after the app closes.
  final DownloadQueue downloadQueue;

  /// The saved files and the download queue's rows.
  final DownloadStore downloadStore;

  /// My place and my marks in each story.
  final ReaderStore readerStore;

  /// Looking for, downloading and starting a newer version. Null in tests
  /// that do not need it.
  final UpdateController? updates;

  /// The profile this library belongs to, and every profile there is.
  final Profile? profile;
  final List<Profile> profiles;

  /// Where the profile list is kept. Null in tests that do not need it.
  final ProfileStore? profileStore;

  /// True while the made-up demo library is open instead of my own.
  final bool demoMode;

  /// True while the app runs with syncing, background work, automatic
  /// downloads and add-ons off.
  final bool safeMode;

  /// Turns demo mode on, and takes me back to my own library.
  final Future<void> Function()? onEnterDemo;
  final Future<void> Function()? onLeaveDemo;

  /// Switches the whole library to another profile. The app closes this
  /// library first, so nothing of one profile stays on screen.
  final Future<void> Function(String id)? onSwitchProfile;

  /// Called after a profile is made, renamed or given a PIN, so the list in
  /// this scope is read again.
  final Future<void> Function()? onProfilesChanged;

  /// The language in use. Null in tests that do not need a translation.
  final LanguageController? language;

  /// The Windows extras, when they are switched on. Null elsewhere.
  final WindowsExtras? windowsExtras;

  static AppScope of(BuildContext context) {
    final AppScope? scope =
        context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(
        scope != null, tr('screen.app.appscope_is_missing_above_this_widget'));
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) {
    return oldWidget.database != database ||
        oldWidget.startupNotice != startupNotice ||
        oldWidget.themes != themes ||
        oldWidget.profile?.id != profile?.id ||
        oldWidget.profiles.length != profiles.length;
  }
}

class FicTrackerApp extends StatelessWidget {
  const FicTrackerApp({
    super.key,
    required this.database,
    required this.workDao,
    required this.settingsDao,
    required this.backupService,
    required this.themes,
    required this.rootFolder,
    required this.appVersion,
    required this.libraryRevision,
    this.startupNotice,
    this.syncService,
    this.ao3SessionStore,
    this.updates,
    this.profile,
    this.profiles = const <Profile>[],
    this.profileStore,
    this.onSwitchProfile,
    this.onProfilesChanged,
    this.language,
    this.windowsExtras,
    this.demoMode = false,
    this.safeMode = false,
    this.onEnterDemo,
    this.onLeaveDemo,
    required this.downloads,
    required this.downloadQueue,
    required this.downloadStore,
    required this.readerStore,
  });

  final AppDatabase database;
  final WorkDao workDao;
  final SettingsDao settingsDao;
  final BackupService backupService;
  final ThemeController themes;
  final String rootFolder;
  final String appVersion;
  final ValueNotifier<int> libraryRevision;
  final String? startupNotice;
  final SyncService? syncService;
  final SessionStore? ao3SessionStore;
  final DownloadService downloads;
  final DownloadQueue downloadQueue;
  final DownloadStore downloadStore;
  final ReaderStore readerStore;
  final UpdateController? updates;
  final Profile? profile;
  final List<Profile> profiles;
  final ProfileStore? profileStore;
  final Future<void> Function(String id)? onSwitchProfile;
  final Future<void> Function()? onProfilesChanged;
  final LanguageController? language;
  final WindowsExtras? windowsExtras;
  final bool demoMode;
  final bool safeMode;
  final Future<void> Function()? onEnterDemo;
  final Future<void> Function()? onLeaveDemo;

  @override
  Widget build(BuildContext context) {
    // AppScope sits above MaterialApp on purpose: the router is built by
    // MaterialApp, so a scope inside `home` would not reach pushed screens.
    return AppScope(
      database: database,
      workDao: workDao,
      settingsDao: settingsDao,
      backupService: backupService,
      themes: themes,
      rootFolder: rootFolder,
      appVersion: appVersion,
      libraryRevision: libraryRevision,
      startupNotice: startupNotice,
      syncService: syncService,
      ao3SessionStore: ao3SessionStore,
      downloads: downloads,
      downloadQueue: downloadQueue,
      downloadStore: downloadStore,
      readerStore: readerStore,
      updates: updates,
      profile: profile,
      profiles: profiles,
      profileStore: profileStore,
      onSwitchProfile: onSwitchProfile,
      onProfilesChanged: onProfilesChanged,
      language: language,
      windowsExtras: windowsExtras,
      demoMode: demoMode,
      safeMode: safeMode,
      onEnterDemo: onEnterDemo,
      onLeaveDemo: onLeaveDemo,
      child: _withLanguage(
        AnimatedBuilder(
          animation: themes,
          builder: (BuildContext context, Widget? child) {
            final Widget shell = updates == null
                ? const HomeShell()
                : UpdatePrompt(updates: updates!, child: const HomeShell());
            Widget home = demoMode
                ? Column(
                    children: <Widget>[
                      DemoBanner(onLeave: onLeaveDemo),
                      Expanded(child: shell),
                    ],
                  )
                : shell;
            if (safeMode) {
              home = Column(
                children: <Widget>[
                  const SafeModeBanner(),
                  Expanded(child: home),
                ],
              );
            }
            return _NavigatorReadyWatcher(
              child: MaterialApp(
                navigatorKey: appNavigatorKey,
                title: tr('screen.app.fic_tracker'),
                debugShowCheckedModeBanner: false,
                // Ctrl+K (or Cmd+K) opens the command palette from any screen.
                // The Focus does not take the keyboard: it only lets the key
                // travel up from whatever has focus.
                builder: (BuildContext context, Widget? child) =>
                    CallbackShortcuts(
                  bindings: <ShortcutActivator, VoidCallback>{
                    const SingleActivator(LogicalKeyboardKey.keyK,
                            control: true):
                        () => CommandPaletteScreen.open(context),
                    const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
                        () => CommandPaletteScreen.open(context),
                  },
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    child: _TopLayer(child: child ?? const SizedBox.shrink()),
                  ),
                ),
                theme: buildAppTheme(themes.lightPalette),
                darkTheme: buildAppTheme(themes.darkPalette),
                themeMode: themes.themeMode,
                // The update question sits inside the navigator, so it can open
                // a dialog over whatever screen I am on.
                home: home,
              ),
            );
          },
        ),
      ),
    );
  }

  /// The language scope sits above the navigator, so a pushed screen can read
  /// the chosen language too.
  Widget _withLanguage(Widget child) {
    final LanguageController? controller = language;
    if (controller == null) {
      return child;
    }
    return L10nScope(controller: controller, child: child);
  }
}

/// The label demo mode shows above every screen.
///
/// It is always there while demo mode is on, so a screenshot or a bug report
/// cannot be mistaken for a real library. One press leaves demo mode.
class DemoBanner extends StatelessWidget {
  const DemoBanner({super.key, this.onLeave});

  final Future<void> Function()? onLeave;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey<String>('demo-banner'),
      color: colors.tertiaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            children: <Widget>[
              Icon(Icons.science_outlined,
                  size: 18, color: colors.onTertiaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('screen.app.demo_mode_this_is_made_up'),
                  style: TextStyle(color: colors.onTertiaryContainer),
                ),
              ),
              TextButton(
                key: const ValueKey<String>('demo-leave'),
                onPressed: onLeave == null ? null : () => onLeave!.call(),
                child: Text(tr('screen.app.leave_demo_mode')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The label safe mode shows above every screen.
class SafeModeBanner extends StatelessWidget {
  const SafeModeBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey<String>('safe-mode-banner'),
      color: colors.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            children: <Widget>[
              Icon(Icons.health_and_safety_outlined,
                  size: 18, color: colors.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('screen.app.safe_mode_syncing_background_work_automatic'),
                  style: TextStyle(color: colors.onSecondaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one navigator. A hotkey or a tray menu can open a dialog with it, when
/// no screen is asking.
final GlobalKey<NavigatorState> appNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'app-navigator');

/// Tells start-up screens when the app navigator can open a new screen.
final ValueNotifier<int> appNavigatorReady = ValueNotifier<int>(0);

/// Notifies [appNavigatorReady] after the navigator mounts.
class _NavigatorReadyWatcher extends StatefulWidget {
  const _NavigatorReadyWatcher({required this.child});

  final Widget child;

  @override
  State<_NavigatorReadyWatcher> createState() => _NavigatorReadyWatcherState();
}

class _NavigatorReadyWatcherState extends State<_NavigatorReadyWatcher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_check);
  }

  void _check(Duration _) {
    if (!mounted) {
      return;
    }
    final BuildContext? context = appNavigatorKey.currentContext;
    if (context != null &&
        context.mounted &&
        appNavigatorKey.currentState != null) {
      appNavigatorReady.value++;
    } else {
      WidgetsBinding.instance.addPostFrameCallback(_check);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The two places in stage 1: the library and the settings.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  bool _noticeShown = false;
  late final AppLifecycleListener _lifecycle;

  static final List<String> _titles = <String>[
    tr('screen.app.my_library'),
    tr('screen.app.settings')
  ];

  /// The page name, and the profile name when it says something new: with
  /// more than one profile, or when this one has a name of its own.
  String _titleFor(BuildContext context, String page) {
    final AppScope scope = AppScope.of(context);
    final String? name = scope.profile?.name.trim();
    if (name == null || name.isEmpty) {
      return page;
    }
    final bool saysSomething = scope.profiles.length > 1 || name != 'Main';
    return saysSomething
        ? tr('screen.app.value1_value2',
            <String, String>{'value1': page, 'value2': name})
        : page;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showStartupNotice());
    // Windows reads AO3 inside the built-in browser, so start it early.
    if (Ao3Browser.supported) {
      Ao3Browser.instance.ensureStarted();
    }
    // A sync file can be written when the app closes, when I turned that on.
    _lifecycle = AppLifecycleListener(
      onStateChange: (AppLifecycleState state) {
        if (state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) {
          _writeSyncFileOnClose();
        }
      },
      onExitRequested: () async {
        await _writeSyncFileOnClose();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Writes the sync file if the switch is on. A failure is quiet on purpose:
  /// closing the app must never wait on it or lose data.
  Future<void> _writeSyncFileOnClose() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    try {
      final SyncFileService service = SyncFileService(
        database: scope.database,
        workDao: scope.workDao,
        backups: scope.backupService,
        rootFolder: scope.rootFolder,
        appVersion: scope.appVersion,
      );
      await service.exportIfEnabled();
    } on Object {
      // Nothing is lost: the library is already saved.
    }
  }

  void _showStartupNotice() {
    if (_noticeShown || !mounted) {
      return;
    }
    final String? notice = AppScope.of(context).startupNotice;
    if (notice == null || notice.isEmpty) {
      return;
    }
    _noticeShown = true;
    final ThemeData theme = Theme.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(notice),
        duration: const Duration(seconds: 12),
        backgroundColor: theme.colorScheme.errorContainer,
        showCloseIcon: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 900;
    List<Widget> pages = <Widget>[
      const LibraryScreen(),
      const SettingsScreen()
    ];

    final Widget body = IndexedStack(index: _index, children: pages);

    if (wide) {
      return Scaffold(
        body: Row(
          children: <Widget>[
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: (int value) =>
                  setState(() => _index = value),
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const _AppMark(),
                    const SizedBox(height: 6),
                    IconButton(
                      key: const ValueKey<String>('open-command-palette-wide'),
                      tooltip: tr('screen.app.quick_actions_ctrl'),
                      onPressed: () => CommandPaletteScreen.open(context),
                      icon: const Icon(Icons.bolt),
                    ),
                  ],
                ),
              ),
              destinations: <NavigationRailDestination>[
                NavigationRailDestination(
                  icon: const Icon(Icons.local_library_outlined),
                  selectedIcon: const Icon(Icons.local_library),
                  label: Text(tr('screen.app.library')),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings),
                  label: Text(tr('screen.app.settings')),
                ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_titleFor(context, _titles[_index])),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('open-command-palette'),
            tooltip: tr('screen.app.quick_actions'),
            onPressed: () => CommandPaletteScreen.open(context),
            icon: const Icon(Icons.bolt),
          ),
        ],
      ),
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (int value) => setState(() => _index = value),
        destinations: <NavigationDestination>[
          NavigationDestination(
            icon: const Icon(Icons.local_library_outlined),
            selectedIcon: const Icon(Icons.local_library),
            label: tr('screen.app.library'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: tr('screen.app.settings'),
          ),
        ],
      ),
    );
  }
}

class _AppMark extends StatelessWidget {
  const _AppMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: const Color(0xFF5B2A5E),
        borderRadius: BorderRadius.circular(9),
      ),
      child: const Icon(Icons.menu_book, color: Color(0xFFF2B33D), size: 20),
    );
  }
}

/// The top layer: every screen, then the one AO3 browser, then the check bar.
///
/// The browser is above the screens, but it is always in the widget tree: one
/// pixel square while it reads unseen, full size during a check. It is never
/// moved or copied, so its page and its session stay as they are.
class _TopLayer extends StatelessWidget {
  const _TopLayer({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        child,
        if (Ao3Browser.supported)
          Positioned.fill(child: Ao3Browser.instance.buildHost()),
        if (AndroidAo3Browser.supported)
          Positioned.fill(child: AndroidAo3Browser.instance.buildHost()),
        const Ao3CheckBar(),
        const Ao3SignInBar(),
      ],
    );
  }
}
