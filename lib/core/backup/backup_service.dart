/// Backups: make, check, restore, schedule.
///
/// A backup is one file, `<name>.ficbackup`, which is a zip holding:
/// - `manifest.json` - format, version, time, schema version, work count, sha256
/// - `database.sqlite` - a full copy of the library
///
/// Rules from MASTER_PROMPT.md:
/// - Back up before any database change, import or app update.
/// - Check that each backup can be restored, and warn if one fails.
/// - One-click backup and restore, plus scheduled backups (how often, where,
///   how many).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../db/dao/settings_dao.dart';
import '../models/enums.dart';
import 'sha256.dart';

class BackupInfo {
  const BackupInfo({
    required this.path,
    required this.createdAt,
    required this.sizeBytes,
    required this.isVerified,
    this.note,
    this.workCount = 0,
  });

  final String path;
  final DateTime createdAt;
  final int sizeBytes;
  final bool isVerified;
  final String? note;
  final int workCount;

  String get fileName => p.basename(path);

  BackupInfo copyWith({bool? isVerified, String? note, int? workCount}) {
    return BackupInfo(
      path: path,
      createdAt: createdAt,
      sizeBytes: sizeBytes,
      isVerified: isVerified ?? this.isVerified,
      note: note ?? this.note,
      workCount: workCount ?? this.workCount,
    );
  }
}

class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

class BackupService {
  BackupService({
    required AppDatabase database,
    required SettingsDao settings,
    required Directory defaultFolder,
  })  : _database = database,
        _settings = settings,
        _defaultFolder = defaultFolder;

  static const String fileSuffix = '.ficbackup';
  static const String _formatName = 'fic-tracker-backup';
  static const int _formatVersion = 1;

  final AppDatabase _database;
  final SettingsDao _settings;
  final Directory _defaultFolder;

  Directory get defaultFolder => _defaultFolder;

  /// Folder chosen by me, or the default app folder.
  Future<Directory> resolveFolder() async {
    final String? saved = await _settings.read(SettingsKeys.backupFolder);
    final Directory folder = (saved == null || saved.trim().isEmpty)
        ? _defaultFolder
        : Directory(saved);
    if (!folder.existsSync()) {
      await folder.create(recursive: true);
    }
    return folder;
  }

  Future<int> keepCount() async {
    final int? value = await _settings.readInt(SettingsKeys.backupKeepCount);
    return (value == null || value < 1) ? 10 : value;
  }

  Future<BackupFrequency> frequency() async {
    return BackupFrequency.fromDb(
      await _settings.read(SettingsKeys.backupFrequency),
    );
  }

