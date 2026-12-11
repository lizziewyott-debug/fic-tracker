/// A self-test I can run at any time. It only reads.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../ao3/fetch/request_gate.dart';
import '../backup/backup_service.dart';
import '../db/app_database.dart';
import '../db/schema.dart';

enum CheckState { pass, warn, fail }

class HealthLine {
  const HealthLine(this.title, this.state, this.detail, {this.advice = ''});

  final String title;
  final CheckState state;
  final String detail;
  final String advice;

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
      _queueGap(),
      await _downloads(),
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
      return HealthLine('Library opens', CheckState.fail, '$error',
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
      return HealthLine('Library version', CheckState.fail, '$error');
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
      return HealthLine('Links between tables', CheckState.fail, '$error');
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
      return HealthLine('Library contents', CheckState.fail, '$error');
    }
  }

  Future<HealthLine> _backupFolder() async {
    try {
      final Directory folder = await backups.resolveFolder();
      final List<BackupInfo> found = await backups.listBackups();
      if (found.isEmpty) {
        return HealthLine('Backups', CheckState.warn,
            'The folder is ${folder.path} but it holds no backup yet.',
            advice: 'Press "Back up now" in Settings.');
      }
      return HealthLine('Backups', CheckState.pass,
          '${found.length} backup(s) in ${folder.path}.');
    } on Object catch (error) {
      return HealthLine('Backups', CheckState.fail, '$error',
          advice: 'Choose a backup folder in Settings.');
    }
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

  Future<HealthLine> _downloads() async {
    final Directory folder =
        Directory(p.join(p.dirname(database.filePath), 'downloads'));
    if (!folder.existsSync()) {
      return const HealthLine('Downloads folder', CheckState.pass,
          'Not made yet. It is made when you download a story.');
    }
    try {
      final int count =
          folder.listSync(recursive: true).whereType<File>().length;
      return HealthLine(
          'Downloads folder', CheckState.pass, 'Readable, $count file(s).');
    } on Object catch (error) {
      return HealthLine('Downloads folder', CheckState.warn, '$error',
          advice: 'Choose a new downloads folder in Settings.');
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
      return HealthLine('Space left on the disk', CheckState.warn, '$error');
    }
  }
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
