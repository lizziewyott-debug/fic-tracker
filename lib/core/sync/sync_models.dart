/// Small value types for AO3 import and sync.
///
/// Nothing here talks to AO3 or to the database; the service does that. Keeping
/// the types apart makes the rules easy to test.
library;

import 'dart:convert';

/// What a sync was asked to do.
enum SyncKind {
  importAll('Import all bookmarks'),
  bookmarksOnly('Import bookmarks only'),
  routine('Sync'),
  full('Full sync'),
  history('Import history'),
  authorCheck('Check followed authors');

  const SyncKind(this.label);

  final String label;

  static SyncKind fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    return SyncKind.values.firstWhere(
      (SyncKind k) => k.name == text,
      orElse: () => SyncKind.routine,
    );
  }
}

/// The part of a sync that is running now.
enum SyncPhase {
  idle,
  readingList,
  readingWorks,
  history,
  authors,
  finished,
  failed,
}

/// How far the running sync has got.
class SyncProgress {
  const SyncProgress({
    required this.phase,
    this.done = 0,
    this.total = 0,
    this.message = '',
    this.canPause = true,
  });

  final SyncPhase phase;
  final int done;
  final int total;
  final String message;
  final bool canPause;

  double get fraction {
    if (total <= 0) {
      return 0;
    }
    return (done / total).clamp(0.0, 1.0);
  }

  SyncProgress copyWith({
    SyncPhase? phase,
    int? done,
    int? total,
    String? message,
    bool? canPause,
  }) {
    return SyncProgress(
      phase: phase ?? this.phase,
      done: done ?? this.done,
      total: total ?? this.total,
      message: message ?? this.message,
      canPause: canPause ?? this.canPause,
    );
  }

  @override
  String toString() => 'SyncProgress($phase $done/$total $message)';
}

/// What one sync did.
class SyncOutcome {
  const SyncOutcome({
    required this.kind,
    this.needsSignIn = false,
    this.stopped = false,
    this.paused = false,
    this.error,
    this.message,
    this.worksSeen = 0,
    this.worksNew = 0,
    this.worksChanged = 0,
    this.worksFlagged = 0,
    this.worksSkipped = 0,
    this.bookmarksWithTags = 0,
    this.noticesMade = 0,
    this.pagesRead = 0,
    this.untaggedWorkIds = const <int>[],
    this.startedAt,
    this.finishedAt,
  });

  final SyncKind kind;

  /// True when AO3 asked for a sign-in, so the sync stopped.
  final bool needsSignIn;

  /// True when I stopped it.
  final bool stopped;

  /// True when it was paused when it ended.
  final bool paused;

  final String? error;

  /// A plain message for the user, for example "History is turned off".
  final String? message;

  final int worksSeen;
  final int worksNew;
  final int worksChanged;
  final int worksFlagged;
  final int worksSkipped;

  /// Bookmarks read in this run that have at least one bookmark tag.
  final int bookmarksWithTags;
  final int noticesMade;
  final int pagesRead;

  /// Fics that still need my status choice. A run fills this with the
  /// untagged fics it read. The choice offered to me can also include Pending
  /// fics already in the library.
  final List<int> untaggedWorkIds;
  final DateTime? startedAt;
  final DateTime? finishedAt;

  bool get isSuccess => error == null && !needsSignIn && !stopped && !paused;

  /// A short line for Settings and notices.
  String get summary {
    if (needsSignIn) {
      return 'AO3 asked for a sign-in. Please sign in again.';
    }
    if (error != null) {
      return 'The sync stopped: $error';
    }
    if (stopped) {
      return 'Stopped. Everything read so far was kept.';
    }
    if (paused) {
      return 'Paused. Press Resume to continue.';
    }
    if (message != null) {
      return message!;
    }
    final List<String> parts = <String>[
      if (worksNew > 0) '$worksNew new',
      if (worksChanged > 0) '$worksChanged changed',
      if (worksFlagged > 0) '$worksFlagged hidden or deleted',
      if (noticesMade > 0) '$noticesMade notice${noticesMade == 1 ? '' : 's'}',
      if (worksSeen > 0 &&
          (kind == SyncKind.importAll ||
              kind == SyncKind.bookmarksOnly ||
              kind == SyncKind.routine ||
              kind == SyncKind.full))
        '$worksSeen bookmarks read, $bookmarksWithTags with bookmark tags',
    ];
    if (parts.isEmpty) {
      return 'Up to date. Nothing new.';
    }
    return 'Done: ${parts.join(', ')}.';
  }
}

