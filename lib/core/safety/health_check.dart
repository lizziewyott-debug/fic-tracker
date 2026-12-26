/// A self-test I can run at any time. It reads first. A fix runs only when I
/// press its button and read the preview.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../ao3/fetch/request_gate.dart';
import '../backup/backup_locations.dart';
import '../backup/backup_service.dart';
import '../db/app_database.dart';
import '../db/dao/work_dao.dart';
import '../db/schema.dart';
import '../errors/plain_problem.dart';

enum CheckState { pass, warn, fail }

/// What a Fix button will do. Each one is a small, named change, so the screen
/// can explain it before it runs.
enum HealthFixKind {
  backUpNow,
  removeBackupLocation,
  clearBadLink,
  mergeOddTags,
}

/// One fix, with the words to show before it runs.
class HealthFix {
  const HealthFix({
    required this.kind,
    required this.label,
    required this.preview,
    this.data = const <String, Object?>{},
  });

  final HealthFixKind kind;

  /// The button, such as "Remove this place".
  final String label;

  /// Plain words about what will change, and what will not.
  final String preview;

  final Map<String, Object?> data;
}

class HealthLine {
  const HealthLine(
    this.title,
    this.state,
    this.detail, {
    this.advice = '',
    this.fix,
  });

  final String title;
  final CheckState state;
  final String detail;
  final String advice;

  /// A safe change that answers this line. Null when the app must not change
  /// anything on its own.
  final HealthFix? fix;

  bool get ok => state != CheckState.fail;
}

class HealthReport {
  const HealthReport(this.lines);

  final List<HealthLine> lines;

  int get failures => lines.where((HealthLine l) => !l.ok).length;

  int get warnings =>
      lines.where((HealthLine l) => l.state == CheckState.warn).length;

  bool get allGood => failures == 0;
}

/// The result of one fix.
class HealthFixResult {
  const HealthFixResult({required this.changed, required this.message});

  final bool changed;
  final String message;
}

/// Runs every check and never throws: a failed check is a line in the report.
class HealthCheck {
  HealthCheck({required this.database, required this.backups});

  final AppDatabase database;
  final BackupService backups;

  Future<HealthReport> run() async {
    final List<HealthLine> lines = <HealthLine>[
      await _databaseFile(),
      await _open(),
      await _version(),
      await _foreignKeys(),
      await _integrity(),
      await _backupFolder(),
      ...await _backupPlaces(),
      _queueGap(),
      ...await _downloads(),
      await _lastSync(),
      await _emptyTitles(),
      await _badLinks(),
      await _oddTags(),
      await _diskSpace(),
    ];
    return HealthReport(lines);
  }

  Future<HealthLine> _databaseFile() async {
    final File file = File(database.filePath);
    if (!file.existsSync()) {
      return const HealthLine(
        'Library file',
        CheckState.fail,
        'No library file was found.',
        advice: 'Close Fic Tracker and open it again. If the message stays, '
            'restore a backup.',
      );
    }
    final int bytes = file.lengthSync();
    return HealthLine('Library file', CheckState.pass,
        'Found, ${(bytes / 1024).round()} KB.');
  }

  Future<HealthLine> _open() async {
    try {
      database.db;
      return const HealthLine(
          'Library opens', CheckState.pass, 'The library is open.');
    } on Object catch (error) {
      return HealthLine('Library opens', CheckState.fail, plainReason(error),
          advice: 'Close Fic Tracker and open it again.');
    }
  }

  Future<HealthLine> _version() async {
    try {
      final List<Map<String, Object?>> rows =
          await database.db.rawQuery('PRAGMA user_version');
      final int found = (rows.first.values.first as num? ?? 0).toInt();
      if (found == kSchemaVersion) {
        return HealthLine(
            'Library version', CheckState.pass, 'Version $found, as expected.');
      }
      return HealthLine('Library version', CheckState.warn,
          'Found $found, expected $kSchemaVersion.',
          advice: 'Open Fic Tracker again so it can finish the update.');
    } on Object catch (error) {
      return HealthLine('Library version', CheckState.fail, plainReason(error));
    }
  }

  Future<HealthLine> _foreignKeys() async {
    try {
      final List<Map<String, Object?>> rows =
          await database.db.rawQuery('PRAGMA foreign_keys');
      final bool on = (rows.first.values.first as num? ?? 0).toInt() == 1;
      return HealthLine(
          'Links between tables',
          on ? CheckState.pass : CheckState.warn,
          on ? 'Switched on.' : 'Switched off.',
          advice: on ? '' : 'Open Fic Tracker again to switch them on.');
    } on Object catch (error) {
      return HealthLine(
          'Links between tables', CheckState.fail, plainReason(error));
    }
  }

