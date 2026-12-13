/// What the app changed, and when. It stays on this device.
///
/// The log is one file of lines in the profile's own folder, not a table in the
/// library. Two reasons:
/// - a backup or a sync file must never carry notes or my device history;
/// - a damaged line costs one entry, not the whole log.
///
/// An entry says what happened and, where it can, holds the old values so the
/// change can be undone. An action that cannot be undone says so in plain
/// words: an import, for example, has no single old state to put back.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../db/dao/work_dao.dart';

/// The kind of thing that happened.
enum ActivityKind {
  backup('Backup'),
  restore('Restore'),
  sync('Sync'),
  import('Import'),
  bulk('Bulk change'),
  tagEdit('Bookmark tag edit'),
  flag('Flag'),
  healthFix('Health check fix'),
  other('Change');

  const ActivityKind(this.label);

  final String label;

  static ActivityKind fromName(String name) =>
      ActivityKind.values
          .where((ActivityKind kind) => kind.name == name)
          .firstOrNull ??
      ActivityKind.other;
}

/// One line of the log.
class ActivityEntry {
  const ActivityEntry({
    required this.id,
    required this.at,
    required this.kind,
    required this.action,
    this.summary = '',
    this.undoable = false,
    this.undo,
    this.undone = false,
  });

  final String id;
  final DateTime at;
  final ActivityKind kind;

  /// What changed, in plain words, such as "set the reading status".
  final String action;

  /// A longer line for the screen. It can hold a fic title, so it is never put
  /// in a bug report.
  final String summary;

  final bool undoable;

  /// The old values, when [undoable]. A list of
  /// `{work_id, field, before}` maps.
  final Map<String, Object?>? undo;

  final bool undone;

  ActivityEntry copyWith({bool? undone}) => ActivityEntry(
        id: id,
        at: at,
        kind: kind,
        action: action,
        summary: summary,
        undoable: undoable,
        undo: undo,
        undone: undone ?? this.undone,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'at': at.toUtc().toIso8601String(),
        'kind': kind.name,
        'action': action,
        if (summary.isNotEmpty) 'summary': summary,
        'undoable': undoable,
        if (undo != null) 'undo': undo,
        if (undone) 'undone': true,
      };

  static ActivityEntry? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = '${value['id'] ?? ''}'.trim();
    final String action = '${value['action'] ?? ''}'.trim();
    if (id.isEmpty || action.isEmpty) {
      return null;
    }
    final DateTime at =
        DateTime.tryParse('${value['at'] ?? ''}')?.toLocal() ?? DateTime.now();
    return ActivityEntry(
      id: id,
      at: at,
      kind: ActivityKind.fromName('${value['kind'] ?? ''}'),
      action: action,
      summary: '${value['summary'] ?? ''}',
      undoable: value['undoable'] == true,
      undo: value['undo'] is Map<String, Object?>
          ? value['undo']! as Map<String, Object?>
          : null,
      undone: value['undone'] == true,
    );
  }
}

/// Fields the log may put back. Anything else is refused, so a damaged or
/// edited log cannot write to a column of its choice.
const Set<String> kUndoableWorkFields = <String>{
  'reading_status',
  'is_favorite',
  'tbr_priority',
  'personal_rating',
  'notes',
  'drop_reason',
  'current_chapter',
  'times_read',
  'date_started',
  'date_finished',
  'is_marked_for_later',
};

/// The log file for one profile.
class ActivityLog {
  ActivityLog({
    required this.rootFolder,
    this.fileName = 'activity-log.jsonl',
    this.keep = 2000,
  });

  final String rootFolder;
  final String fileName;

  /// The most entries kept. Older ones are dropped, so the file stays small.
  final int keep;

  String get filePath => p.join(rootFolder, fileName);

  /// Adds one entry and returns it.
  Future<ActivityEntry> add({
    required ActivityKind kind,
    required String action,
    String summary = '',
    Map<String, Object?>? undo,
  }) async {
    final DateTime now = DateTime.now();
    final ActivityEntry entry = ActivityEntry(
      id: '${now.microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}',
      at: now,
      kind: kind,
      action: action,
      summary: summary,
      undoable: undo != null,
      undo: undo,
    );
    await Directory(rootFolder).create(recursive: true);
    final File file = File(filePath);
    await file.writeAsString(
      '${jsonEncode(entry.toJson())}\n',
      mode: FileMode.append,
      flush: true,
    );
    await _trimIfNeeded(file);
    return entry;
  }

