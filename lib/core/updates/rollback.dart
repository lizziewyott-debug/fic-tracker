/// Rolling back to the version before an update.
///
/// Before a new version is installed, the app makes a backup and records the
/// version it came from. Rolling back restores that backup, because an older
/// app cannot read a library changed by a newer one.
///
/// Windows can download and start the earlier installer. Android cannot
/// install an older app over a newer one, so the screen gives the exact manual
/// steps and keeps the backup file safe.
library;

import 'dart:convert';
import 'dart:io';

import '../backup/backup_service.dart';
import '../db/dao/settings_dao.dart';
import '../i18n/strings.dart';
import 'update_service.dart';

/// The settings key with the last update and the backup made before it.
const String kLastInstallKey = 'updates.lastInstall';

/// What the app recorded before it started the last update.
class InstallRecord {
  const InstallRecord({
    required this.fromVersion,
    required this.toVersion,
    required this.backupPath,
    required this.at,
  });

  final String fromVersion;
  final String toVersion;
  final String backupPath;
  final DateTime at;

  Map<String, Object?> toJson() => <String, Object?>{
        'fromVersion': fromVersion,
        'toVersion': toVersion,
        'backupPath': backupPath,
        'at': at.toUtc().toIso8601String(),
      };

  static InstallRecord? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String from = '${value['fromVersion'] ?? ''}'.trim();
    final String to = '${value['toVersion'] ?? ''}'.trim();
    final String path = '${value['backupPath'] ?? ''}'.trim();
    final DateTime? at = DateTime.tryParse('${value['at'] ?? ''}');
    if (from.isEmpty || to.isEmpty || path.isEmpty || at == null) {
      return null;
    }
    return InstallRecord(
      fromVersion: from,
      toVersion: to,
      backupPath: path,
      at: at.toLocal(),
    );
  }
}

class RollbackException implements Exception {
  const RollbackException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads and writes the last update record. It stays on this device.
class RollbackStore {
  RollbackStore(this._settings);

  final SettingsDao _settings;

  Future<InstallRecord?> lastInstall() async {
    final String? text;
    try {
      text = await _settings.read(kLastInstallKey);
    } on Object {
      return null;
    }
    if (text == null || text.trim().isEmpty) {
      return null;
    }
    try {
      return InstallRecord.fromJson(jsonDecode(text));
    } on Object {
      return null;
    }
  }

  Future<void> saveLastInstall(InstallRecord record) =>
      _settings.write(kLastInstallKey, jsonEncode(record.toJson()));

  Future<void> clear() async {
    try {
      await _settings.write(kLastInstallKey, '');
    } on Object {
      // A record that cannot be cleared is harmless.
    }
  }
}

/// The record for the version that is running now, or null when there is no
/// update to roll back from.
Future<InstallRecord?> rollbackForCurrentVersion(
  SettingsDao settings,
  String currentVersion,
) async {
  final InstallRecord? record = await RollbackStore(settings).lastInstall();
  if (record == null) {
    return null;
  }
  if (_clean(record.toVersion) != _clean(currentVersion)) {
    return null;
  }
  if (!File(record.backupPath).existsSync()) {
    return null;
  }
  return record;
}

String _clean(String version) {
  final String text = version.trim();
  final int plus = text.indexOf('+');
  return (plus < 0 ? text : text.substring(0, plus)).trim();
}

/// True when this device can install the earlier version from inside the app.
bool get rollbackInAppPossible => Platform.isWindows;

/// True when Android needs a manual uninstall and reinstall.
bool get rollbackNeedsManualReinstall => Platform.isAndroid;

/// What one rollback run did.
class RollbackResult {
  const RollbackResult({
    required this.previousVersion,
    required this.restoredBackupPath,
    required this.safetyBackupPath,
    required this.startedInstaller,
  });

  final String previousVersion;
  final String restoredBackupPath;
  final String safetyBackupPath;
  final bool startedInstaller;
}

/// Does the safe part of a rollback on Windows.
///
/// The steps are:
/// 1. download the earlier Windows installer and check it;
/// 2. make one backup of the current library;
/// 3. restore the backup made before the update;
/// 4. start the earlier installer.
class RollbackService {
  RollbackService({
    required this.backups,
    required this.settings,
    required this.updates,
    required this.downloadFolder,
    this.startInstaller,
    this.canInstallHere,
  });

  final BackupService backups;
  final SettingsDao settings;
  final UpdateService updates;
  final Directory downloadFolder;

  /// Opens the downloaded installer. Tests pass their own and never start a
  /// real program.
  final Future<void> Function(File file)? startInstaller;

  /// Lets a test act as Windows without starting a real installer.
  final bool? canInstallHere;

  Future<RollbackResult> rollBack() async {
    final InstallRecord? record =
        await rollbackForCurrentVersion(settings, updates.currentVersion);
    if (record == null) {
      throw RollbackException(tr('rollback.error.no_record'));
    }
    if (!(canInstallHere ?? Platform.isWindows)) {
      throw RollbackException(tr('rollback.error.not_on_this_device'));
    }
    final AppRelease? release;
    try {
      release = await updates.releaseForVersion(record.fromVersion);
    } on UpdateException catch (error) {
      throw RollbackException(error.message);
    }
    final ReleaseFile? file = release?.windows;
    if (file == null) {
      throw RollbackException(tr('rollback.error.no_installer'));
    }

    final File installer;
    try {
      installer = await updates.download(file, folder: downloadFolder);
    } on UpdateException catch (error) {
      throw RollbackException(error.message);
    }

    // Keep the current library too, then restore the backup from before the
    // update. Older versions cannot open a library changed by a newer one.
    final BackupInfo safety = await backups.createBackup(
      note: tr('rollback.backup_safety_note'),
    );
    await backups.restore(record.backupPath);

    final Future<void> Function(File file) opener =
        startInstaller ?? _startWindowsInstaller;
    await opener(installer);
    return RollbackResult(
      previousVersion: record.fromVersion,
      restoredBackupPath: record.backupPath,
      safetyBackupPath: safety.path,
      startedInstaller: true,
    );
  }

  Future<void> _startWindowsInstaller(File file) async {
    await Process.start(
      file.path,
      <String>['/SILENT', '/RESTARTAPPLICATIONS'],
      mode: ProcessStartMode.detached,
    );
  }
}
