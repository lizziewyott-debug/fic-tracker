/// Small key/value store for app settings, held in the same database file so a
/// backup always carries my settings too.
library;

import 'package:sqflite/sqflite.dart';

import '../app_database.dart';

class SettingsKeys {
  const SettingsKeys._();

  static const String themeMode = 'theme.mode';
  static const String lightPaletteId = 'theme.lightPaletteId';
  static const String darkPaletteId = 'theme.darkPaletteId';
  static const String customPalettes = 'theme.customPalettes';
  static const String backupFrequency = 'backup.frequency';
  static const String backupFolder = 'backup.folder';
  static const String backupKeepCount = 'backup.keepCount';
  static const String lastBackupAt = 'backup.lastAt';
  static const String lastRestoreCheckAt = 'backup.lastCheckAt';
  static const String lastRestoreCheckOk = 'backup.lastCheckOk';
  static const String failFast = 'app.failFast';
  static const String ao3BlockedUntil = 'ao3.blockedUntil';
  static const String ao3BlockStrikes = 'ao3.blockStrikes';
  static const String ao3BlockReason = 'ao3.blockReason';
}

class SettingsDao {
  SettingsDao(Database db)
      : _db = db,
        _app = null;

  /// Reads the handle from [AppDatabase] on every call, so settings keep working
  /// after a restore reopens the library.
  SettingsDao.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  Future<String?> read(String key) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'settings',
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return rows.first['value'] as String?;
  }

  Future<void> write(String key, String value) async {
    await _database.insert(
      'settings',
      <String, Object?>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> remove(String key) async {
    await _database
        .delete('settings', where: 'key = ?', whereArgs: <Object?>[key]);
  }

  Future<Map<String, String>> readAll() async {
    final List<Map<String, Object?>> rows = await _database.query('settings');
    return <String, String>{
      for (final Map<String, Object?> row in rows)
        (row['key'] as String?) ?? '': (row['value'] as String?) ?? '',
    };
  }

  Future<int?> readInt(String key) async {
    final String? value = await read(key);
    return value == null ? null : int.tryParse(value);
  }

  Future<void> writeInt(String key, int value) => write(key, '$value');

  Future<bool?> readBool(String key) async {
    final String? value = await read(key);
    if (value == null) {
      return null;
    }
    return value == 'true';
  }

  Future<void> writeBool(String key, bool value) =>
      write(key, value ? 'true' : 'false');
}
