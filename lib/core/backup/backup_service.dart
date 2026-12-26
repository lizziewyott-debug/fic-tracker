/// Backups: make, check, restore, schedule, and save to more than one place.
///
/// A backup is one file, `<name>.ficbackup`, which is a zip holding:
/// - `manifest.json` - format, version, time, schema version, work count, sha256
/// - `database.sqlite` - a full copy of the library
///
/// The file can be locked with a password. A locked file is not a zip any
/// more: it is one AES-256-GCM file that holds the zip. [BackupCrypto] reads
/// and writes it, and the password is never stored.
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
import '../errors/plain_problem.dart';
import '../models/enums.dart';
import '../safety/activity_log.dart';
import 'backup_crypto.dart';
import 'backup_locations.dart';
import 'sha256.dart';

/// What one backup file holds.
class BackupInfo {
  const BackupInfo({
    required this.path,
    required this.createdAt,
    required this.sizeBytes,
    required this.isVerified,
    this.note,
    this.workCount = 0,
    this.appVersion = '',
    this.schemaVersion = 0,
    this.isEncrypted = false,
  });

  final String path;
  final DateTime createdAt;
  final int sizeBytes;
  final bool isVerified;
  final String? note;
  final int workCount;

  /// The app that made the file. Empty for a file from before 1.2.0.
  final String appVersion;

  /// The library version inside the file.
  final int schemaVersion;

  final bool isEncrypted;

  String get fileName => p.basename(path);

  BackupInfo copyWith({
    bool? isVerified,
    String? note,
    int? workCount,
    String? appVersion,
    int? schemaVersion,
    bool? isEncrypted,
  }) {
    return BackupInfo(
      path: path,
      createdAt: createdAt,
      sizeBytes: sizeBytes,
      isVerified: isVerified ?? this.isVerified,
      note: note ?? this.note,
      workCount: workCount ?? this.workCount,
      appVersion: appVersion ?? this.appVersion,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      isEncrypted: isEncrypted ?? this.isEncrypted,
    );
  }
}

/// What a backup holds, before anything is restored.
class BackupPreview {
  const BackupPreview({
    required this.path,
    required this.fileName,
    required this.sizeBytes,
    this.createdAt,
    this.appVersion = '',
    this.schemaVersion = 0,
    this.workCount = 0,
    this.isEncrypted = false,
    this.isVerified = false,
    this.problem,
  });

  final String path;
  final String fileName;
  final int sizeBytes;
  final DateTime? createdAt;
  final String appVersion;
  final int schemaVersion;
  final int workCount;
  final bool isEncrypted;
  final bool isVerified;

  /// Plain words when the file cannot be restored.
  final String? problem;

  bool get canRestore => isVerified && problem == null;
}

/// What one test restore found in a temporary copy of a backup.
class TestRestoreResult {
  const TestRestoreResult({
    required this.ok,
    this.workCount = 0,
    this.authorCount = 0,
    this.tagCount = 0,
    this.shelfCount = 0,
    this.settingsCount = 0,
    this.integrity = '',
    this.problem,
    this.tempDeleted = false,
  });

  final bool ok;
  final int workCount;
  final int authorCount;
  final int tagCount;
  final int shelfCount;
  final int settingsCount;
  final String integrity;
  final String? problem;
  final bool tempDeleted;
}

/// One place that a backup was saved to.
class BackupSavedTo {
  const BackupSavedTo({
    required this.locationId,
    required this.locationName,
    required this.fileName,
    required this.ok,
    this.savedAt,
    this.error,
  });

  final String locationId;
  final String locationName;
  final String fileName;
  final bool ok;
  final DateTime? savedAt;
  final String? error;
}

/// The whole run: the device copy first, then every other place.
class BackupRun {
  const BackupRun({required this.device, required this.places});

  final BackupInfo device;

  /// One result per extra place. The device copy is not repeated here.
  final List<BackupSavedTo> places;

  bool get allGood =>
      device.isVerified && places.every((BackupSavedTo place) => place.ok);

  List<BackupSavedTo> get failed =>
      places.where((BackupSavedTo place) => !place.ok).toList();
}