/// One line of the sync log.
class SyncRunRecord {
  const SyncRunRecord({
    this.id,
    required this.kind,
    required this.startedAt,
    this.finishedAt,
    this.pagesRead = 0,
    this.worksSeen = 0,
    this.worksNew = 0,
    this.worksChanged = 0,
    this.worksFlagged = 0,
    this.worksSkipped = 0,
    this.noticesMade = 0,
    this.state = 'running',
    this.error,
  });

  final int? id;
  final SyncKind kind;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final int pagesRead;
  final int worksSeen;
  final int worksNew;
  final int worksChanged;
  final int worksFlagged;
  final int worksSkipped;
  final int noticesMade;

  /// "running", "done", "stopped", "paused" or "failed".
  final String state;
  final String? error;

  static DateTime? _date(Object? value) {
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    }
    return null;
  }

  static SyncRunRecord fromMap(Map<String, Object?> map) {
    return SyncRunRecord(
      id: map['id'] as int?,
      kind: SyncKind.fromDb(map['kind']),
      startedAt: _date(map['started_at']) ?? DateTime.now(),
      finishedAt: _date(map['finished_at']),
      pagesRead: (map['pages_read'] as int?) ?? 0,
      worksSeen: (map['works_seen'] as int?) ?? 0,
      worksNew: (map['works_new'] as int?) ?? 0,
      worksChanged: (map['works_changed'] as int?) ?? 0,
      worksFlagged: (map['works_flagged'] as int?) ?? 0,
      worksSkipped: (map['works_skipped'] as int?) ?? 0,
      noticesMade: (map['notices_made'] as int?) ?? 0,
      state: (map['state'] as String?) ?? 'running',
      error: map['error'] as String?,
    );
  }
}

/// Why a notice was made.
enum NoticeKind {
  newChapter('New chapter'),
  newWorkByAuthor('New work by an author you follow'),
  workHidden('Work hidden on AO3'),
  workDeleted('Work deleted on AO3'),
  chapterEdited('A chapter you read was edited'),
  chapterRemoved('A chapter you read was removed');

  const NoticeKind(this.label);

  final String label;

  static NoticeKind fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    return NoticeKind.values.firstWhere(
      (NoticeKind k) => k.name == text,
      orElse: () => NoticeKind.newChapter,
    );
  }
}

/// A message about something that changed on AO3.
class Notice {
  const Notice({
    this.id,
    required this.kind,
    required this.title,
    this.workId,
    this.authorName,
    this.detail,
    this.createdAt,
    this.isRead = false,
  });

  final int? id;
  final NoticeKind kind;
  final int? workId;
  final String? authorName;
  final String title;
  final String? detail;
  final DateTime? createdAt;
  final bool isRead;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'kind': kind.name,
      'work_id': workId,
      'author_name': authorName,
      'title': title,
      'detail': detail,
      'created_at':
          (createdAt ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
      'is_read': isRead ? 1 : 0,
    };
  }

  static Notice fromMap(Map<String, Object?> map) {
    final Object? created = map['created_at'];
    return Notice(
      id: map['id'] as int?,
      kind: NoticeKind.fromDb(map['kind']),
      workId: map['work_id'] as int?,
      authorName: map['author_name'] as String?,
      title: (map['title'] as String?) ?? '',
      detail: map['detail'] as String?,
      createdAt: created is int
          ? DateTime.fromMillisecondsSinceEpoch(created, isUtc: true).toLocal()
          : null,
      isRead: map['is_read'] == 1,
    );
  }
}

