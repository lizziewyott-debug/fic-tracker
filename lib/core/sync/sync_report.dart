/// What one sync changed on each fic, and the import health for its bookmarks.
///
/// The history is one line of JSON in the settings table, so a backup or a
/// sync file keeps it. No AO3 user name is stored in a report or a diagnostic
/// page.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/dao/settings_dao.dart';
import 'sync_models.dart';

enum SyncChangeType {
  newFic('New fic'),
  newChapter('New chapter'),
  wordCount('Word count'),
  tags('Tags'),
  summary('Summary'),
  hiddenOrDeleted('Hidden or deleted');

  const SyncChangeType(this.label);
  final String label;
}

class SyncFicChange {
  const SyncFicChange({
    this.workId,
    this.ao3Id,
    required this.title,
    required this.types,
    required this.details,
  });

  final int? workId;
  final String? ao3Id;
  final String title;
  final Set<SyncChangeType> types;
  final List<String> details;

  SyncFicChange merged(SyncFicChange other) {
    return SyncFicChange(
      workId: workId ?? other.workId,
      ao3Id: ao3Id ?? other.ao3Id,
      title: title.isEmpty ? other.title : title,
      types: <SyncChangeType>{...types, ...other.types},
      details: <String>[...details, ...other.details],
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        if (workId != null) 'workId': workId,
        if (ao3Id != null && ao3Id!.isNotEmpty) 'ao3Id': ao3Id,
        'title': title,
        'types': <String>[for (final SyncChangeType t in types) t.name],
        'details': details,
      };

  static SyncFicChange? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final List<SyncChangeType> types = <SyncChangeType>[];
    final Object? rawTypes = raw['types'];
    if (rawTypes is List) {
      for (final Object? item in rawTypes) {
        for (final SyncChangeType type in SyncChangeType.values) {
          if (type.name == item) {
            types.add(type);
          }
        }
      }
    }
    return SyncFicChange(
      workId: raw['workId'] is num ? (raw['workId'] as num).toInt() : null,
      ao3Id: raw['ao3Id'] as String?,
      title: (raw['title'] as String?) ?? '',
      types: types.toSet(),
      details: <String>[
        if (raw['details'] is List)
          for (final Object? item in raw['details']! as List)
            if (item is String) item,
      ],
    );
  }
}

class SyncHealthPage {
  const SyncHealthPage({
    required this.page,
    required this.found,
    required this.withTags,
    this.unreadable = false,
    this.note,
  });

  final int page;
  final int found;
  final int withTags;
  final bool unreadable;
  final String? note;

  Map<String, Object?> toJson() => <String, Object?>{
        'page': page,
        'found': found,
        'withTags': withTags,
        'unreadable': unreadable,
        if (note != null) 'note': note,
      };

  static SyncHealthPage fromJson(Object? raw) {
    final Map<Object?, Object?> map =
        raw is Map ? raw : const <Object?, Object?>{};
    return SyncHealthPage(
      page: map['page'] is num ? (map['page']! as num).toInt() : 0,
      found: map['found'] is num ? (map['found']! as num).toInt() : 0,
      withTags: map['withTags'] is num ? (map['withTags']! as num).toInt() : 0,
      unreadable: map['unreadable'] == true,
      note: map['note'] as String?,
    );
  }
}

class SyncHealthReport {
  const SyncHealthReport({
    this.pages = const <SyncHealthPage>[],
    this.ao3Count,
    this.totalFound = 0,
    this.totalWithTags = 0,
    this.unreadablePages = 0,
    this.unreadableWorkPages = 0,
    this.problems = const <String>[],
    this.wholeList = false,
    this.positionText,
  });

  final List<SyncHealthPage> pages;
  final int? ao3Count;
  final int totalFound;
  final int totalWithTags;
  final int unreadablePages;
  final int unreadableWorkPages;
  final List<String> problems;

  /// True when the whole bookmark list was read, so AO3's count is comparable.
  final bool wholeList;

  /// Where a page-limited import is now, in plain words. No AO3 name.
  final String? positionText;

  bool get countMismatch =>
      wholeList && ao3Count != null && totalFound > 0 && totalFound != ao3Count;

  bool get hasAnything =>
      pages.isNotEmpty ||
      totalFound > 0 ||
      ao3Count != null ||
      unreadablePages > 0 ||
      unreadableWorkPages > 0 ||
      problems.isNotEmpty ||
      (positionText != null && positionText!.trim().isNotEmpty);

