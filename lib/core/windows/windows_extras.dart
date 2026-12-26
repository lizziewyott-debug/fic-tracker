/// The three Windows extras: minimise to the tray, start with Windows, and a
/// hotkey for quick add.
///
/// All three are off until I turn them on. The settings and the checks in this
/// file are plain Dart, so they are tested on any machine. The calls that need
/// Windows live behind [WindowsHost]; the real one is in `windows_platform.dart`
/// and this file never imports it. On Android, or with no host, every call does
/// nothing and nothing is thrown.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../db/dao/settings_dao.dart';

/// The keys I can hold with a hotkey: A to Z, 0 to 9, and F1 to F12.
const List<String> kHotkeyKeys = <String>[
  'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', //
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
  '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
  'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12',
];

/// The keys I can hold with a hotkey. A hotkey always has one of these.
const List<String> kHotkeyModifiers = <String>['Ctrl', 'Alt', 'Shift', 'Win'];

/// One hotkey: some modifiers and one other key, such as `Ctrl+Alt+F`.
@immutable
class HotkeyCombination {
  const HotkeyCombination(this.modifiers, this.key);

  /// In the order `Ctrl`, `Alt`, `Shift`, `Win`.
  final List<String> modifiers;

  /// One key from [kHotkeyKeys].
  final String key;

  /// The words to show, such as `Ctrl+Alt+F`.
  String get label => <String>[...modifiers, key].join('+');

  /// True when the combination could work: at least one of Ctrl, Alt or Win,
  /// and one key that is not already a modifier.
  bool get isUsable =>
      key.isNotEmpty &&
      kHotkeyKeys.contains(key) &&
      (modifiers.contains('Ctrl') ||
          modifiers.contains('Alt') ||
          modifiers.contains('Win'));

  @override
  bool operator ==(Object other) =>
      other is HotkeyCombination &&
      other.key == key &&
      listEquals(other.modifiers, modifiers);

  @override
  int get hashCode => Object.hash(key, Object.hashAll(modifiers));

  @override
  String toString() => label;
}

/// What the words I typed in the hotkey field mean.
class HotkeyCheck {
  const HotkeyCheck.ok(HotkeyCombination this.combination)
      : problem = null,
        isOk = true;

  const HotkeyCheck.refused(this.problem)
      : combination = null,
        isOk = false;

  final bool isOk;
  final HotkeyCombination? combination;

  /// A plain sentence for the screen when the words are not a hotkey.
  final String? problem;
}

/// Reads the words I typed, such as `ctrl + alt + f`.
///
/// The answer is the same hotkey every time, in one order and one spelling, so
/// two ways of typing it are one setting. A hotkey needs one of Ctrl, Alt or
/// Win; Shift alone cannot hold a system hotkey.
HotkeyCheck checkHotkey(String text) {
  final String clean = text.trim();
  if (clean.isEmpty) {
    return const HotkeyCheck.refused(
      'Type a hotkey, for example Ctrl+Alt+F.',
    );
  }
  final List<String> parts = <String>[
    for (final String part in clean.split('+'))
      if (part.trim().isNotEmpty) part.trim(),
  ];
  if (parts.length < 2) {
    return const HotkeyCheck.refused(
      'A hotkey needs Ctrl, Alt or Win and one other key, '
      'for example Ctrl+Alt+F.',
    );
  }
  final Set<String> modifiers = <String>{};
  String? key;
  for (final String part in parts) {
    final String upper = part.toUpperCase();
    final String? modifier = switch (upper) {
      'CTRL' || 'CONTROL' => 'Ctrl',
      'ALT' || 'OPTION' => 'Alt',
      'SHIFT' => 'Shift',
      'WIN' || 'WINDOWS' || 'META' || 'CMD' => 'Win',
      _ => null,
    };
    if (modifier != null) {
      if (!modifiers.add(modifier)) {
        return HotkeyCheck.refused(
          '$modifier is in the hotkey two times.',
        );
      }
      continue;
    }
    if (key != null) {
      return const HotkeyCheck.refused(
        'Use one key with the modifiers, for example Ctrl+Alt+F.',
      );
    }
    if (!kHotkeyKeys.contains(upper)) {
      return HotkeyCheck.refused(
        '"$part" is not a key a hotkey can use. Use A to Z, 0 to 9, '
        'or F1 to F12.',
      );
    }
    key = upper;
  }
  if (key == null) {
    return const HotkeyCheck.refused(
      'Add the key to press, for example Ctrl+Alt+F.',
    );
  }
  final List<String> ordered = <String>[
    for (final String known in kHotkeyModifiers)
      if (modifiers.contains(known)) known,
  ];
  final HotkeyCombination combination = HotkeyCombination(ordered, key);
  if (!combination.isUsable) {
    return const HotkeyCheck.refused(
      'A hotkey needs Ctrl, Alt or Win. Shift alone is not enough.',
    );
  }
  return HotkeyCheck.ok(combination);
}

