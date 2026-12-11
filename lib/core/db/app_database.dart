/// Opens the SQLite library.
///
/// Safety rule from MASTER_PROMPT.md: back up before any database change, and
/// restore automatically if a change fails. This file does both:
/// - before a version step runs, the database file is copied to a safety folder;
/// - if a step throws, the copy goes back and the app carries on with the old
///   library plus a message for the user.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
// The mobile factory and the desktop factory live in different packages. The
// prefix keeps the Android one exact: the app must not fall back to an
// uninitialised desktop factory on a phone.
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'schema.dart';

/// A database version step failed and the earlier copy was put back.
class DatabaseMigrationFailure implements Exception {
  const DatabaseMigrationFailure(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'DatabaseMigrationFailure: $message';
}

/// The file was made by a newer Fic Tracker build.
class NewerDatabaseVersion implements Exception {
  const NewerDatabaseVersion(this.found, this.expected);

  final int found;
  final int expected;

  @override
  String toString() =>
      'This library was made by a newer Fic Tracker (database version $found, '
      'this build reads version $expected). Update Fic Tracker to open it.';
}

class AppDatabase {
  AppDatabase({
    required this.filePath,
    DatabaseFactory? factory,
    this.schemaVersion = kSchemaVersion,
    this.migrationSteps = kMigrationSteps,
  }) : _factory = factory;

  /// Full path of the .sqlite file.
  final String filePath;

  final DatabaseFactory? _factory;
  final int schemaVersion;
  final List<MigrationStep> migrationSteps;

  Database? _db;

  /// Set when the last open had to put back an earlier copy.
  String? lastRestoreNote;

  bool get isOpen => _db?.isOpen ?? false;

  Database get db {
    final Database? database = _db;
    if (database == null || !database.isOpen) {
      throw StateError('The library database is not open. Call open() first.');
    }
    return database;
  }

  DatabaseFactory get factory => _factory ?? defaultFactory();

  static bool get isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  /// sqflite on Android and iOS, sqlite3 through FFI on desktop.
  static DatabaseFactory defaultFactory() {
    if (isDesktop) {
      sqfliteFfiInit();
      return databaseFactoryFfi;
    }
    return sqflite.databaseFactory;
  }

  Future<Database> open() async {
    final File file = File(filePath);
    await file.parent.create(recursive: true);

    final int current = file.existsSync() ? await _readVersion() : 0;
    if (current > schemaVersion) {
      throw NewerDatabaseVersion(current, schemaVersion);
    }

    final bool needsSteps =
        file.existsSync() && current > 0 && current < schemaVersion;
    final String? safetyCopy = needsSteps ? await _copyAside(current) : null;

    try {
      final Database database = await _openWithVersion(schemaVersion);
      _db = database;
      lastRestoreNote = null;
      return database;
    } catch (error) {
      if (safetyCopy == null) {
        rethrow;
      }
      await _closeQuietly();
      await File(safetyCopy).copy(filePath);
      // Open the restored file at the version it already has: no steps run.
      final Database restored = await _openWithVersion(null);
      _db = restored;
      lastRestoreNote =
          'The library update did not finish, so Fic Tracker put back your '
          'earlier copy. Your data is safe. Nothing was changed on AO3.';
      throw DatabaseMigrationFailure(lastRestoreNote!, error);
    }
  }

  Future<void> close() async {
    await _closeQuietly();
    _db = null;
  }

  Future<void> _closeQuietly() async {
    final Database? database = _db;
    _db = null;
    if (database != null && database.isOpen) {
      try {
        await database.close();
      } on Object {
        // Closing a broken handle is not an error worth reporting.
      }
    }
  }

  Future<int> _readVersion() async {
    final Database probe = await factory.openDatabase(
      filePath,
      options: OpenDatabaseOptions(readOnly: false, singleInstance: false),
    );
    try {
      final List<Map<String, Object?>> rows =
          await probe.rawQuery('PRAGMA user_version');
      final Object? value = rows.isEmpty ? null : rows.first.values.first;
      return value is int ? value : 0;
    } finally {
      await probe.close();
    }
  }

  Future<Database> _openWithVersion(int? version) {
    // sqflite rejects onCreate/onUpgrade when no version is given. A null
    // version means "open the restored file exactly as it is, run no steps".
    final bool withSteps = version != null;
    return factory.openDatabase(
      filePath,
      options: OpenDatabaseOptions(
        version: version,
        singleInstance: true,
        onConfigure: (Database database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: !withSteps
            ? null
            : (Database database, int newVersion) async {
                for (final String sql in kCreateStatements) {
                  await database.execute(sql);
                }
                await database.insert('schema_migrations', <String, Object?>{
                  'version': 1,
                  'applied_at': DateTime.now().millisecondsSinceEpoch,
                });
                // A brand new file holds no data, so the later version steps run on
                // it too. One list of changes serves both new and old libraries.
                final List<MigrationStep> steps = migrationSteps
                    .where((MigrationStep s) =>
                        s.version > 1 && s.version <= newVersion)
                    .toList()
                  ..sort((MigrationStep a, MigrationStep b) =>
                      a.version.compareTo(b.version));
                for (final MigrationStep step in steps) {
                  for (final String sql in step.statements) {
                    await database.execute(sql);
                  }
                  await database.insert('schema_migrations', <String, Object?>{
                    'version': step.version,
                    'applied_at': DateTime.now().millisecondsSinceEpoch,
                  });
                }
              },
        onUpgrade: !withSteps
            ? null
            : (Database database, int from, int to) async {
                final List<MigrationStep> steps = migrationSteps
                    .where((MigrationStep s) =>
                        s.version > from && s.version <= to)
                    .toList()
                  ..sort((MigrationStep a, MigrationStep b) =>
                      a.version.compareTo(b.version));
                for (final MigrationStep step in steps) {
                  for (final String sql in step.statements) {
                    await database.execute(sql);
                  }
                  await database.insert('schema_migrations', <String, Object?>{
                    'version': step.version,
                    'applied_at': DateTime.now().millisecondsSinceEpoch,
                  });
                }
              },
        onDowngrade: !withSteps
            ? null
            : (Database database, int from, int to) async {
                // Never delete data to fix a version mismatch.
                throw NewerDatabaseVersion(from, to);
              },
      ),
    );
  }

  /// Copies the database file into a safety folder and returns the copy path.
  Future<String> _copyAside(int fromVersion) async {
    final Directory safety =
        Directory(p.join(p.dirname(filePath), 'migration-safety'));
    await safety.create(recursive: true);
    final String stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('.', '-');
    final String target =
        p.join(safety.path, 'before-v${fromVersion + 1}-$stamp.sqlite');
    await File(filePath).copy(target);
    // The write-ahead log holds changes that are not in the main file yet.
    for (final String suffix in <String>['-wal', '-shm']) {
      final File extra = File('$filePath$suffix');
      if (extra.existsSync()) {
        await extra.copy('$target$suffix');
      }
    }
    return target;
  }
}