  Future<HealthLine> _integrity() async {
    try {
      final List<Map<String, Object?>> rows =
          await database.db.rawQuery('PRAGMA quick_check');
      final String answer = rows.first.values.first?.toString() ?? '';
      if (answer.toLowerCase() == 'ok') {
        return const HealthLine(
            'Library contents', CheckState.pass, 'No damage found.');
      }
      return HealthLine('Library contents', CheckState.fail, answer,
          advice: 'Restore your newest backup from Settings, then Backups.');
    } on Object catch (error) {
      return HealthLine(
          'Library contents', CheckState.fail, plainReason(error));
    }
  }

  Future<HealthLine> _backupFolder() async {
    try {
      final Directory folder = await backups.resolveFolder();
      final List<BackupInfo> found = await backups.listBackups();
      if (found.isEmpty) {
        return HealthLine('Backups', CheckState.warn,
            'The folder is ${folder.path} but it holds no backup yet.',
            advice: 'Press "Back up now" in Settings.',
            fix: const HealthFix(
              kind: HealthFixKind.backUpNow,
              label: 'Back up now',
              preview: 'Makes one backup in the app folder and checks it. '
                  'Nothing is sent anywhere.',
            ));
      }
      final DateTime newest = found.first.createdAt;
      final int days = DateTime.now().difference(newest).inDays;
      final bool old = days > 14;
      return HealthLine(
        'Backups',
        old ? CheckState.warn : CheckState.pass,
        '${found.length} backup(s) in ${folder.path}. The newest is $days day(s) old.',
        advice: old ? 'Make a new backup.' : '',
        fix: old
            ? const HealthFix(
                kind: HealthFixKind.backUpNow,
                label: 'Back up now',
                preview: 'Makes one new backup and checks it. Older backups '
                    'stay until the new one is confirmed.',
              )
            : null,
      );
    } on Object catch (error) {
      return HealthLine('Backups', CheckState.fail, plainReason(error),
          advice: 'Choose a backup folder in Settings.');
    }
  }

  /// One line for every place I chose, apart from the device.
  Future<List<HealthLine>> _backupPlaces() async {
    final List<HealthLine> lines = <HealthLine>[];
    List<BackupLocation> places;
    try {
      places = await backups.places();
    } on Object catch (error) {
      return <HealthLine>[
        HealthLine('Backup places', CheckState.warn, plainReason(error),
            advice: 'Open Settings, then Backups, and look at the places.'),
      ];
    }
    for (final BackupLocation place in places) {
      if (place.isDevice) {
        continue;
      }
      final String title = 'Backup place: ${place.name}';
      if (!place.enabled) {
        lines.add(HealthLine(title, CheckState.pass, 'Turned off.'));
        continue;
      }
      if (place.kind == BackupPlace.folder) {
        final String? path = place.path;
        if (path == null || path.isEmpty || !Directory(path).existsSync()) {
          lines.add(HealthLine(
            title,
            CheckState.fail,
            'The folder is missing or cannot be reached.',
            advice: 'Choose the folder again, or remove this place.',
            fix: HealthFix(
              kind: HealthFixKind.removeBackupLocation,
              label: 'Remove this place',
              preview: 'Removes "${place.name}" from the backup list. No '
                  'backup file is deleted, and the app folder copy keeps '
                  'working.',
              data: <String, Object?>{'id': place.id},
            ),
          ));
          continue;
        }
      }
      if (place.failures >= 3) {
        lines.add(HealthLine(
          title,
          CheckState.fail,
          'The last ${place.failures} backups did not reach this place. '
          '${place.lastError ?? ''}',
          advice: 'Check that the folder or app is available, then try again.',
          fix: HealthFix(
            kind: HealthFixKind.backUpNow,
            label: 'Try again now',
            preview: 'Saves a new checked backup to every turned-on place. '
                'Older backups are kept until the new one is confirmed.',
            data: <String, Object?>{'id': place.id},
          ),
        ));
        continue;
      }
      final DateTime? last = place.lastSuccessAt;
      if (last == null) {
        lines.add(HealthLine(
          title,
          CheckState.warn,
          'No backup has reached this place yet.',
          advice: 'Press "Back up now" in Settings.',
          fix: const HealthFix(
            kind: HealthFixKind.backUpNow,
            label: 'Back up now',
            preview: 'Saves a new checked backup to every turned-on place.',
          ),
        ));
        continue;
      }
      final int days = DateTime.now().difference(last).inDays;
      lines.add(HealthLine(
        title,
        days > 14 ? CheckState.warn : CheckState.pass,
        'Last backup here: $days day(s) ago.',
        advice: days > 14 ? 'Make a new backup.' : '',
        fix: days > 14
            ? const HealthFix(
                kind: HealthFixKind.backUpNow,
                label: 'Back up now',
                preview: 'Saves a new checked backup to every turned-on place.',
              )
            : null,
      ));
    }
    return lines;
  }