  /// Makes a backup and checks that it opens again.
  Future<BackupInfo> createBackup({String? folder, String note = ''}) async {
    final Directory target =
        folder == null ? await resolveFolder() : Directory(folder);
    if (!target.existsSync()) {
      await target.create(recursive: true);
    }

    final Uint8List sqliteBytes = await _snapshotDatabase();
    final int workCount = await _countWorks();

    final DateTime now = DateTime.now();
    // Two backups can land in the same millisecond, and the copy made just
    // before a restore must never overwrite the file being restored.
    final String path = _uniquePath(target, _stampFor(now));

    final Map<String, Object?> manifest = <String, Object?>{
      'format': _formatName,
      'formatVersion': _formatVersion,
      'createdAt': now.toUtc().toIso8601String(),
      'schemaVersion': _database.schemaVersion,
      'workCount': workCount,
      'databaseBytes': sqliteBytes.length,
      'databaseSha256': sha256Hex(sqliteBytes),
      'note': note,
    };
    final Uint8List manifestBytes = Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(manifest)));

    final Archive archive = Archive();
    archive.addFile(
        ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
    archive.addFile(
        ArchiveFile('database.sqlite', sqliteBytes.length, sqliteBytes));
    final List<int>? encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw const BackupException('The backup file could not be written.');
    }
    final File file = File(path);
    await file.writeAsBytes(encoded, flush: true);

    BackupInfo info = BackupInfo(
      path: path,
      createdAt: now,
      sizeBytes: await file.length(),
      isVerified: false,
      workCount: workCount,
      note: note,
    );
    info = await verify(path);
    await _log(info);
    await _settings.write(
        SettingsKeys.lastBackupAt, now.toUtc().toIso8601String());
    await rotateOldBackups();
    return info;
  }

  /// Reads the backup back and opens the library inside it.
  Future<BackupInfo> verify(String path) async {
    final File file = File(path);
    if (!file.existsSync()) {
      throw BackupException('The backup file is missing: $path');
    }
    final int size = await file.length();
    final Map<String, Object?> manifest;
    final Uint8List sqliteBytes;
    try {
      final Archive archive =
          ZipDecoder().decodeBytes(await file.readAsBytes());
      final ArchiveFile? manifestFile = archive.findFile('manifest.json');
      final ArchiveFile? dbFile = archive.findFile('database.sqlite');
      if (manifestFile == null || dbFile == null) {
        throw const BackupException('This file is not a Fic Tracker backup.');
      }
      final Object? decoded =
          jsonDecode(utf8.decode(manifestFile.content as List<int>));
      if (decoded is! Map<String, Object?>) {
        throw const BackupException('The backup details cannot be read.');
      }
      manifest = decoded;
      sqliteBytes = Uint8List.fromList(dbFile.content as List<int>);
    } on BackupException {
      rethrow;
    } catch (error) {
      return BackupInfo(
        path: path,
        createdAt: file.lastModifiedSync(),
        sizeBytes: size,
        isVerified: false,
        note: 'Damaged file: $error',
      );
    }

    if (manifest['format'] != _formatName) {
      return BackupInfo(
        path: path,
        createdAt: file.lastModifiedSync(),
        sizeBytes: size,
        isVerified: false,
        note: 'This is not a Fic Tracker backup.',
      );
    }
    final int formatVersion = (manifest['formatVersion'] as num?)?.toInt() ?? 0;
    if (formatVersion > _formatVersion) {
      return BackupInfo(
        path: path,
        createdAt: file.lastModifiedSync(),
        sizeBytes: size,
        isVerified: false,
        note:
            'This backup was made by a newer Fic Tracker. Update the app first.',
      );
    }
    final String expectedHash = (manifest['databaseSha256'] as String?) ?? '';
    if (expectedHash.isEmpty || sha256Hex(sqliteBytes) != expectedHash) {
      return BackupInfo(
        path: path,
        createdAt: file.lastModifiedSync(),
        sizeBytes: size,
        isVerified: false,
        note: 'The library inside this backup is damaged.',
        workCount: (manifest['workCount'] as num?)?.toInt() ?? 0,
      );
    }

    final DateTime createdAt =
        DateTime.tryParse((manifest['createdAt'] as String?) ?? '')
                ?.toLocal() ??
            file.lastModifiedSync();
    final int workCount = (manifest['workCount'] as num?)?.toInt() ?? 0;

    // Last check: open the copied library and count the works.
    final Directory temp = await Directory.systemTemp.createTemp('fic_verify_');
    try {
      final String tempPath = p.join(temp.path, 'check.sqlite');
      await File(tempPath).writeAsBytes(sqliteBytes, flush: true);
      final Database probe = await AppDatabase.defaultFactory().openDatabase(
        tempPath,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      try {
        final List<Map<String, Object?>> check =
            await probe.rawQuery('PRAGMA integrity_check');
        final Object? result = check.isEmpty ? null : check.first.values.first;
        if (result != 'ok') {
          return BackupInfo(
            path: path,
            createdAt: createdAt,
            sizeBytes: size,
            isVerified: false,
            note: 'The library inside this backup did not pass its own check.',
            workCount: workCount,
          );
        }
        final List<Map<String, Object?>> counted =
            await probe.rawQuery('SELECT COUNT(*) AS n FROM works');
        final int found = (counted.first['n'] as int?) ?? 0;
        if (workCount > 0 && found != workCount) {
          return BackupInfo(
            path: path,
            createdAt: createdAt,
            sizeBytes: size,
            isVerified: false,
            note: 'The backup says $workCount works but holds $found.',
            workCount: found,
          );
        }
        return BackupInfo(
          path: path,
          createdAt: createdAt,
          sizeBytes: size,
          isVerified: true,
          workCount: found,
        );
      } finally {
        await probe.close();
      }
    } catch (error) {
      return BackupInfo(
        path: path,
        createdAt: createdAt,
        sizeBytes: size,
        isVerified: false,
        note: 'The library inside this backup did not open: $error',
        workCount: workCount,
      );
    } finally {
      await temp.delete(recursive: true);
    }
  }

  /// Restores a backup. The current library is saved first, so a failure puts
  /// it back and nothing is lost.
  Future<void> restore(String path) async {
    final BackupInfo check = await verify(path);
    if (!check.isVerified) {
      throw BackupException(
        'This backup cannot be restored: ${check.note ?? 'it did not pass the check.'}',
      );
    }

    final BackupInfo safety =
        await createBackup(note: 'Automatic copy before restore');
    final Directory temp =
        await Directory.systemTemp.createTemp('fic_restore_');
    try {
      final Archive archive =
          ZipDecoder().decodeBytes(await File(path).readAsBytes());
      final ArchiveFile dbFile = archive.findFile('database.sqlite')!;
      final String incoming = p.join(temp.path, 'database.sqlite');
      await File(incoming)
          .writeAsBytes(dbFile.content as List<int>, flush: true);

      final String dbPath = _database.filePath;
      // The new library is copied next to the live one first. Nothing is
      // touched until that copy is complete, so a failed copy cannot leave the
      // app without a library.
      final String staging = '$dbPath.restoring';
      await File(incoming).copy(staging);
      await _database.close();
      try {
        for (final String suffix in <String>['', '-wal', '-shm']) {
          final File side = File('$dbPath$suffix');
          if (side.existsSync()) {
            await side.delete();
          }
        }
        await File(staging).rename(dbPath);
      } on Object {
        // Put the library back the way it was a moment ago.
        await _putBack(safety.path, dbPath);
        await _database.open();
        throw const BackupException(
          'That backup could not be put in place, so Fic Tracker put your '
          'library back the way it was. Nothing was lost.',
        );
      } finally {
        final File left = File(staging);
        if (left.existsSync()) {
          await left.delete();
        }
      }

      try {
        await _database.open();
      } catch (error) {
        await _database.close();
        await _putBack(safety.path, dbPath);
        await _database.open();
        throw const BackupException(
          'That backup could not be opened, so Fic Tracker put your library back '
          'the way it was. Nothing was lost.',
        );
      }
    } finally {
      await temp.delete(recursive: true);
    }
  }

  /// Writes the library inside a backup file over the live library file.
  Future<void> _putBack(String backupPath, String dbPath) async {
    final Archive archive =
        ZipDecoder().decodeBytes(await File(backupPath).readAsBytes());
    final ArchiveFile dbFile = archive.findFile('database.sqlite')!;
    await File(dbPath).writeAsBytes(dbFile.content as List<int>, flush: true);
  }

  /// Backups in the chosen folder, newest first.
  Future<List<BackupInfo>> listBackups({String? folder}) async {
    final Directory target =
        folder == null ? await resolveFolder() : Directory(folder);
    if (!target.existsSync()) {
      return <BackupInfo>[];
    }
    final List<File> files = target
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith(fileSuffix))
        .toList()
      ..sort((File a, File b) =>
          b.lastModifiedSync().compareTo(a.lastModifiedSync()));

    final List<BackupInfo> result = <BackupInfo>[];
    for (final File file in files) {
      result.add(BackupInfo(
        path: file.path,
        createdAt: file.lastModifiedSync(),
        sizeBytes: file.lengthSync(),
        isVerified: false,
      ));
    }
    return result;
  }

  /// Makes a backup when the schedule says one is due. Safe to call on start.
  Future<BackupInfo?> runScheduledIfDue() async {
    final BackupFrequency every = await frequency();
    if (every == BackupFrequency.off) {
      return null;
    }
    final String? lastText = await _settings.read(SettingsKeys.lastBackupAt);
    final DateTime? last =
        lastText == null ? null : DateTime.tryParse(lastText)?.toLocal();
    final DateTime now = DateTime.now();
    if (last != null && now.difference(last).inHours < every.days * 24) {
      return null;
    }
    final BackupInfo info = await createBackup(note: 'Scheduled backup');
    await _settings.write(
      SettingsKeys.lastRestoreCheckAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    await _settings.writeBool(SettingsKeys.lastRestoreCheckOk, info.isVerified);
    return info;
  }

  /// Keeps the newest [keepCount] backups that this app made.
  Future<void> rotateOldBackups() async {
    final int keep = await keepCount();
    final Directory folder = await resolveFolder();
    if (!folder.existsSync()) {
      return;
    }
    final List<File> mine = folder
        .listSync()
        .whereType<File>()
        .where((File f) => p.basename(f.path).startsWith('fic-tracker-'))
        .where((File f) => f.path.endsWith(fileSuffix))
        .toList()
      ..sort((File a, File b) =>
          b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (int i = keep; i < mine.length; i++) {
      try {
        await mine[i].delete();
      } on FileSystemException {
        // A file that will not delete is not worth failing the backup for.
      }
    }
  }

  Future<void> setSchedule({
    BackupFrequency? every,
    String? folder,
    int? keep,
  }) async {
    if (every != null) {
      await _settings.write(SettingsKeys.backupFrequency, every.dbValue);
    }
    if (folder != null) {
      await _settings.write(SettingsKeys.backupFolder, folder);
    }
    if (keep != null) {
      await _settings.writeInt(SettingsKeys.backupKeepCount, keep);
    }
  }

  Future<Uint8List> _snapshotDatabase() async {
    final Database db = _database.db;
    try {
      final List<Map<String, Object?>> rows =
          await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      if (rows.isEmpty) {
        throw const BackupException(
            'The library could not be prepared for backup.');
      }
    } on BackupException {
      rethrow;
    } on Object {
      // A database without a write-ahead log answers this with an error.
    }

    final Directory temp =
        await Directory.systemTemp.createTemp('fic_snapshot_');
    try {
      final String target = p.join(temp.path, 'snapshot.sqlite');
      final String safePath = target.replaceAll("'", "''");
      await db.execute("VACUUM INTO '$safePath'");
      return await File(target).readAsBytes();
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<int> _countWorks() async {
    final List<Map<String, Object?>> rows =
        await _database.db.rawQuery('SELECT COUNT(*) AS n FROM works');
    final Object? value = rows.isEmpty ? null : rows.first['n'];
    return value is int ? value : 0;
  }

  Future<void> _log(BackupInfo info) async {
    try {
      await _database.db.insert('backup_log', <String, Object?>{
        'path': info.path,
        'created_at': info.createdAt.toUtc().millisecondsSinceEpoch,
        'size_bytes': info.sizeBytes,
        'is_verified': info.isVerified ? 1 : 0,
        'note': info.note,
      });
    } on Object {
      // The log is a convenience; a failed log must not lose the backup.
    }
  }

  static String _stampFor(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${time.year}${two(time.month)}${two(time.day)}-'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}-'
        '${time.millisecond.toString().padLeft(3, '0')}';
  }

  /// A file name that is not used yet, so no backup overwrites another.
  static String _uniquePath(Directory folder, String stamp) {
    String path = p.join(folder.path, 'fic-tracker-$stamp$fileSuffix');
    int counter = 2;
    while (File(path).existsSync()) {
      path = p.join(folder.path, 'fic-tracker-$stamp-$counter$fileSuffix');
      counter++;
    }
    return path;
  }
}