class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The result of reading one backup file.
class _Checked {
  const _Checked({
    required this.info,
    this.sqliteBytes,
    this.manifest,
  });

  final BackupInfo info;
  final Uint8List? sqliteBytes;
  final Map<String, Object?>? manifest;
}

/// One place that can hold files. The default one uses the file system; a
/// phone passes its own for a folder chosen with the system picker.
abstract class BackupPlaceIO {
  Future<void> write(BackupLocation location, String fileName, Uint8List bytes);

  Future<Uint8List?> read(BackupLocation location, String fileName);

  Future<List<String>> list(BackupLocation location);

  Future<void> delete(BackupLocation location, String fileName);
}

/// Files in a folder on this machine, or in the app's own backup folder.
class FileBackupPlaceIO implements BackupPlaceIO {
  const FileBackupPlaceIO({required this.deviceFolder});

  final Directory deviceFolder;

  Directory folderFor(BackupLocation location) {
    if (location.isDevice) {
      return deviceFolder;
    }
    final String? path = location.path;
    if (path == null || path.isEmpty) {
      throw const BackupException('That backup place has no folder.');
    }
    return Directory(path);
  }

  @override
  Future<void> write(
    BackupLocation location,
    String fileName,
    Uint8List bytes,
  ) async {
    final Directory folder = folderFor(location);
    if (!folder.existsSync()) {
      await folder.create(recursive: true);
    }
    final File target = File(p.join(folder.path, fileName));
    // A part file is written first, so a half-saved copy never takes the name
    // of a good backup.
    final File part = File('${target.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    if (target.existsSync()) {
      await target.delete();
    }
    await part.rename(target.path);
  }

  @override
  Future<Uint8List?> read(BackupLocation location, String fileName) async {
    final File file = File(p.join(folderFor(location).path, fileName));
    if (!file.existsSync()) {
      return null;
    }
    return file.readAsBytes();
  }

  @override
  Future<List<String>> list(BackupLocation location) async {
    final Directory folder = folderFor(location);
    if (!folder.existsSync()) {
      return const <String>[];
    }
    return <String>[
      for (final FileSystemEntity item in folder.listSync())
        if (item is File) p.basename(item.path),
    ];
  }

  @override
  Future<void> delete(BackupLocation location, String fileName) async {
    final File file = File(p.join(folderFor(location).path, fileName));
    if (file.existsSync()) {
      await file.delete();
    }
  }
}

class BackupService {
  BackupService({
    required AppDatabase database,
    required SettingsDao settings,
    required Directory defaultFolder,
    BackupLocationStore? locations,
    BackupPlaceIO? placeIO,
    this.appVersion = '',
  })  : _database = database,
        _settings = settings,
        _defaultFolder = defaultFolder,
        _locations = locations ??
            BackupLocationStore(rootFolder: defaultFolder.parent.path),
        _placeIO = placeIO ?? FileBackupPlaceIO(deviceFolder: defaultFolder);

  static const String fileSuffix = '.ficbackup';
  static const String _formatName = 'fic-tracker-backup';
  static const int _formatVersion = 1;

  final AppDatabase _database;
  final SettingsDao _settings;
  final Directory _defaultFolder;
  final BackupLocationStore _locations;
  final BackupPlaceIO _placeIO;

  /// The version written into each new backup. Empty is allowed for tests.
  final String appVersion;

  Directory get defaultFolder => _defaultFolder;

  BackupLocationStore get locations => _locations;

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

  /// The places where backups go, with the device one first.
  Future<List<BackupLocation>> places() async =>
      _locations.load(deviceKeepCount: await keepCount());