  HealthLine _queueGap() {
    final int seconds = RequestGate.kMinimumGap.inSeconds;
    if (seconds >= 5) {
      return HealthLine('AO3 requests', CheckState.pass,
          'One request at a time, $seconds seconds apart.');
    }
    return HealthLine('AO3 requests', CheckState.fail,
        'The gap is $seconds seconds, below AO3 rules.',
        advice: 'Report this as a bug before you sync again.');
  }

  /// The downloads folder, and the saved files themselves.
  Future<List<HealthLine>> _downloads() async {
    final List<HealthLine> lines = <HealthLine>[];
    final Directory folder =
        Directory(p.join(p.dirname(database.filePath), 'downloads'));
    if (!folder.existsSync()) {
      lines.add(const HealthLine('Downloads folder', CheckState.pass,
          'Not made yet. It is made when you download a story.'));
    } else {
      try {
        final int count =
            folder.listSync(recursive: true).whereType<File>().length;
        lines.add(HealthLine(
            'Downloads folder', CheckState.pass, 'Readable, $count file(s).'));
      } on Object catch (error) {
        lines.add(HealthLine(
            'Downloads folder', CheckState.warn, plainReason(error),
            advice: 'Choose a new downloads folder in Settings.'));
      }
    }

    try {
      final List<Map<String, Object?>> rows = await database.db.rawQuery(
        'SELECT file_path FROM downloads '
        'WHERE is_current = 1 AND file_path IS NOT NULL',
      );
      int missing = 0;
      for (final Map<String, Object?> row in rows) {
        final String? path = row['file_path'] as String?;
        if (path == null || path.isEmpty) {
          continue;
        }
        if (!File(path).existsSync()) {
          missing++;
        }
      }
      if (missing > 0) {
        lines.add(HealthLine(
          'Saved story files',
          CheckState.warn,
          '$missing saved file(s) are not where the library last saw them. '
              'They may have been moved or deleted.',
          advice: 'Open Downloads and download those fics again. The app does '
              'not delete a file by itself.',
        ));
      } else {
        lines.add(const HealthLine('Saved story files', CheckState.pass,
            'Every saved file is where the library expects it.'));
      }
    } on Object catch (error) {
      lines.add(
          HealthLine('Saved story files', CheckState.warn, plainReason(error)));
    }
    return lines;
  }

  Future<HealthLine> _lastSync() async {
    try {
      final List<Map<String, Object?>> rows = await database.db.query(
        'sync_runs',
        orderBy: 'started_at DESC',
        limit: 1,
      );
      if (rows.isEmpty) {
        return const HealthLine(
            'Last sync', CheckState.pass, 'No sync has run yet.');
      }
      final Map<String, Object?> run = rows.first;
      final String state = (run['state'] as String?) ?? '';
      final String? error = run['error'] as String?;
      if (state == 'done' && (error == null || error.isEmpty)) {
        return const HealthLine(
            'Last sync', CheckState.pass, 'The last sync finished.');
      }
      return HealthLine(
        'Last sync',
        CheckState.warn,
        'The last sync did not finish: ${error ?? state}.',
        advice: 'Sync again when AO3 is reachable. Nothing else changed.',
      );
    } on Object catch (error) {
      return HealthLine('Last sync', CheckState.warn, plainReason(error));
    }
  }

  Future<HealthLine> _emptyTitles() async {
    try {
      final List<Map<String, Object?>> rows = await database.db.rawQuery(
        "SELECT COUNT(*) AS n FROM works WHERE TRIM(title) = ''",
      );
      final int count = (rows.first['n'] as int?) ?? 0;
      if (count == 0) {
        return const HealthLine(
            'Fic titles', CheckState.pass, 'Every fic has a title.');
      }
      return HealthLine(
        'Fic titles',
        CheckState.warn,
        '$count fic(s) have no title.',
        advice: 'Open a fic and add its title. The app does not invent one.',
      );
    } on Object catch (error) {
      return HealthLine('Fic titles', CheckState.warn, plainReason(error));
    }
  }