  /// Every entry, newest first. [search] looks in the action and the summary.
  Future<List<ActivityEntry>> list({
    String search = '',
    ActivityKind? kind,
  }) async {
    final List<ActivityEntry> all = await _readAll();
    final String needle = search.trim().toLowerCase();
    final List<ActivityEntry> found = <ActivityEntry>[
      for (final ActivityEntry entry in all)
        if ((kind == null || entry.kind == kind) &&
            (needle.isEmpty ||
                entry.action.toLowerCase().contains(needle) ||
                entry.summary.toLowerCase().contains(needle) ||
                entry.kind.label.toLowerCase().contains(needle)))
          entry,
    ];
    found.sort((ActivityEntry a, ActivityEntry b) => b.at.compareTo(a.at));
    return found;
  }

  /// The words for a bug report: time, kind and action. No titles, no notes,
  /// no folder paths.
  String reportText(List<ActivityEntry> entries) {
    final StringBuffer out = StringBuffer();
    out.writeln('Fic Tracker activity log (no titles or notes)');
    out.writeln('');
    for (final ActivityEntry entry in entries) {
      final String when = entry.at.toUtc().toIso8601String();
      final String undo = entry.undone
          ? 'undone'
          : entry.undoable
              ? 'can be undone'
              : 'cannot be undone';
      out.writeln('$when  ${entry.kind.label}: ${entry.action} ($undo)');
    }
    return out.toString();
  }

  Future<void> markUndone(String id) async {
    final List<ActivityEntry> all = await _readAll();
    bool changed = false;
    final List<ActivityEntry> next = <ActivityEntry>[
      for (final ActivityEntry entry in all)
        if (entry.id == id)
          () {
            changed = true;
            return entry.copyWith(undone: true);
          }()
        else
          entry,
    ];
    if (changed) {
      await _writeAll(next);
    }
  }

  /// Removes the whole log. Only this device is touched.
  Future<void> clear() async {
    final File file = File(filePath);
    if (file.existsSync()) {
      await file.delete();
    }
  }

  Future<List<ActivityEntry>> _readAll() async {
    final File file = File(filePath);
    if (!file.existsSync()) {
      return <ActivityEntry>[];
    }
    final List<ActivityEntry> entries = <ActivityEntry>[];
    try {
      for (final String line in await file.readAsLines()) {
        if (line.trim().isEmpty) {
          continue;
        }
        try {
          final ActivityEntry? entry = ActivityEntry.fromJson(jsonDecode(line));
          if (entry != null) {
            entries.add(entry);
          }
        } on FormatException {
          // One damaged line costs one entry.
        }
      }
    } on FileSystemException {
      return entries;
    }
    return entries;
  }

  Future<void> _writeAll(List<ActivityEntry> entries) async {
    final String text = entries.reversed
        .map((ActivityEntry entry) => jsonEncode(entry.toJson()))
        .join('\n');
    final File temp = File('$filePath.tmp');
    await temp.writeAsString(text, flush: true);
    await temp.rename(filePath);
  }

  Future<void> _trimIfNeeded(File file) async {
    try {
      final List<ActivityEntry> all = await _readAll();
      if (all.length <= keep) {
        return;
      }
      all.sort((ActivityEntry a, ActivityEntry b) => a.at.compareTo(b.at));
      await _writeAll(all.sublist(all.length - keep));
    } on Object {
      // A log that cannot be trimmed is still a log.
    }
  }
}

/// Puts back the old values held in one log entry.
class ActivityUndo {
  const ActivityUndo(this.works);

  final WorkDao works;

  /// True when the entry holds a change this app can put back.
  static bool canUndo(ActivityEntry entry) =>
      entry.undoable && entry.undo != null && !entry.undone;

  /// Applies the old values. Returns false when nothing could be put back.
  Future<bool> apply(ActivityEntry entry) async {
    final Object? raw = entry.undo?['fields'];
    if (raw is! List) {
      return false;
    }
    final Map<int, Map<String, Object?>> byWork = <int, Map<String, Object?>>{};
    for (final Object? item in raw) {
      if (item is! Map) {
        continue;
      }
      final int? workId = (item['work_id'] as num?)?.toInt();
      final String? field = item['field'] as String?;
      if (workId == null ||
          field == null ||
          !kUndoableWorkFields.contains(field)) {
        continue;
      }
      byWork.putIfAbsent(workId, () => <String, Object?>{})[field] =
          item['before'];
    }
    if (byWork.isEmpty) {
      return false;
    }
    for (final MapEntry<int, Map<String, Object?>> change in byWork.entries) {
      await works.updateFields(change.key, change.value);
    }
    return true;
  }
}
