/// What one Settings page gets from the Settings screen.
///
/// A page reads the colours and the words it draws from [SettingsPageContext],
/// and asks for a change through [SettingsPageActions]. It never holds the
/// whole screen state, so a page can be read and changed on its own.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app.dart';
import '../../../core/models/enums.dart';
import '../../../theme/palettes.dart';

class SettingsPageContext {
  const SettingsPageContext({
    required this.context,
    required this.scope,
    required this.theme,
    required this.palette,
    required this.number,
    required this.actions,
  });

  final BuildContext context;
  final AppScope scope;
  final ThemeData theme;
  final AppPalette palette;
  final NumberFormat number;
  final SettingsPageActions actions;
}

/// The changes and the facts a Settings page may use. The Settings screen
/// implements this, so every page sees only this small list.
abstract class SettingsPageActions {
  Future<void> openAo3();
  Future<void> openDownloads();
  Future<void> openQuotes();
  Future<void> openBackups();
  Future<void> openThemePicker();
  Future<void> addSampleData(int count);
  Future<void> setMode(ThemeBrightnessMode mode);
  Future<void> backUpNow();
  Future<void> chooseFolder();
  Future<void> useDefaultFolder();
  Future<void> setFrequency(BackupFrequency? value);
  Future<void> changeKeepCount(int delta);

  ThemeBrightnessMode get mode;
  AppPalette get lightPalette;
  AppPalette get darkPalette;
  DateTime? get lastBackupAt;
  bool? get lastCheckOk;
  bool get backupRunning;
  String? get lastResult;
  bool get lastResultOk;
  BackupFrequency get frequency;
  int get keepCount;
  bool get usingDefaultFolder;
  String? get folderPath;
  int get libraryTotal;
  bool get loaded;
}