  Future<HealthLine> _badLinks() async {
    try {
      final List<Map<String, Object?>> rows = await database.db.rawQuery(
        'SELECT id, ao3_id, work_url FROM works '
        'WHERE work_url IS NOT NULL AND TRIM(work_url) <> \'\' '
        'AND work_url NOT LIKE \'https://archiveofourown.org/%\' '
        'AND is_external = 0',
      );
      if (rows.isEmpty) {
        return const HealthLine(
            'Fic links', CheckState.pass, 'Every AO3 link looks right.');
      }
      return HealthLine(
        'Fic links',
        CheckState.warn,
        '${rows.length} fic(s) have a link that is not an AO3 address.',
        advice: 'Fix the link from the saved AO3 number, where there is one.',
        fix: HealthFix(
          kind: HealthFixKind.clearBadLink,
          label: 'Fix links',
          preview: 'Rebuilds the link from the saved AO3 number. A fic with '
              'no number loses only the broken link. Bookmarks, notes and '
              'saved files do not change.',
          data: <String, Object?>{'count': rows.length},
        ),
      );
    } on Object catch (error) {
      return HealthLine('Fic links', CheckState.warn, plainReason(error));
    }
  }

  Future<HealthLine> _oddTags() async {
    try {
      final List<Map<String, Object?>> rows =
          await database.db.query('tags', columns: <String>['id', 'name']);
      int odd = 0;
      for (final Map<String, Object?> row in rows) {
        final String name = (row['name'] as String?) ?? '';
        if (name != name.trim() || RegExp(r'\s{2,}').hasMatch(name)) {
          odd++;
        }
      }
      if (odd == 0) {
        return const HealthLine(
            'Tag names', CheckState.pass, 'No odd spaces in tag names.');
      }
      return HealthLine(
        'Tag names',
        CheckState.warn,
        '$odd tag(s) have a space at the end or two spaces in the middle.',
        advice: 'Tidy the names. The tags on AO3 do not change.',
        fix: const HealthFix(
          kind: HealthFixKind.mergeOddTags,
          label: 'Tidy tag names',
          preview: 'Removes extra spaces from these tag names and joins two '
              'tags that become the same. Fics keep every tag and no AO3 '
              'change is made.',
        ),
      );
    } on Object catch (error) {
      return HealthLine('Tag names', CheckState.warn, plainReason(error));
    }
  }

  Future<HealthLine> _diskSpace() async {
    try {
      final Directory folder = Directory(p.dirname(database.filePath));
      final int bytes = _freeBytes(folder);
      if (bytes <= 0) {
        return const HealthLine('Space left on the disk', CheckState.warn,
            'The free space could not be read.');
      }
      final int mb = bytes ~/ (1024 * 1024);
      return HealthLine('Space left on the disk',
          mb < 200 ? CheckState.warn : CheckState.pass, '$mb MB free.',
          advice: mb < 200 ? 'Free some space before you download.' : '');
    } on Object catch (error) {
      return HealthLine(
          'Space left on the disk', CheckState.warn, plainReason(error));
    }
  }
}

/// Runs the fixes that are offered by a [HealthLine].
///
/// Every fix is small and named. None deletes a bookmark, a note or a saved
/// file.
class HealthFixer {
  HealthFixer({
    required this.database,
    required this.backups,
    required this.works,
  });

  final AppDatabase database;
  final BackupService backups;
  final WorkDao works;

  Future<HealthFixResult> apply(HealthFix fix) async {
    switch (fix.kind) {
      case HealthFixKind.backUpNow:
        final BackupRun run = await backups.backUpEverywhere();
        if (!run.device.isVerified) {
          return HealthFixResult(
            changed: false,
            message: 'The backup did not pass its check: '
                '${run.device.note ?? 'unknown problem'}.',
          );
        }
        final int failed = run.failed.length;
        return HealthFixResult(
          changed: true,
          message: failed == 0
              ? 'Backup made and checked in every place.'
              : 'Backup made and checked on this device. $failed place(s) '
                  'could not be reached; the app will try again.',
        );
      case HealthFixKind.removeBackupLocation:
        final String? id = fix.data['id'] as String?;
        if (id == null) {
          return const HealthFixResult(
              changed: false, message: 'That place is already gone.');
        }
        await backups.locations.remove(id);
        return const HealthFixResult(
          changed: true,
          message: 'The place was removed from the list. No backup file was '
              'deleted.',
        );
      case HealthFixKind.clearBadLink:
        final int count = await _fixLinks();
        return HealthFixResult(
          changed: count > 0,
          message: count == 0
              ? 'No link needed a change.'
              : 'Fixed $count link(s). Nothing on AO3 changed.',
        );
      case HealthFixKind.mergeOddTags:
        final int count = await _tidyTags();
        return HealthFixResult(
          changed: count > 0,
          message: count == 0
              ? 'No tag name needed a change.'
              : 'Tidied $count tag name(s). Nothing on AO3 changed.',
        );
    }
  }