  /// Makes a backup and checks that it opens again.
  ///
  /// [password] locks the file. It is used for this save only and is not kept.
  Future<BackupInfo> createBackup({
    String? folder,
    String note = '',
    String? password,
  }) async {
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
      'appVersion': appVersion,
      'encrypted': password != null && password.isNotEmpty,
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
    final bool locked = password != null && password.isNotEmpty;
    final List<int> bytes = locked
        ? await encryptFile(
            bytes: encoded,
            password: password,
            appVersion: appVersion,
            createdAt: now,
          )
        : encoded;
    final File file = File(path);
    await file.writeAsBytes(bytes, flush: true);

    BackupInfo info = BackupInfo(
      path: path,
      createdAt: now,
      sizeBytes: await file.length(),
      isVerified: false,
      workCount: workCount,
      note: note,
      appVersion: appVersion,
      schemaVersion: _database.schemaVersion,
      isEncrypted: locked,
    );
    info = await verify(path, password: locked ? password : null);
    await _log(info);
    await _settings.write(
        SettingsKeys.lastBackupAt, now.toUtc().toIso8601String());
    await rotateOldBackups();
    await _logActivity(
      kind: ActivityKind.backup,
      action: note.isEmpty ? 'made a backup' : 'made a backup: $note',
      summary: '${info.fileName} · ${info.workCount} fics'
          '${info.isVerified ? '' : ' · the check failed'}',
    );
    return info;
  }

  /// Saves a backup to the device first, then to every other turned-on place.
  ///
  /// A place that fails never stops the others, and never removes an older
  /// backup. The failure is kept in the place list and retried later.
  Future<BackupRun> backUpEverywhere({
    String? password,
    String note = '',
  }) async {
    final BackupInfo device =
        await createBackup(note: note, password: password);
    final List<BackupLocation> all = await places();
    final List<BackupSavedTo> results = <BackupSavedTo>[];
    if (!device.isVerified) {
      return BackupRun(device: device, places: results);
    }
    final File deviceFile = File(device.path);
    if (!deviceFile.existsSync()) {
      // Nothing to copy from. The run still reports the device result.
      return BackupRun(device: device, places: results);
    }
    final Uint8List bytes = await deviceFile.readAsBytes();
    for (final BackupLocation place in all) {
      if (place.isDevice || !place.enabled) {
        continue;
      }
      results.add(await _saveToPlace(
        place,
        device.fileName,
        bytes,
        password: password,
      ));
    }
    return BackupRun(device: device, places: results);
  }

  /// Tries the places that failed last time, using the newest good backup.
  Future<List<BackupSavedTo>> retryFailedPlaces({String? password}) async {
    final List<BackupLocation> all = await places();
    final List<BackupSavedTo> results = <BackupSavedTo>[];
    final BackupInfo? newest = await newestDeviceBackup();
    if (newest == null) {
      return results;
    }
    final Uint8List bytes = await File(newest.path).readAsBytes();
    for (final BackupLocation place in all) {
      if (place.isDevice || !place.enabled || place.failures == 0) {
        continue;
      }
      results.add(await _saveToPlace(
        place,
        newest.fileName,
        bytes,
        password: password,
      ));
    }
    return results;
  }

  Future<BackupSavedTo> _saveToPlace(
    BackupLocation place,
    String fileName,
    Uint8List bytes, {
    String? password,
  }) async {
    final DateTime now = DateTime.now();
    try {
      await _placeIO.write(place, fileName, bytes);
      final Uint8List? back = await _placeIO.read(place, fileName);
      if (back == null) {
        throw const BackupException('The copy is not there after saving.');
      }
      if (back.length != bytes.length || sha256Hex(back) != sha256Hex(bytes)) {
        throw const BackupException(
            'The copy is not the same size as the backup. It may have been '
            'cut off.');
      }
      final _Checked check = await _inspect(
        back,
        path: p.join(place.where, fileName),
        password: password,
      );
      if (!check.info.isVerified) {
        throw BackupException(
            check.info.note ?? 'The copy did not pass its check.');
      }
      await _locations.markSuccess(place.id, now);
      await _rotatePlace(place, keepName: fileName);
      return BackupSavedTo(
        locationId: place.id,
        locationName: place.name,
        fileName: fileName,
        ok: true,
        savedAt: now,
      );
    } on Object catch (error) {
      final String message = _plainError(error);
      await _locations.markFailure(place.id, message, now);
      return BackupSavedTo(
        locationId: place.id,
        locationName: place.name,
        fileName: fileName,
        ok: false,
        savedAt: now,
        error: message,
      );
    }
  }

