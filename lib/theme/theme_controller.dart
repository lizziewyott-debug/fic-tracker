/// Keeps the chosen theme: light, dark or follow system, plus my own themes.
library;

import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/db/dao/settings_dao.dart';
import '../core/models/enums.dart';
import 'palettes.dart';

class ThemeController extends ChangeNotifier {
  ThemeController(this._settings);

  final SettingsDao _settings;

  ThemeBrightnessMode _mode = ThemeBrightnessMode.system;
  AppPalette _lightPalette = AppPalette.lightPalettes.first;
  AppPalette _darkPalette = AppPalette.darkPalettes.first;
  List<AppPalette> _customPalettes = <AppPalette>[];

  ThemeBrightnessMode get mode => _mode;
  AppPalette get lightPalette => _lightPalette;
  AppPalette get darkPalette => _darkPalette;
  List<AppPalette> get customPalettes =>
      List<AppPalette>.unmodifiable(_customPalettes);

  ThemeMode get themeMode {
    switch (_mode) {
      case ThemeBrightnessMode.light:
        return ThemeMode.light;
      case ThemeBrightnessMode.dark:
        return ThemeMode.dark;
      case ThemeBrightnessMode.system:
        return ThemeMode.system;
    }
  }

  /// Every theme I can pick for a light or dark screen.
  List<AppPalette> availableFor({required bool dark}) {
    final List<AppPalette> built = AppPalette.forBrightness(dark: dark);
    final List<AppPalette> custom =
        _customPalettes.where((AppPalette p) => p.isDark == dark).toList();
    return <AppPalette>[...built, ...custom];
  }

  /// The theme in use right now, for whatever brightness the screen has.
  AppPalette paletteFor(Brightness brightness) {
    return brightness == Brightness.dark ? _darkPalette : _lightPalette;
  }

  Future<void> load() async {
    final String? modeText = await _settings.read(SettingsKeys.themeMode);
    _mode = ThemeBrightnessMode.fromDb(modeText);
    final String? lightId = await _settings.read(SettingsKeys.lightPaletteId);
    final String? darkId = await _settings.read(SettingsKeys.darkPaletteId);
    _lightPalette =
        _findPalette(lightId, dark: false) ?? AppPalette.lightPalettes.first;
    _darkPalette =
        _findPalette(darkId, dark: true) ?? AppPalette.darkPalettes.first;
    _customPalettes =
        _decodeCustom(await _settings.read(SettingsKeys.customPalettes));
    // Custom themes load first, so a saved custom choice above can find it.
    if (lightId != null &&
        !_lightPalette.id.startsWith('custom') &&
        lightId.startsWith('custom')) {
      _lightPalette = _findPalette(lightId, dark: false) ?? _lightPalette;
    }
    notifyListeners();
  }

  Future<void> setMode(ThemeBrightnessMode value) async {
    if (_mode == value) {
      return;
    }
    _mode = value;
    await _settings.write(SettingsKeys.themeMode, value.dbValue);
    notifyListeners();
  }

  Future<void> selectPalette(AppPalette palette) async {
    if (palette.isDark) {
      _darkPalette = palette;
      await _settings.write(SettingsKeys.darkPaletteId, palette.id);
    } else {
      _lightPalette = palette;
      await _settings.write(SettingsKeys.lightPaletteId, palette.id);
    }
    notifyListeners();
  }

  /// Saves a custom theme. A theme with the same id is replaced.
  Future<void> saveCustom(AppPalette palette) async {
    final List<AppPalette> next = <AppPalette>[
      ..._customPalettes.where((AppPalette p) => p.id != palette.id),
      palette,
    ];
    _customPalettes = next;
    await _settings.write(SettingsKeys.customPalettes, _encodeCustom(next));
    notifyListeners();
  }

  Future<void> renameCustom(String id, String name) async {
    final int index = _customPalettes.indexWhere((AppPalette p) => p.id == id);
    if (index < 0 || name.trim().isEmpty) {
      return;
    }
    final AppPalette renamed =
        _customPalettes[index].copyWith(name: name.trim(), isCustom: true);
    final List<AppPalette> next = List<AppPalette>.of(_customPalettes);
    next[index] = renamed;
    _customPalettes = next;
    if (_lightPalette.id == id) {
      _lightPalette = renamed;
    }
    if (_darkPalette.id == id) {
      _darkPalette = renamed;
    }
    await _settings.write(SettingsKeys.customPalettes, _encodeCustom(next));
    notifyListeners();
  }

  Future<void> deleteCustom(String id) async {
    final List<AppPalette> next =
        _customPalettes.where((AppPalette p) => p.id != id).toList();
    if (next.length == _customPalettes.length) {
      return;
    }
    _customPalettes = next;
    await _settings.write(SettingsKeys.customPalettes, _encodeCustom(next));
    if (_lightPalette.id == id) {
      _lightPalette = AppPalette.lightPalettes.first;
      await _settings.write(SettingsKeys.lightPaletteId, _lightPalette.id);
    }
    if (_darkPalette.id == id) {
      _darkPalette = AppPalette.darkPalettes.first;
      await _settings.write(SettingsKeys.darkPaletteId, _darkPalette.id);
    }
    notifyListeners();
  }

  /// A new custom theme, built from the theme on screen now.
  AppPalette draftCustomTheme(AppPalette base, String name) {
    final String id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    return base.copyWith(id: id, name: name, isCustom: true);
  }

  AppPalette? _findPalette(String? id, {required bool dark}) {
    if (id == null) {
      return null;
    }
    for (final AppPalette palette in <AppPalette>[
      ...AppPalette.forBrightness(dark: dark),
      ..._customPalettes,
    ]) {
      if (palette.id == id) {
        return palette;
      }
    }
    return AppPalette.byId(id, dark: dark);
  }

  String _encodeCustom(List<AppPalette> palettes) {
    return jsonEncode(palettes.map((AppPalette p) => p.toJson()).toList());
  }

  List<AppPalette> _decodeCustom(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return <AppPalette>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List<Object?>) {
        return <AppPalette>[];
      }
      return decoded
          .whereType<Map<String, Object?>>()
          .map(AppPalette.fromJson)
          .toList();
    } on FormatException {
      return <AppPalette>[];
    }
  }
}
