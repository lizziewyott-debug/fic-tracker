/// The app widget, the shared scope and the start-up notice bar.
library;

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
import 'core/i18n/strings.dart';
import 'core/profiles/profile_store.dart';
import 'core/sync/sync_service.dart';
import 'core/updates/update_controller.dart';
import 'core/windows/windows_extras.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'ui/command/command_palette_screen.dart';
import 'ui/common/android_ao3_browser.dart';
import 'ui/common/ao3_browser.dart';
import 'ui/common/ao3_check_overlay.dart';
import 'ui/auth/sign_in_screen.dart';
import 'ui/updates/update_prompt.dart';
import 'ui/updates/whats_new_screen.dart';
import 'ui/shell/app_shell.dart';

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
    this.portable = false,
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

  /// True when this is the portable Windows copy that keeps data in the
  /// folder next to the app.
  final bool portable;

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
        oldWidget.profiles.length != profiles.length ||
        oldWidget.portable != portable;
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
    this.portable = false,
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

  /// True when this is the portable Windows copy that keeps data in the
  /// folder next to the app.
  final bool portable;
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
      portable: portable,
      onEnterDemo: onEnterDemo,
      onLeaveDemo: onLeaveDemo,
      child: _withLanguage(
        AnimatedBuilder(
          animation: themes,
          builder: (BuildContext context, Widget? child) {
            final Widget shell = updates == null
                ? const HomeShell()
                : WhatsNewPrompt(
                    child: UpdatePrompt(
                        updates: updates!, child: const HomeShell()),
                  );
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
            if (portable) {
              home = Column(
                children: <Widget>[
                  const PortableBanner(),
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

/// The label a portable Windows copy shows above every screen.
class PortableBanner extends StatelessWidget {
  const PortableBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey<String>('portable-banner'),
      color: colors.primaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(
            children: <Widget>[
              Icon(Icons.folder_outlined,
                  size: 18, color: colors.onPrimaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('portable.banner'),
                  style: TextStyle(color: colors.onPrimaryContainer),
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

/// The app shell: Home and Library plus the rail, phone bar and Sync button.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context) => const AppShell();
}

// Kept for the app's own mark; the shell draws the same mark.
// ignore: unused_element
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