/// The three switches and the hotkey, as I left them.
@immutable
class WindowsExtraSettings {
  const WindowsExtraSettings({
    this.tray = false,
    this.startWithWindows = false,
    this.hotkey = false,
    this.combination = defaultCombination,
  });

  static const String defaultCombination = 'Ctrl+Alt+F';

  /// True when the window goes to the tray instead of closing.
  final bool tray;

  /// True when Windows starts Fic Tracker when it starts.
  final bool startWithWindows;

  /// True when the quick-add hotkey is on.
  final bool hotkey;

  /// The hotkey words, such as `Ctrl+Alt+F`.
  final String combination;

  bool get anyOn => tray || startWithWindows || hotkey;

  WindowsExtraSettings copyWith({
    bool? tray,
    bool? startWithWindows,
    bool? hotkey,
    String? combination,
  }) {
    return WindowsExtraSettings(
      tray: tray ?? this.tray,
      startWithWindows: startWithWindows ?? this.startWithWindows,
      hotkey: hotkey ?? this.hotkey,
      combination: combination ?? this.combination,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'tray': tray,
        'startWithWindows': startWithWindows,
        'hotkey': hotkey,
        'combination': combination,
      };

  /// Reads the saved words. Anything missing or wrong is the default: off.
  static WindowsExtraSettings fromJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const WindowsExtraSettings();
    }
    final Map<String, Object?> data = _asMap(raw);
    String combination = defaultCombination;
    final Object? savedCombination = data['combination'];
    if (savedCombination is String) {
      final HotkeyCheck check = checkHotkey(savedCombination);
      if (check.isOk) {
        combination = check.combination!.label;
      }
    }
    return WindowsExtraSettings(
      tray: data['tray'] == true,
      startWithWindows: data['startWithWindows'] == true,
      hotkey: data['hotkey'] == true,
      combination: combination,
    );
  }

  static Map<String, Object?> _asMap(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return <String, Object?>{
          for (final MapEntry<Object?, Object?> entry in decoded.entries)
            '${entry.key}': entry.value,
        };
      }
    } on Object {
      // A broken setting is the same as no setting: everything stays off.
    }
    return <String, Object?>{};
  }
}

/// The platform calls, in one place. The real one is in `windows_platform.dart`.
abstract class WindowsHost {
  /// Lets the window close hide the window instead, when [on] is true.
  Future<void> setPreventClose({required bool on});

  /// Shows the tray icon, or takes it away.
  Future<void> setTray({
    required bool on,
    VoidCallback? onShow,
    VoidCallback? onQuit,
  });

  /// Turns "start with Windows" on or off.
  Future<void> setStartWithWindows({required bool on});

  /// Registers the quick-add hotkey, or clears it when [combination] is null.
  Future<void> setHotkey({
    required HotkeyCombination? combination,
    VoidCallback? onPressed,
  });
}

/// A host that does nothing, for Android, for tests and for a build without the
/// Windows packages.
class NoopWindowsHost implements WindowsHost {
  const NoopWindowsHost();

  @override
  Future<void> setPreventClose({required bool on}) async {}

  @override
  Future<void> setTray({
    required bool on,
    VoidCallback? onShow,
    VoidCallback? onQuit,
  }) async {}

  @override
  Future<void> setStartWithWindows({required bool on}) async {}

  @override
  Future<void> setHotkey({
    required HotkeyCombination? combination,
    VoidCallback? onPressed,
  }) async {}
}