  Map<String, Object?> toJson() => <String, Object?>{
        'pages': <Map<String, Object?>>[
          for (final SyncHealthPage page in pages) page.toJson(),
        ],
        if (ao3Count != null) 'ao3Count': ao3Count,
        'totalFound': totalFound,
        'totalWithTags': totalWithTags,
        'unreadablePages': unreadablePages,
        'unreadableWorkPages': unreadableWorkPages,
        'problems': problems,
        'wholeList': wholeList,
        if (positionText != null && positionText!.trim().isNotEmpty)
          'positionText': positionText,
      };

  static SyncHealthReport fromJson(Object? raw) {
    final Map<Object?, Object?> map =
        raw is Map ? raw : const <Object?, Object?>{};
    return SyncHealthReport(
      pages: <SyncHealthPage>[
        if (map['pages'] is List)
          for (final Object? item in map['pages']! as List)
            SyncHealthPage.fromJson(item),
      ],
      ao3Count:
          map['ao3Count'] is num ? (map['ao3Count']! as num).toInt() : null,
      totalFound:
          map['totalFound'] is num ? (map['totalFound']! as num).toInt() : 0,
      totalWithTags: map['totalWithTags'] is num
          ? (map['totalWithTags']! as num).toInt()
          : 0,
      unreadablePages: map['unreadablePages'] is num
          ? (map['unreadablePages']! as num).toInt()
          : 0,
      unreadableWorkPages: map['unreadableWorkPages'] is num
          ? (map['unreadableWorkPages']! as num).toInt()
          : 0,
      problems: <String>[
        if (map['problems'] is List)
          for (final Object? item in map['problems']! as List)
            if (item is String) item,
      ],
      wholeList: map['wholeList'] == true,
      positionText: map['positionText'] as String?,
    );
  }

  /// A plain text page for my device. It never includes my AO3 name.
  String toDiagnosticText() {
    final StringBuffer out = StringBuffer()
      ..writeln('Fic Tracker import health report')
      ..writeln('This file leaves out your AO3 user name.')
      ..writeln('Bookmark pages read: ${pages.length}')
      ..writeln('Bookmarks found: $totalFound')
      ..writeln('AO3 bookmark count: ${ao3Count ?? 'not shown'}')
      ..writeln('Bookmark tags found: $totalWithTags')
      ..writeln('Pages the app could not read: $unreadablePages')
      ..writeln('Fic pages the app could not read: $unreadableWorkPages');
    if (positionText != null && positionText!.trim().isNotEmpty) {
      out.writeln('Import position: $positionText');
    }
    if (countMismatch) {
      out.writeln('The count AO3 showed does not match the bookmarks found.');
    }
    for (final SyncHealthPage page in pages) {
      out.writeln('Page ${page.page}: ${page.found} found, '
          '${page.withTags} with bookmark tags'
          '${page.unreadable ? ' (not readable)' : ''}'
          '${page.note == null ? '' : ' - ${page.note}'}');
    }
    for (final String problem in problems) {
      out.writeln('Problem: $problem');
    }
    return out.toString();
  }
}

class SyncReport {
  const SyncReport({
    required this.kind,
    required this.startedAt,
    required this.finishedAt,
    this.worksSeen = 0,
    this.worksNew = 0,
    this.worksChanged = 0,
    this.worksFlagged = 0,
    this.worksSkipped = 0,
    this.pagesRead = 0,
    this.changes = const <SyncFicChange>[],
    this.health = const SyncHealthReport(),
    this.state = 'done',
  });

  final SyncKind kind;
  final DateTime startedAt;
  final DateTime finishedAt;
  final int worksSeen;
  final int worksNew;
  final int worksChanged;
  final int worksFlagged;
  final int worksSkipped;
  final int pagesRead;
  final List<SyncFicChange> changes;
  final SyncHealthReport health;
  final String state;

  List<SyncFicChange> changesOf(Set<SyncChangeType> types) {
    if (types.isEmpty) {
      return changes;
    }
    return changes
        .where((SyncFicChange change) => change.types.any(types.contains))
        .toList(growable: false);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'kind': kind.name,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'finishedAt': finishedAt.toUtc().toIso8601String(),
        'worksSeen': worksSeen,
        'worksNew': worksNew,
        'worksChanged': worksChanged,
        'worksFlagged': worksFlagged,
        'worksSkipped': worksSkipped,
        'pagesRead': pagesRead,
        'state': state,
        'changes': <Map<String, Object?>>[
          for (final SyncFicChange change in changes) change.toJson(),
        ],
        'health': health.toJson(),
      };

