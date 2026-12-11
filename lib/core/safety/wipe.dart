/// Erasing what Fic Tracker keeps on this device.
///
/// It makes one backup first and keeps that backup. AO3 is never touched, and
/// no bookmark is deleted on AO3.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../backup/backup_service.dart';
import '../db/app_database.dart';

class WipeResult {
  const WipeResult({
    required this.backupPath,
    required this.removedFiles,
    required this.keptBackup,
  });

  final String backupPath;
  final int removedFiles;
  final bool keptBackup;
}

class WipeService {
  WipeService(
      {required this.database,
      required this.backups,
      required this.rootFolder});

  final AppDatabase database;
  final BackupService backups;
  final String rootFolder;

  /// Makes a backup, then removes the library, the downloads and the sync
  /// files. The new backup is kept so a mistake can be undone.
  Future<WipeResult> wipe() async {
    final BackupInfo info =
        await backups.createBackup(note: 'Kept when I erased this device');
    final Directory backupFolder = await backups.resolveFolder();
    int removed = 0;

    await database.close();

    final File db = File(database.filePath);
    if (db.existsSync()) {
      db.deleteSync();
      removed++;
    }

    final Directory root = Directory(rootFolder);
    if (root.existsSync()) {
      for (final FileSystemEntity entity in root.listSync(followLinks: false)) {
        if (p.equals(entity.path, p.dirname(database.filePath))) {
          continue;
        }
        if (p.equals(entity.path, backupFolder.path)) {
          continue;
        }
        if (entity.path.endsWith('.ficsync')) {
          entity.deleteSync();
          removed++;
        }
        final String name = p.basename(entity.path);
        if (entity is Directory &&
            (name == 'downloads' || name == 'sync-files' || name == 'sync')) {
          removed += entity.listSync(recursive: true).length;
          entity.deleteSync(recursive: true);
        }
      }
    }

    await database.open();
    return WipeResult(
      backupPath: info.path,
      removedFiles: removed,
      keptBackup: File(info.path).existsSync(),
    );
  }
}
