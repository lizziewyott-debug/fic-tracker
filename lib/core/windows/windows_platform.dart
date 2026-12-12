/// The real Windows calls: the tray icon, "start with Windows" and the hotkey.
///
/// This file is the only place the Windows packages are used. Every function
/// here checks [Platform.isWindows] first and does nothing on another system,
/// and the app passes no [TrayWindowsHost] there. The settings and the checks
/// live in `windows_extras.dart`, which has no Windows package at all.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'windows_extras.dart';

/// The Windows name of the hotkey.
const String kQuickAddHotKeyId = 'fic_tracker_quick_add';

/// The registry key Windows reads when it starts a program for a person.
const String kRunKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

/// The value name in [kRunKey]. It is what "start with Windows" turns on.
const String kRunValueName = 'Fic Tracker';

/// A [WindowsHost] that uses the Windows packages.
///
/// A missing icon file or a refused hotkey throws, and [WindowsExtras.apply]
/// turns that into one plain sentence for the screen.
class TrayWindowsHost with TrayListener implements WindowsHost {
  TrayWindowsHost({
    required this.trayIconPath,
    this.appPath,
  });

  /// A `.ico` file that already exists on this computer, for the tray.
  final String trayIconPath;

  /// The program to start with Windows. The running program by default.
  final String? appPath;

  bool _trayShown = false;
  VoidCallback? _onShow;
  VoidCallback? _onQuit;

  @override
  Future<void> setPreventClose({required bool on}) async {
    await windowManager.setPreventClose(on);
  }

  @override
  Future<void> setTray({
    required bool on,
    VoidCallback? onShow,
    VoidCallback? onQuit,
  }) async {
    _onShow = onShow;
    _onQuit = onQuit;
    if (!on) {
      if (!_trayShown) {
        return;
      }
      trayManager.removeListener(this);
      await trayManager.destroy();
      _trayShown = false;
      return;
    }
    trayManager.addListener(this);
    await trayManager.setIcon(trayIconPath);
    await trayManager.setContextMenu(Menu(items: <MenuItem>[
      MenuItem(key: 'show', label: 'Open Fic Tracker'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Quit Fic Tracker'),
    ]));
    _trayShown = true;
  }

  @override
  Future<void> setStartWithWindows({required bool on}) async {
    await setStartAtLogin(
      on: on,
      appPath: appPath ?? Platform.resolvedExecutable,
    );
  }

  @override
  Future<void> setHotkey({
    required HotkeyCombination? combination,
    VoidCallback? onPressed,
  }) async {
    await hotKeyManager.unregisterAll();
    if (combination == null) {
      return;
    }
    final PhysicalKeyboardKey? key = physicalKeyFor(combination.key);
    if (key == null) {
      return;
    }
    final HotKey hotKey = HotKey(
      identifier: kQuickAddHotKeyId,
      key: key,
      modifiers: <HotKeyModifier>[
        for (final String modifier in combination.modifiers)
          hotKeyModifierFor(modifier),
      ],
      scope: HotKeyScope.system,
    );
    await hotKeyManager.register(
      hotKey,
      keyDownHandler: (HotKey _) => onPressed?.call(),
    );
  }

  @override
  void onTrayIconMouseDown() => _onShow?.call();

  @override
  void onTrayIconRightMouseDown() => _onShow?.call();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        _onShow?.call();
      case 'quit':
        _onQuit?.call();
    }
  }
}

/// True when Windows starts the program at [appPath] by itself.
Future<bool> isStartAtLogin({required String appPath}) async {
  if (!Platform.isWindows) {
    return false;
  }
  final ProcessResult result = await Process.run(
    'reg',
    <String>['query', kRunKey, '/v', kRunValueName],
  );
  return result.exitCode == 0 && '${result.stdout}'.contains(appPath);
}

/// Adds or removes the entry that starts the program with Windows.
///
/// The entry lives in this person's own registry, with no administrator
/// rights, and points at [appPath] only. A refused change throws with `reg`'s
/// own words.
Future<void> setStartAtLogin({
  required bool on,
  required String appPath,
}) async {
  if (!Platform.isWindows) {
    return;
  }
  final ProcessResult result = await Process.run(
    'reg',
    on
        ? <String>[
            'add',
            kRunKey,
            '/v',
            kRunValueName,
            '/t',
            'REG_SZ',
            '/d',
            '"$appPath"',
            '/f',
          ]
        : <String>['delete', kRunKey, '/v', kRunValueName, '/f'],
  );
  if (result.exitCode != 0) {
    throw StateError(
      'The start-with-Windows entry could not be changed: '
              '${result.stderr}'
          .trim(),
    );
  }
}

/// True once the window listener is added, so a profile switch does not add
/// the same listener again on every open.
bool _windowListenerAdded = false;

/// Starts the Windows window side: the close button hides the app when the
/// tray switch is on, and closes the app otherwise. Safe on other systems, and
/// safe to call again.
Future<void> prepareWindowsWindow({
  required String iconPath,
  required bool Function() shouldHide,
}) async {
  if (!Platform.isWindows) {
    return;
  }
  await windowManager.ensureInitialized();
  if (_windowListenerAdded) {
    return;
  }
  _windowListenerAdded = true;
  windowManager.addListener(TrayWindowListener(shouldHide: shouldHide));
}

/// Brings the window back from the tray, and puts it in front.
Future<void> showWindowsWindow() async {
  if (!Platform.isWindows) {
    return;
  }
  await windowManager.show();
  await windowManager.focus();
}

/// Closes the app from the tray menu. The library is saved on every change, so
/// nothing is lost.
Future<void> quitWindowsApp() async {
  if (!Platform.isWindows) {
    return;
  }
  await windowManager.destroy();
}

/// Hides the window instead of closing it, so the tray keeps the app.
class TrayWindowListener with WindowListener {
  TrayWindowListener({required this.shouldHide});

  /// True while the tray switch is on.
  final bool Function() shouldHide;

  @override
  void onWindowClose() {
    unawaited(
      shouldHide() ? windowManager.hide() : windowManager.destroy(),
    );
  }
}

/// The Windows key for a name in [kHotkeyKeys], or null when there is none.
PhysicalKeyboardKey? physicalKeyFor(String key) {
  if (key.length == 1) {
    final int code = key.toUpperCase().codeUnitAt(0);
    // Physical keys: A to Z start at 0x00070004; 1 to 9 at 0x0007001E, 0 next.
    if (code >= 0x41 && code <= 0x5A) {
      return PhysicalKeyboardKey(0x00070004 + code - 0x41);
    }
    if (code >= 0x31 && code <= 0x39) {
      return PhysicalKeyboardKey(0x0007001E + code - 0x31);
    }
    if (code == 0x30) {
      return const PhysicalKeyboardKey(0x00070027);
    }
    return null;
  }
  final int? number = int.tryParse(key.substring(1));
  if (key.startsWith('F') && number != null && number >= 1 && number <= 12) {
    return PhysicalKeyboardKey(0x0007003A + number - 1);
  }
  return null;
}

/// The package's name for one of my modifier words.
HotKeyModifier hotKeyModifierFor(String modifier) {
  switch (modifier) {
    case 'Alt':
      return HotKeyModifier.alt;
    case 'Shift':
      return HotKeyModifier.shift;
    case 'Win':
      return HotKeyModifier.meta;
    default:
      return HotKeyModifier.control;
  }
}