  /// Removes old copies in one place, but never the copy just saved and never
  /// when the new copy failed.
  Future<void> _rotatePlace(BackupLocation place,
      {required String keepName}) async {
    try {
      final List<String> names = <String>[
        for (final String name in await _placeIO.list(place))
          if (name.startsWith('fic-tracker-') && name.endsWith(fileSuffix))
            name,
      ]..sort((String a, String b) => b.compareTo(a));
      final int keep = place.keepCount < 1 ? 1 : place.keepCount;
      for (int i = keep; i < names.length; i++) {
        if (names[i] == keepName) {
          continue;
        }
        await _placeIO.delete(place, names[i]);
      }
    } on Object {
      // An old copy that will not delete must not fail a good backup.
    }
  }

  /// Reads a backup back and opens the library inside it.
  Future<BackupInfo> verify(String path, {String? password}) async {
    final File file = File(path);
    if (!file.existsSync()) {
      throw BackupException('The backup file is missing: $path');
    }
    final Uint8List bytes = await file.readAsBytes();
    final _Checked check =
        await _inspect(bytes, path: path, password: password);
    return check.info;
  }

  /// What a file holds, in words, before anything is restored.
  Future<BackupPreview> preview(String path, {String? password}) async {
    final File file = File(path);
    if (!file.existsSync()) {
      return BackupPreview(
        path: path,
        fileName: p.basename(path),
        sizeBytes: 0,
        problem: 'That file is not there any more.',
      );
    }
    final Uint8List bytes = await file.readAsBytes();
    final bool encrypted = looksEncrypted(bytes);
    if (encrypted && (password == null || password.isEmpty)) {
      return BackupPreview(
        path: path,
        fileName: p.basename(path),
        sizeBytes: bytes.length,
        isEncrypted: true,
        problem: 'This backup is password protected. Type the password to '
            'see what it holds.',
      );
    }
    final _Checked check =
        await _inspect(bytes, path: path, password: password);
    return BackupPreview(
      path: path,
      fileName: p.basename(path),
      sizeBytes: bytes.length,
      createdAt: check.info.createdAt,
      appVersion: check.info.appVersion,
      schemaVersion: check.info.schemaVersion,
      workCount: check.info.workCount,
      isEncrypted: check.info.isEncrypted,
      isVerified: check.info.isVerified,
      problem: check.info.isVerified ? null : check.info.note,
    );
  }

  /// Restores a backup into a temporary folder, checks its counts and its
  /// integrity, reports the result, and deletes the temporary copy. The real
  /// library and its files are never opened for writing or changed.
  Future<TestRestoreResult> testRestore(
    String path, {
    String? password,
  }) async {
    TestRestoreResult result;
    try {
      final _Checked check = await _inspect(
        await File(path).readAsBytes(),
        path: path,
        password: password,
      );
      final Uint8List? bytes = check.sqliteBytes;
      if (!check.info.isVerified || bytes == null) {
        result = TestRestoreResult(
          ok: false,
          problem: check.info.note ??
              'This backup did not pass its check, so it cannot be tested.',
        );
        return result;
      }
      final Directory temp =
          await Directory.systemTemp.createTemp('fic_test_restore_');
      try {
        final String tempPath = p.join(temp.path, 'test.sqlite');
        await File(tempPath).writeAsBytes(bytes, flush: true);
        final Database probe = await _database.factory.openDatabase(
          tempPath,
          options: OpenDatabaseOptions(
            readOnly: true,
            singleInstance: false,
          ),
        );
        try {
          final List<Map<String, Object?>> integrityRows =
              await probe.rawQuery('PRAGMA integrity_check');
          final String integrity = integrityRows.isEmpty
              ? ''
              : '${integrityRows.first.values.first ?? ''}';
          Future<int> count(String table) async {
            final List<Map<String, Object?>> rows =
                await probe.rawQuery('SELECT COUNT(*) AS n FROM $table');
            return (rows.isEmpty ? null : rows.first['n']) as int? ?? 0;
          }

          final int works = await count('works');
          final int authors = await count('authors');
          final int tags = await count('tags');
          final int shelves = await count('shelves');
          final int settings = await count('settings');
          final bool ok = integrity.toLowerCase() == 'ok';
          result = TestRestoreResult(
            ok: ok,
            workCount: works,
            authorCount: authors,
            tagCount: tags,
            shelfCount: shelves,
            settingsCount: settings,
            integrity: integrity,
            problem: ok
                ? null
                : 'The library inside this backup did not pass its own check.',
          );
        } finally {
          await probe.close();
        }
      } on Object catch (error) {
        result = TestRestoreResult(
          ok: false,
          problem: describeProblem(error).whatHappened,
        );
      }
      bool deleted = false;
      try {
        await temp.delete(recursive: true);
        deleted = !temp.existsSync();
      } on Object {
        deleted = false;
      }
      return TestRestoreResult(
        ok: result.ok,
        workCount: result.workCount,
        authorCount: result.authorCount,
        tagCount: result.tagCount,
        shelfCount: result.shelfCount,
        settingsCount: result.settingsCount,
        integrity: result.integrity,
        problem: result.problem,
        tempDeleted: deleted,
      );
    } on Object catch (error) {
      return TestRestoreResult(
        ok: false,
        problem: describeProblem(error).whatHappened,
      );
    }
  }