/// Keeps the Windows extras and applies them.
///
/// Every call to [apply] is safe: on any platform other than Windows, and with
/// no host, it changes nothing. A platform call that fails only sets [problem]
/// to a plain sentence. Nothing here throws to a screen.
class WindowsExtras extends ChangeNotifier {
  WindowsExtras({
    required SettingsDao settings,
    WindowsHost? host,
    this.portable = false,
  })  : _settings = settings,
        _host = host ?? const NoopWindowsHost();

  /// The settings table key. One line of JSON, so a backup keeps it.
  static const String key = 'windows.extras';

  /// The service the app started, so a screen can change the settings.
  static WindowsExtras? shared;

  final SettingsDao _settings;
  final WindowsHost _host;

  /// True when this is the portable Windows copy. That copy never writes the
  /// start-with-Windows registry entry.
  final bool portable;

  /// Start with Windows is not offered in a portable copy.
  bool get canStartWithWindows => !portable;

  WindowsExtraSettings _values = const WindowsExtraSettings();
  String? _problem;
  bool _loaded = false;

  WindowsExtraSettings get values => _values;

  /// The current problem in plain words, or null when the last apply worked.
  String? get problem => _problem;

  bool get isLoaded => _loaded;

  /// True when this machine can use the extras at all.
  bool get isWindows => Platform.isWindows;

  /// Called when the quick-add hotkey is pressed. The app sets this.
  VoidCallback? onQuickAdd;

  /// Called when "Open Fic Tracker" is chosen in the tray menu.
  VoidCallback? onTrayOpen;

  /// Called when "Quit Fic Tracker" is chosen in the tray menu.
  VoidCallback? onTrayQuit;

  /// The hotkey as it will be registered, or null when the hotkey is off or
  /// the words are not a hotkey.
  HotkeyCombination? get quickAddHotKey {
    if (!_values.hotkey) {
      return null;
    }
    final HotkeyCheck check = checkHotkey(_values.combination);
    return check.isOk ? check.combination : null;
  }

  Future<void> load() async {
    final String? raw = await _settings.read(key);
    final WindowsExtraSettings saved = WindowsExtraSettings.fromJson(raw);
    _values = portable ? saved.copyWith(startWithWindows: false) : saved;
    _loaded = true;
    notifyListeners();
  }

  /// Saves the switches and applies them at once.
  Future<void> save(WindowsExtraSettings next) async {
    _values = portable ? next.copyWith(startWithWindows: false) : next;
    await _settings.write(key, _encode(next));
    notifyListeners();
    await apply();
  }

  /// Turns one switch on or off and applies it.
  Future<void> setTray({required bool on}) => save(_values.copyWith(tray: on));

  Future<void> setStartWithWindows({required bool on}) =>
      save(_values.copyWith(startWithWindows: on));

  /// Turns the hotkey on or off. Words that are not a hotkey are refused with
  /// a reason, even while the switch is off, so I see the problem before I turn
  /// the hotkey on.
  Future<String?> setHotkey({
    required bool on,
    String? combination,
  }) async {
    final String words = combination?.trim().isNotEmpty == true
        ? combination!.trim()
        : _values.combination;
    final HotkeyCheck check = checkHotkey(words);
    if (!check.isOk) {
      if (on && _values.hotkey) {
        await save(_values.copyWith(hotkey: false));
      }
      return check.problem;
    }
    await save(
      _values.copyWith(hotkey: on, combination: check.combination!.label),
    );
    return null;
  }

  /// Puts the switches into effect. Nothing runs on a machine that is not
  /// Windows, and a failure is kept as [problem].
  Future<void> apply() async {
    _problem = null;
    if (!Platform.isWindows) {
      notifyListeners();
      return;
    }
    try {
      await _host.setPreventClose(on: _values.tray);
      await _host.setTray(
        on: _values.tray,
        onShow: () => onTrayOpen?.call(),
        onQuit: () => onTrayQuit?.call(),
      );
      if (!portable) {
        await _host.setStartWithWindows(on: _values.startWithWindows);
      }
      await _host.setHotkey(
        combination: quickAddHotKey,
        onPressed: () => onQuickAdd?.call(),
      );
    } on Object catch (error) {
      _problem = 'Windows could not apply the change: $error';
    }
    notifyListeners();
  }

  static String _encode(WindowsExtraSettings values) =>
      jsonEncode(values.toJson());
}