  Future<int> _fixLinks() async {
    final List<Map<String, Object?>> rows = await database.db.rawQuery(
      'SELECT id, ao3_id, work_url FROM works '
      'WHERE work_url IS NOT NULL AND TRIM(work_url) <> \'\' '
      'AND work_url NOT LIKE \'https://archiveofourown.org/%\' '
      'AND is_external = 0',
    );
    int changed = 0;
    await database.db.transaction((Transaction txn) async {
      for (final Map<String, Object?> row in rows) {
        final int id = row['id']! as int;
        final String? ao3Id = row['ao3_id'] as String?;
        final Object? link = ao3Id == null || ao3Id.trim().isEmpty
            ? null
            : 'https://archiveofourown.org/works/${ao3Id.trim()}';
        await txn.update(
          'works',
          <String, Object?>{
            'work_url': link,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
        changed++;
      }
    });
    return changed;
  }

  /// Trims tag names and joins tags that become the same. The tag with the most
  /// fics keeps its row, so no fic loses a tag.
  Future<int> _tidyTags() async {
    final List<Map<String, Object?>> tags = await database.db.query(
      'tags',
      columns: <String>['id', 'name', 'kind'],
    );
    final List<Map<String, Object?>> rows = <Map<String, Object?>>[
      for (final Map<String, Object?> tag in tags)
        if (_cleanName('${tag['name']}') != '${tag['name']}') tag,
    ];
    if (rows.isEmpty) {
      return 0;
    }
    int changed = 0;
    await database.db.transaction((Transaction txn) async {
      for (final Map<String, Object?> tag in rows) {
        final int id = tag['id']! as int;
        final String kind = '${tag['kind']}';
        final String cleaned = _cleanName('${tag['name']}');
        final List<Map<String, Object?>> same = await txn.query(
          'tags',
          columns: <String>['id'],
          where: 'name = ? AND kind = ? AND id <> ?',
          whereArgs: <Object?>[cleaned, kind, id],
          limit: 1,
        );
        if (same.isEmpty) {
          await txn.update(
            'tags',
            <String, Object?>{'name': cleaned},
            where: 'id = ?',
            whereArgs: <Object?>[id],
          );
          changed++;
          continue;
        }
        final int keepId = same.first['id']! as int;
        final List<Map<String, Object?>> links = await txn.query(
          'work_tags',
          columns: <String>['work_id'],
          where: 'tag_id = ?',
          whereArgs: <Object?>[id],
        );
        for (final Map<String, Object?> link in links) {
          await txn.rawInsert(
            'INSERT OR IGNORE INTO work_tags(work_id, tag_id, position) '
            'VALUES(?, ?, 0)',
            <Object?>[link['work_id'], keepId],
          );
        }
        await txn
            .delete('work_tags', where: 'tag_id = ?', whereArgs: <Object?>[id]);
        await txn.delete('tags', where: 'id = ?', whereArgs: <Object?>[id]);
        changed++;
      }
    });
    return changed;
  }

  static String _cleanName(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// Free bytes on the disk that holds [folder]. 0 when the system will not say.
int _freeBytes(Directory folder) {
  try {
    final ProcessResult result = Process.runSync(
      Platform.isWindows ? 'wmic' : 'df',
      Platform.isWindows
          ? <String>['logicaldisk', 'get', 'freespace']
          : <String>['-k', folder.path],
    );
    final String out = result.stdout.toString();
    if (Platform.isWindows) {
      final List<int> numbers = <int>[
        for (final String word in out.split(RegExp(r'\s+')))
          if (int.tryParse(word) != null) int.parse(word),
      ];
      return numbers.isEmpty ? 0 : numbers.first;
    }
    for (final String line in out.split('\n')) {
      final List<String> parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length >= 4 && int.tryParse(parts.last) != null) {
        return int.parse(parts.last) * 1024;
      }
    }
  } on Object {
    return 0;
  }
  return 0;
}