/// How sync behaves. Saved in the settings table, so a backup keeps it.
class SyncSettings {
  const SyncSettings({
    this.everyHours = 24,
    this.syncOnOpen = true,
    this.wifiOnly = false,
    this.background = true,
    this.notices = true,
    this.importHistory = false,
    this.importMarkedForLater = false,
    this.checkFollowedAuthors = false,
    this.weeklyFull = true,
    this.pagesPerImport = 0,
  });

  /// 0 turns automatic sync off.
  final int everyHours;
  final bool syncOnOpen;

  /// Only sync on Wi-Fi. Checked before an automatic sync starts.
  final bool wifiOnly;

  /// Run the timer that starts automatic syncs while the app is open.
  final bool background;
  final bool notices;
  final bool importHistory;
  final bool importMarkedForLater;
  final bool checkFollowedAuthors;

  /// Run a full check once a week, even when routine syncs are light.
  final bool weeklyFull;

  /// Bookmark pages read in one import run. Zero means All.
  final int pagesPerImport;

  SyncSettings copyWith({
    int? everyHours,
    bool? syncOnOpen,
    bool? wifiOnly,
    bool? background,
    bool? notices,
    bool? importHistory,
    bool? importMarkedForLater,
    bool? checkFollowedAuthors,
    bool? weeklyFull,
    int? pagesPerImport,
  }) {
    return SyncSettings(
      everyHours: everyHours ?? this.everyHours,
      syncOnOpen: syncOnOpen ?? this.syncOnOpen,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      background: background ?? this.background,
      notices: notices ?? this.notices,
      importHistory: importHistory ?? this.importHistory,
      importMarkedForLater: importMarkedForLater ?? this.importMarkedForLater,
      checkFollowedAuthors: checkFollowedAuthors ?? this.checkFollowedAuthors,
      weeklyFull: weeklyFull ?? this.weeklyFull,
      pagesPerImport: pagesPerImport ?? this.pagesPerImport,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'everyHours': everyHours,
      'syncOnOpen': syncOnOpen,
      'wifiOnly': wifiOnly,
      'background': background,
      'notices': notices,
      'importHistory': importHistory,
      'importMarkedForLater': importMarkedForLater,
      'checkFollowedAuthors': checkFollowedAuthors,
      'weeklyFull': weeklyFull,
      'pagesPerImport': pagesPerImport,
    };
  }

  static SyncSettings fromMap(Map<String, Object?>? map) {
    if (map == null) {
      return const SyncSettings();
    }
    int hours = const SyncSettings().everyHours;
    final Object? storedHours = map['everyHours'];
    if (storedHours is int) {
      hours = storedHours;
    }
    bool flag(String key, bool fallback) {
      final Object? value = map[key];
      return value is bool ? value : fallback;
    }

    const SyncSettings defaults = SyncSettings();
    int pagesPerImport = defaults.pagesPerImport;
    final Object? storedPages = map['pagesPerImport'];
    if (storedPages is int && storedPages >= 0) {
      pagesPerImport = storedPages;
    }
    return SyncSettings(
      everyHours: hours,
      syncOnOpen: flag('syncOnOpen', defaults.syncOnOpen),
      wifiOnly: flag('wifiOnly', defaults.wifiOnly),
      background: flag('background', defaults.background),
      notices: flag('notices', defaults.notices),
      importHistory: flag('importHistory', defaults.importHistory),
      importMarkedForLater:
          flag('importMarkedForLater', defaults.importMarkedForLater),
      checkFollowedAuthors:
          flag('checkFollowedAuthors', defaults.checkFollowedAuthors),
      weeklyFull: flag('weeklyFull', defaults.weeklyFull),
      pagesPerImport: pagesPerImport,
    );
  }

  /// One line of text for the settings table.
  String encode() => jsonEncode(toMap());

  static SyncSettings decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const SyncSettings();
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return fromMap(decoded);
      }
    } on FormatException {
      // A broken setting is not worth an error: use the defaults.
    }
    return const SyncSettings();
  }
}