  Future<_Checked> _inspect(
    Uint8List bytes, {
    required String path,
    String? password,
  }) async {
    final int size = bytes.length;
    final DateTime fallbackTime = _modifiedTime(path);
    final bool encrypted = looksEncrypted(bytes);
    BackupInfo fail(String note) => BackupInfo(
          path: path,
          createdAt: fallbackTime,
          sizeBytes: size,
          isVerified: false,
          note: note,
          isEncrypted: encrypted,
        );

    Uint8List archiveBytes = bytes;
    if (encrypted) {
      if (password == null || password.isEmpty) {
        return _Checked(
          info: fail('This backup is password protected. Type the password to '
              'open it.'),
        );
      }
      try {
        archiveBytes = await decryptFile(bytes: bytes, password: password);
      } on BackupPasswordWrong {
        return _Checked(
          info: fail('That password did not open this backup. Nothing was '
              'changed.'),
        );
      } on Object {
        return _Checked(
          info: fail('This backup could not be unlocked. The file may be '
              'damaged.'),
        );
      }
    }

    final Map<String, Object?> manifest;
    final Uint8List sqliteBytes;
    try {
      final Archive archive =
          ZipDecoder().decodeBytes(archiveBytes, verify: true);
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
    } on BackupException catch (error) {
      return _Checked(info: fail(error.message));
    } on Object {
      return _Checked(info: fail('The backup file is damaged.'));
    }

    if (manifest['format'] != _formatName) {
      return _Checked(info: fail('This is not a Fic Tracker backup.'));
    }
    final int formatVersion = (manifest['formatVersion'] as num?)?.toInt() ?? 0;
    if (formatVersion > _formatVersion) {
      return _Checked(
        info: fail('This backup was made by a newer Fic Tracker. Update the '
            'app first.'),
      );
    }
    final int schemaVersion = (manifest['schemaVersion'] as num?)?.toInt() ?? 0;
    if (schemaVersion > _database.schemaVersion) {
      return _Checked(
        info: fail('This backup holds a newer library than this app can read. '
            'Update Fic Tracker first.'),
      );
    }
    final String expectedHash = (manifest['databaseSha256'] as String?) ?? '';
    if (expectedHash.isEmpty || sha256Hex(sqliteBytes) != expectedHash) {
      return _Checked(
        info: fail('The library inside this backup is damaged.'),
      );
    }

    final DateTime createdAt =
        DateTime.tryParse((manifest['createdAt'] as String?) ?? '')
                ?.toLocal() ??
            fallbackTime;
    final int workCount = (manifest['workCount'] as num?)?.toInt() ?? 0;
    final String version = '${manifest['appVersion'] ?? ''}';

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
          return _Checked(
            info: fail('The library inside this backup did not pass its own '
                'check.'),
          );
        }
        final List<Map<String, Object?>> counted =
            await probe.rawQuery('SELECT COUNT(*) AS n FROM works');
        final int found = (counted.first['n'] as int?) ?? 0;
        if (workCount > 0 && found != workCount) {
          return _Checked(
            info: fail('The backup says $workCount fics but holds $found.'),
          );
        }
        return _Checked(
          info: BackupInfo(
            path: path,
            createdAt: createdAt,
            sizeBytes: size,
            isVerified: true,
            workCount: found,
            appVersion: version,
            schemaVersion: schemaVersion,
            isEncrypted: encrypted,
          ),
          sqliteBytes: sqliteBytes,
          manifest: manifest,
        );
      } finally {
        await probe.close();
      }
    } on Object {
      return _Checked(
        info: fail('The library inside this backup did not open.'),
      );
    } finally {
      await temp.delete(recursive: true);
    }
  }

  /// Restores a backup. The current library is saved first, so a failure puts
  /// it back and nothing is lost.
  Future<void> restore(String path, {String? password}) async {
    final _Checked check = await _inspect(await File(path).readAsBytes(),
        path: path, password: password);
    if (!check.info.isVerified || check.sqliteBytes == null) {
      throw BackupException(
        'This backup cannot be restored: ${check.info.note ?? 'it did not pass the check.'}',
      );
    }

    final BackupInfo safety = await createBackup(
      note: 'Automatic copy before restore',
      password: password,
    );
    final String dbPath = _database.filePath;
    // The new library is copied next to the live one first. Nothing is touched
    // until that copy is complete, so a failed copy cannot leave the app
    // without a library.
    final String staging = '$dbPath.restoring';
    await File(staging).writeAsBytes(check.sqliteBytes!, flush: true);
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
      await _putBack(safety.path, dbPath, password);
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
      await _putBack(safety.path, dbPath, password);
      await _database.open();
      throw const BackupException(
        'That backup could not be opened, so Fic Tracker put your library back '
        'the way it was. Nothing was lost.',
      );
    }
    await _logActivity(
      kind: ActivityKind.restore,
      action: 'restored a backup',
      summary: p.basename(path),
    );
  }

  /// One line in the device-only log. A log that cannot be written never
  /// stops a backup or a restore.
  Future<void> _logActivity({
    required ActivityKind kind,
    required String action,
    required String summary,
  }) async {
    try {
      await ActivityLog(rootFolder: p.dirname(_defaultFolder.path)).add(
        kind: kind,
        action: action,
        summary: summary,
      );
    } on Object {
      // The log is a convenience; the backup is the important part.
    }
  }

  /// Writes the library inside a backup file over the live library file.
  Future<void> _putBack(
      String backupPath, String dbPath, String? password) async {
    final _Checked check = await _inspect(
      await File(backupPath).readAsBytes(),
      path: backupPath,
      password: password,
    );
    final Uint8List? bytes = check.sqliteBytes;
    if (bytes == null) {
      throw const BackupException('The safety copy could not be read back.');
    }
    await File(dbPath).writeAsBytes(bytes, flush: true);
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

  /// The newest backup in the device folder, or null.
  Future<BackupInfo?> newestDeviceBackup() async {
    final List<BackupInfo> found = await listBackups();
    return found.isEmpty ? null : found.first;
  }

  /// Makes a backup when the schedule says one is due, to every place.
  /// Safe to call on start.
  Future<BackupRun?> runScheduledIfDue() async {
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
    final BackupRun run = await backUpEverywhere(note: 'Scheduled backup');
    await _settings.write(
      SettingsKeys.lastRestoreCheckAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    await _settings.writeBool(
        SettingsKeys.lastRestoreCheckOk, run.device.isVerified);
    return run;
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

  static DateTime _modifiedTime(String path) {
    try {
      return File(path).lastModifiedSync();
    } on Object {
      return DateTime.now();
    }
  }

  static String _plainError(Object error) {
    final String text = error.toString();
    if (text.startsWith('BackupException: ')) {
      return text.substring('BackupException: '.length);
    }
    return describeProblem(error).whatHappened;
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