  static SyncReport? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value)?.toLocal() : null;
    SyncKind kind = SyncKind.routine;
    for (final SyncKind k in SyncKind.values) {
      if (k.name == raw['kind']) {
        kind = k;
      }
    }
    final DateTime? started = date(raw['startedAt']);
    if (started == null) {
      return null;
    }
    return SyncReport(
      kind: kind,
      startedAt: started,
      finishedAt: date(raw['finishedAt']) ?? started,
      worksSeen: (raw['worksSeen'] as num?)?.toInt() ?? 0,
      worksNew: (raw['worksNew'] as num?)?.toInt() ?? 0,
      worksChanged: (raw['worksChanged'] as num?)?.toInt() ?? 0,
      worksFlagged: (raw['worksFlagged'] as num?)?.toInt() ?? 0,
      worksSkipped: (raw['worksSkipped'] as num?)?.toInt() ?? 0,
      pagesRead: (raw['pagesRead'] as num?)?.toInt() ?? 0,
      state: (raw['state'] as String?) ?? 'done',
      changes: <SyncFicChange>[
        if (raw['changes'] is List)
          for (final Object? item in raw['changes']! as List)
            if (SyncFicChange.fromJson(item) != null)
              SyncFicChange.fromJson(item)!,
      ],
      health: SyncHealthReport.fromJson(raw['health']),
    );
  }
}

/// Keeps the last sync reports, newest first.
class SyncReportStore {
  SyncReportStore(this._settings);

  final SettingsDao _settings;

  static const String key = 'sync.reportHistory';
  static const int maxReports = 20;
  static const int maxFicChanges = 500;

  Future<List<SyncReport>> load() async {
    try {
      final String? raw = await _settings.read(key);
      if (raw == null || raw.trim().isEmpty) {
        return const <SyncReport>[];
      }
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const <SyncReport>[];
      }
      return <SyncReport>[
        for (final Object? item in decoded)
          if (SyncReport.fromJson(item) != null) SyncReport.fromJson(item)!,
      ];
    } on Object {
      return const <SyncReport>[];
    }
  }

  Future<SyncReport?> latest() async {
    final List<SyncReport> reports = await load();
    return reports.isEmpty ? null : reports.first;
  }

  Future<void> add(SyncReport report) async {
    final List<SyncReport> old = await load();
    final List<SyncReport> next = <SyncReport>[
      report,
      ...old,
    ].take(maxReports).toList(growable: false);
    await _settings.write(
        key,
        jsonEncode(<Map<String, Object?>>[
          for (final SyncReport item in next) item.toJson(),
        ]));
  }

  Future<void> clear() => _settings.remove(key);

  /// Saves [report] as a text file on this device, with no AO3 name.
  Future<String> saveDiagnosticPage(
    SyncReport report, {
    Directory? folder,
  }) async {
    final Directory dir = folder ??
        Directory(p.join(Directory.systemTemp.path, 'fic_tracker_diagnostics'));
    await dir.create(recursive: true);
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final String stamp = '${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final File file = File(p.join(dir.path, 'import-health-$stamp.txt'));
    await file.writeAsString(report.health.toDiagnosticText());
    return file.path;
  }
}

/// Makes a report from the counters and changes of one run.
SyncReport buildSyncReport({
  required SyncKind kind,
  required DateTime startedAt,
  required DateTime finishedAt,
  required int worksSeen,
  required int worksNew,
  required int worksChanged,
  required int worksFlagged,
  required int pagesRead,
  required List<SyncFicChange> changes,
  required SyncHealthReport health,
  required String state,
  int worksSkipped = 0,
}) {
  return SyncReport(
    kind: kind,
    startedAt: startedAt,
    finishedAt: finishedAt,
    worksSeen: worksSeen,
    worksNew: worksNew,
    worksChanged: worksChanged,
    worksFlagged: worksFlagged,
    worksSkipped: worksSkipped,
    pagesRead: pagesRead,
    changes:
        changes.take(SyncReportStore.maxFicChanges).toList(growable: false),
    health: health,
    state: state,
  );
}
