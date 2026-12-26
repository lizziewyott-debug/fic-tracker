/// One read of the library for the Home page.
///
/// Home shows a placeholder for each widget while this loads, so the page
/// opens at once even with 10,000 fics. Everything here comes from saved data:
/// no AO3 request is made and it all works offline.
library;

import '../../app.dart';
import '../ao3/fetch/ao3_source_status.dart';
import '../backup/backup_locations.dart';
import '../db/dao/settings_dao.dart';
import '../downloads/download_models.dart';
import '../ficsync/sync_service.dart' show SyncKeys;
import '../library/bulk_actions.dart';
import '../library/bulk_edit.dart';
import '../library/last_bulk_undo.dart';
import '../looking/reading_calendar.dart';
import '../looking/reread_store.dart';
import '../looking/streaks.dart';
import '../main_screens/dashboard_stats.dart';
import '../main_screens/goals.dart';
import '../main_screens/removed_and_days.dart' as removed;
import '../models/enums.dart';
import '../models/work.dart';
import '../org/org_store.dart';
import '../reading/reading_plan.dart';
import '../reading/up_next_store.dart';
import '../safety/block_filter.dart';
import '../safety/health_check.dart';
import '../settings/json_map_store.dart';
import '../shell/shell_state.dart';
import '../sync/import_page_math.dart';
import '../sync/page_import_position.dart';
import '../sync/sync_models.dart';
import '../sync/sync_service.dart' show SyncService;
import '../tags/canonical_tag.dart';
import '../tags/tag_edit_store.dart';
import '../tags/tag_group_store.dart';
import '../tags/tag_merge_store.dart';
import 'home_insights.dart';

/// One kind of thing in Needs attention.
enum AttentionKind {
  newChapters,
  hiddenOrDeleted,
  pendingTagEdits,
  failedDownloads,
  healthProblems,
  overdueBackup,
  signInRenew,
  continueImport,
}

class AttentionItem {
  const AttentionItem(this.kind, this.count, {this.extra = 0, this.label});

  final AttentionKind kind;
  final int count;

  /// Optional second number, for example health warnings.
  final int extra;

  /// A ready-made label, for example "Continue import (10 pages)".
  final String? label;
}

class BackupPlaceStatus {
  const BackupPlaceStatus({
    required this.name,
    required this.isDevice,
    this.lastSuccessAt,
    this.error,
    this.needsAttention = false,
    this.enabled = true,
  });

  final String name;
  final bool isDevice;
  final DateTime? lastSuccessAt;
  final String? error;
  final bool needsAttention;
  final bool enabled;
}

/// The state of sync, backups, sync files and updates, for Sync status.
class HomeSyncStatus {
  const HomeSyncStatus({
    required this.available,
    required this.signedIn,
    required this.lastRun,
    required this.lastOutcome,
    required this.needsCheck,
    required this.blocked,
    required this.blockedReason,
    required this.backupFrequency,
    required this.lastBackupAt,
    required this.backupPlaces,
    required this.exportAt,
    required this.importAt,
    required this.updateVersion,
    required this.unreadNotices,
  });

  final bool available;
  final bool signedIn;
  final SyncRunRecord? lastRun;
  final dynamic lastOutcome;
  final bool needsCheck;
  final bool blocked;
  final String? blockedReason;

  final BackupFrequency backupFrequency;
  final DateTime? lastBackupAt;
  final List<BackupPlaceStatus> backupPlaces;

  final DateTime? exportAt;
  final DateTime? importAt;

  /// The newer version waiting, or null.
  final String? updateVersion;

  final int unreadNotices;

  bool get needsSignIn =>
      lastOutcome?.needsSignIn == true ||
      (lastRun?.state == 'failed' &&
          (lastRun?.error ?? '').toLowerCase().contains('sign'));
}

/// Goals, streaks and custom reading plans.
class HomeGoals {
  const HomeGoals({
    required this.progress,
    required this.streak,
    required this.plansTotal,
    required this.plansBehind,
  });

  final GoalProgress progress;
  final StreakInfo streak;
  final int plansTotal;
  final int plansBehind;
}

/// This week and the small reading heatmap.
class HomeWeek {
  const HomeWeek({
    required this.summary,
    required this.heatStart,
    required this.heat,
  });

  final WeekSummary summary;
  final DateTime heatStart;

  /// 84 days, oldest first, ending today. Each number is how many fics I
  /// read that day.
  final List<int> heat;

  int get heatMax =>
      heat.fold<int>(0, (int best, int n) => n > best ? n : best);
}

class HomeLibraryGlance {
  const HomeLibraryGlance({
    required this.total,
    required this.byStatus,
    required this.wips,
    required this.finishedStatus,
    required this.downloaded,
    required this.notDownloaded,
    required this.deleted,
    required this.hidden,
    required this.storageBytes,
  });

  final int total;
  final Map<ReadingStatus, int> byStatus;
  final int wips;
  final int finishedStatus;
  final int downloaded;
  final int notDownloaded;
  final int deleted;
  final int hidden;
  final int storageBytes;
}

class HomeShelf {
  const HomeShelf({
    required this.shelf,
    required this.count,
    required this.works,
    required this.pinned,
  });

  final Shelf shelf;

  /// All fics on the shelf, including ones beyond the preview.
  final int count;

  /// A few fics to show on Home.
  final List<Work> works;
  final bool pinned;
}

/// Everything Home needs, in one object.
class HomeSnapshot {
  HomeSnapshot({
    required this.loadedAt,
    required this.today,
    required this.year,
    required this.allWorks,
    required this.works,
  });

  final DateTime loadedAt;
  final DateTime today;
  final int year;

  /// Every work in the library, hidden ones included.
  final List<Work> allWorks;

  /// Works Home may show: not hidden, not blocked and not deleted on AO3.
  final List<Work> works;

  late BlockFilter blockFilter;
  late bool spoilersOn;
  late Set<String> blockedTags;
  late Set<String> blockedBookmarkTags;
  late Set<String> blockedAuthors;
  late Map<String, CanonicalTag> canonical;
  late List<TagGroup> tagGroups;
  late Map<String, String> characterMerges;

  late List<Work> continueReading;
  late List<Work> upNext;
  late List<AttentionItem> attention;
  late HomeSyncStatus syncStatus;
  late HomeGoals goals;
  late HomeWeek week;
  late HomeLibraryGlance glance;
  late List<DueUpdate> updatesThisWeek;
  late List<Work> recentUpdates;
  late List<Work> recentlyAdded;
  late List<Work> recentlyRead;
  late List<Work> recentlyChanged;
  late TasteSnapshot taste;
  late ContentMix contentMix;
  late List<Work> tbr;
  late List<Work> tbrHighlights;
  late List<removed.DayMemory> onThisDay;
  late List<BulkHistoryEntry> recentBulk;
  late List<HomeShelf> shelves;
  late List<Work> oldestUnread;
  late List<Work> favoritesNoDownload;
  late List<Work> recentlyFinished;
  late List<Work> rereadFavorites;
  late List<CollectionProgress> collections;
  late List<SeriesProgress> series;
  late HealthReport? healthReport;

  /// True while my own bookmark import has pages (or a top check) left.
  bool importPending = false;
  String? importContinueLabel;

  /// The Undo for the newest bulk action in this session, when there is one.
  BulkUndo? get bulkUndo => LastBulkUndo.current;

  /// Reads everything Home needs. A failure in one optional part never stops
  /// the rest: that part stays empty with a safe default.
  static Future<HomeSnapshot> load(AppScope scope) async {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final List<Work> all = await scope.workDao.all();
    final OrgStore org = OrgStore(scope.database, scope.workDao);
    final BlockFilter block = await org.blockFilter();
    final bool spoilersOn = await org.spoilersOn();

    // Blocked fics stay out of Home. Deleted fics are counted in Library at a
    // glance and shown in Needs attention, not in the other widgets.
    final List<Work> notHidden = <Work>[
      for (final Work work in all)
        if (!work.isHidden) work,
    ];
    final List<Work> visible = block.apply(notHidden);
    final List<Work> active = <Work>[
      for (final Work work in visible)
        if (!work.isDeletedOnAo3) work,
    ];

    final HomeSnapshot snap = HomeSnapshot(
      loadedAt: now,
      today: today,
      year: now.year,
      allWorks: all,
      works: active,
    );
    snap.blockFilter = block;
    snap.spoilersOn = spoilersOn;
    snap.blockedTags = block.tags;
    snap.blockedBookmarkTags = block.bookmarkTags;
    snap.blockedAuthors = block.authors;

    // Tag rules. A missing store only means no grouping yet.
    try {
      snap.tagGroups =
          await TagGroupStore.fromAppDatabase(scope.database).all();
    } on Object {
      snap.tagGroups = const <TagGroup>[];
    }
    try {
      snap.characterMerges =
          await TagMergeStore.fromAppDatabase(scope.database).characterMerges();
    } on Object {
      snap.characterMerges = const <String, String>{};
    }
    try {
      final Map<String, Object?> raw =
          await JsonMapStore(scope.settingsDao, CanonicalTagStore.cacheKey)
              .read();
      final Map<String, CanonicalTag> map = <String, CanonicalTag>{};
      raw.forEach((String key, Object? value) {
        final CanonicalTag? tag = CanonicalTag.fromJson(value);
        if (tag != null) {
          map[key] = tag;
        }
      });
      snap.canonical = map;
    } on Object {
      snap.canonical = const <String, CanonicalTag>{};
    }

    final Map<int, Work> byId = <int, Work>{
      for (final Work work in active)
        if (work.id != null) work.id!: work,
    };

    // Continue reading and Up next.
    snap.continueReading = removed.readingNow(active, limit: 12);
    try {
      final List<UpNextEntry> entries =
          await UpNextStore.fromAppDatabase(scope.database).entries();
      snap.upNext = <Work>[
        for (final UpNextEntry entry in entries)
          if (byId[entry.workId] != null) byId[entry.workId]!,
      ];
    } on Object {
      snap.upNext = const <Work>[];
    }

    // Reading calendar, heatmap, streak and goals.
    Map<String, List<CalendarEntry>> calendarDays =
        const <String, List<CalendarEntry>>{};
    try {
      final List<Reread> rereads =
          await RereadStore.fromAppDatabase(scope.database).all();
      final List<ReadingEvent> events =
          await ReadingEventStore.fromAppDatabase(scope.database).all();
      calendarDays = ReadingCalendar.build(
        works: active,
        rereads: rereads,
        events: events,
      ).days;
    } on Object {
      calendarDays = const <String, List<CalendarEntry>>{};
    }
    final List<int> heat = <int>[];
    final DateTime heatStart = today.subtract(const Duration(days: 83));
    for (int i = 0; i < 84; i++) {
      final DateTime day = heatStart.add(Duration(days: i));
      heat.add(calendarDays[dayKey(day)]?.length ?? 0);
    }
    snap.week = HomeWeek(
      summary: buildWeekSummary(active, now: today),
      heatStart: heatStart,
      heat: heat,
    );
    int goalWords = GoalsStore.defaultYearWords;
    try {
      goalWords = await GoalsStore(scope.settingsDao).yearWords();
    } on Object {
      goalWords = GoalsStore.defaultYearWords;
    }
    final GoalProgress progress = GoalProgress.of(
      active,
      year: snap.year,
      goalWords: goalWords,
      today: today,
    );
    int plansTotal = 0;
    int plansBehind = 0;
    try {
      final ReadingPlanStore plans =
          ReadingPlanStore(scope.database, scope.workDao);
      final Map<int, ReadingPlan> allPlans = await plans.all();
      plansTotal = allPlans.length;
      for (final ReadingPlan plan in allPlans.values) {
        final Work? work = byId[plan.workId];
        if (work == null) {
          continue;
        }
        if (plans.paceFor(work, plan, now: today).behind) {
          plansBehind++;
        }
      }
    } on Object {
      plansTotal = 0;
      plansBehind = 0;
    }
    snap.goals = HomeGoals(
      progress: progress,
      streak: StreakInfo.fromDays(calendarDays.keys, today: today),
      plansTotal: plansTotal,
      plansBehind: plansBehind,
    );

    // Library at a glance.
    final Map<ReadingStatus, int> byStatus = <ReadingStatus, int>{};
    int wips = 0;
    int finishedStatus = 0;
    int downloaded = 0;
    int notDownloaded = 0;
    for (final Work work in active) {
      byStatus.update(work.readingStatus, (int n) => n + 1, ifAbsent: () => 1);
      if (work.isWip) {
        wips++;
      }
      if (work.workStatus == WorkStatus.finished) {
        finishedStatus++;
      }
      if (work.isDownloaded) {
        downloaded++;
      } else {
        notDownloaded++;
      }
    }
    int storageBytes = 0;
    try {
      for (final DownloadRecord record
          in await scope.downloadStore.allRecords()) {
        if (record.isCurrent) {
          storageBytes += record.sizeBytes;
        }
      }
    } on Object {
      storageBytes = 0;
    }
    snap.glance = HomeLibraryGlance(
      total: active.length,
      byStatus: byStatus,
      wips: wips,
      finishedStatus: finishedStatus,
      downloaded: downloaded,
      notDownloaded: notDownloaded,
      deleted: all
          .where((Work w) =>
              w.isDeletedOnAo3 && !w.isHidden && !block.isBlocked(w))
          .length,
      hidden: all.where((Work w) => w.isHidden).length,
      storageBytes: storageBytes,
    );

    // Updates due.
    final DashboardFigures figures = DashboardFigures.of(
      active,
      year: snap.year,
      goalWords: goalWords,
      today: today,
    );
    snap.updatesThisWeek = figures.dueThisWeek;
    final DateTime weekAgo = today.subtract(const Duration(days: 7));
    snap.recentUpdates = <Work>[
      for (final Work work in active)
        if (work.lastUpdated != null && !work.lastUpdated!.isBefore(weekAgo))
          work,
    ]..sort((Work a, Work b) => b.lastUpdated!.compareTo(a.lastUpdated!));

    // Lists of recent fics.
    snap.recentlyAdded = <Work>[...active]..sort((Work a, Work b) {
        final DateTime? left = a.createdAt ?? a.bookmarkedAt;
        final DateTime? right = b.createdAt ?? b.bookmarkedAt;
        return (right ?? DateTime(0)).compareTo(left ?? DateTime(0));
      });
    snap.recentlyAdded = snap.recentlyAdded.take(6).toList(growable: false);

    snap.recentlyRead = <Work>[
      for (final Work work in active)
        if (work.readingStatus == ReadingStatus.reading ||
            work.readingStatus == ReadingStatus.rereading ||
            work.readingStatus == ReadingStatus.read)
          work,
    ]..sort((Work a, Work b) {
        final DateTime? left = a.dateFinished ?? a.updatedAt;
        final DateTime? right = b.dateFinished ?? b.updatedAt;
        return (right ?? DateTime(0)).compareTo(left ?? DateTime(0));
      });
    snap.recentlyRead = snap.recentlyRead.take(6).toList(growable: false);

    snap.recentlyChanged = <Work>[
      for (final Work work in active)
        if (work.lastSyncedAt != null || work.updatedAt != null) work,
    ]..sort((Work a, Work b) {
        final DateTime left = a.lastSyncedAt ?? a.updatedAt ?? DateTime(0);
        final DateTime right = b.lastSyncedAt ?? b.updatedAt ?? DateTime(0);
        return right.compareTo(left);
      });
    snap.recentlyChanged = snap.recentlyChanged.take(6).toList(growable: false);

    snap.taste =
        buildTasteSnapshot(active, year: snap.year, spoilersOn: spoilersOn);
    snap.contentMix = buildContentMix(active, spoilersOn: spoilersOn);
    snap.onThisDay = removed.onThisDay(active, today, limit: 5);

    // TBR and random picks.
    snap.tbr = <Work>[
      for (final Work work in active)
        if (work.readingStatus == ReadingStatus.toBeRead) work,
    ];
    final List<Work> high = <Work>[
      for (final Work work in snap.tbr)
        if (work.priority == Priority.high || work.priority == Priority.medium)
          work,
    ]..sort((Work a, Work b) {
        final int rank = a.priority.index.compareTo(b.priority.index);
        if (rank != 0) {
          return rank;
        }
        return (b.bookmarkedAt ?? b.createdAt ?? DateTime(0))
            .compareTo(a.bookmarkedAt ?? a.createdAt ?? DateTime(0));
      });
    snap.tbrHighlights =
        (high.isEmpty ? snap.tbr : high).take(5).toList(growable: false);

    // Recent bulk actions.
    try {
      snap.recentBulk = await BulkHistory(scope.settingsDao).recent();
    } on Object {
      snap.recentBulk = const <BulkHistoryEntry>[];
    }

    // Shelves: pinned ones, or the first few when nothing is pinned yet.
    snap.shelves = const <HomeShelf>[];
    try {
      final ShellState shell = await ShellStateStore(scope.settingsDao).load();
      final List<Shelf> allShelves = await org.shelves();
      final Set<String> pinnedIds = <String>{
        for (final String key in shell.pinned)
          if (key.startsWith('shelf:')) key.substring('shelf:'.length),
      };
      final Map<String, List<String>> groupMap =
          await TagGroupStore.fromAppDatabase(scope.database).map();
      List<Shelf> chosen = <Shelf>[
        for (final Shelf shelf in allShelves)
          if (pinnedIds.contains('${shelf.id}')) shelf,
      ];
      if (chosen.isEmpty) {
        chosen = allShelves.take(3).toList();
      }
      final List<HomeShelf> cards = <HomeShelf>[];
      for (final Shelf shelf in chosen.take(6)) {
        List<Work> shelfWorks;
        if (shelf.rules != null) {
          shelfWorks = active
              .where((Work work) =>
                  shelf.rules!.matches(work, tagGroups: groupMap))
              .toList();
        } else {
          final List<Work> rows = await org.worksInShelf(shelf.id);
          shelfWorks = <Work>[
            for (final Work work in rows)
              if (!work.isHidden &&
                  !work.isDeletedOnAo3 &&
                  !block.isBlocked(work))
                work,
          ];
        }
        cards.add(HomeShelf(
          shelf: shelf,
          count: shelfWorks.length,
          works: shelfWorks.take(3).toList(growable: false),
          pinned: pinnedIds.contains('${shelf.id}'),
        ));
      }
      snap.shelves = cards;
    } on Object {
      snap.shelves = const <HomeShelf>[];
    }

    // Oldest unread: never started, oldest bookmark first.
    snap.oldestUnread = <Work>[
      for (final Work work in active)
        if ((work.readingStatus == ReadingStatus.unread ||
                work.readingStatus == ReadingStatus.toBeRead ||
                work.readingStatus == ReadingStatus.pending) &&
            (work.timesRead == 0) &&
            (work.currentChapter == null || work.currentChapter! <= 0) &&
            work.dateStarted == null)
          work,
    ]..sort((Work a, Work b) {
        final DateTime left = a.bookmarkedAt ?? a.createdAt ?? DateTime(0);
        final DateTime right = b.bookmarkedAt ?? b.createdAt ?? DateTime(0);
        return left.compareTo(right);
      });
    snap.oldestUnread = snap.oldestUnread.take(8).toList(growable: false);

    // Favorites and WIPs without a saved copy. External bookmarks have no file.
    snap.favoritesNoDownload = <Work>[
      for (final Work work in active)
        if (!work.isDownloaded &&
            !work.isExternal &&
            ((work.isFavorite) ||
                (work.isWip &&
                    work.readingStatus != ReadingStatus.dropped &&
                    work.readingStatus != ReadingStatus.onHold)))
          work,
    ];
    snap.favoritesNoDownload.sort((Work a, Work b) {
      final bool left = a.isFavorite;
      final bool right = b.isFavorite;
      if (left != right) {
        return left ? -1 : 1;
      }
      return (b.wordCount ?? 0).compareTo(a.wordCount ?? 0);
    });

    // Recently finished.
    snap.recentlyFinished = <Work>[
      for (final Work work in active)
        if (work.readingStatus == ReadingStatus.read ||
            work.dateFinished != null)
          work,
    ]..sort((Work a, Work b) => (b.dateFinished ?? b.updatedAt ?? DateTime(0))
        .compareTo(a.dateFinished ?? a.updatedAt ?? DateTime(0)));
    snap.recentlyFinished =
        snap.recentlyFinished.take(6).toList(growable: false);

    snap.rereadFavorites = <Work>[
      for (final Work work in active)
        if (work.isFavorite &&
            (work.readingStatus == ReadingStatus.read ||
                work.readingStatus == ReadingStatus.rereading))
          work,
    ];

    snap.collections = buildCollections(active);
    try {
      snap.series = buildSeriesProgress(await org.series());
    } on Object {
      snap.series = const <SeriesProgress>[];
    }

    // Sync, backups, sync files and updates.
    int unreadNotices = 0;
    int newChapters = 0;
    int hiddenOrDeleted = 0;
    bool signedIn = false;
    bool available = false;
    bool needsCheck = false;
    bool blocked = false;
    String? blockedReason;
    SyncRunRecord? lastRun;
    dynamic lastOutcome;
    if (scope.syncService != null) {
      available = true;
      try {
        signedIn = await scope.syncService!.isSignedIn();
      } on Object {
        signedIn = false;
      }
      try {
        final List<SyncRunRecord> runs =
            await scope.syncService!.recentRuns(limit: 1);
        lastRun = runs.isEmpty ? null : runs.first;
      } on Object {
        lastRun = null;
      }
      lastOutcome = scope.syncService!.lastOutcome;
      try {
        final List<dynamic> notices =
            await scope.syncService!.notices(unreadOnly: true);
        unreadNotices = notices.length;
        for (final dynamic notice in notices) {
          if (notice.kind == NoticeKind.newChapter) {
            newChapters++;
          } else if (notice.kind == NoticeKind.workHidden ||
              notice.kind == NoticeKind.workDeleted) {
            hiddenOrDeleted++;
          }
        }
      } on Object {
        unreadNotices = 0;
      }
      try {
        final dynamic gate = gateOf(scope.syncService!.source);
        if (gate != null) {
          blocked = gate.isBlocked == true;
          blockedReason = gate.blockedReason as String?;
          needsCheck = blockedReason == 'challenge';
        }
      } on Object {
        blocked = false;
        needsCheck = false;
      }
    }
    int backupFrequencyDays = 0;
    BackupFrequency backupFrequency = BackupFrequency.off;
    DateTime? lastBackupAt;
    final List<BackupPlaceStatus> places = <BackupPlaceStatus>[];
    try {
      backupFrequency = await scope.backupService.frequency();
      backupFrequencyDays = backupFrequency.days;
      final String? lastText =
          await scope.settingsDao.read(SettingsKeys.lastBackupAt);
      lastBackupAt =
          lastText == null ? null : DateTime.tryParse(lastText)?.toLocal();
      for (final BackupLocation place in await scope.backupService.places()) {
        places.add(BackupPlaceStatus(
          name: place.name,
          isDevice: place.isDevice,
          lastSuccessAt: place.lastSuccessAt,
          error: place.lastError,
          needsAttention: place.needsAttention,
          enabled: place.enabled,
        ));
      }
    } on Object {
      // A missing backup setting shows nothing rather than a false alarm.
    }
    DateTime? exportAt;
    DateTime? importAt;
    try {
      Future<DateTime?> stateTime(String key) async {
        final List<Map<String, Object?>> rows = await scope.database.db.query(
          'sync_state',
          columns: <String>['value'],
          where: 'key = ?',
          whereArgs: <Object?>[key],
          limit: 1,
        );
        if (rows.isEmpty) {
          return null;
        }
        return DateTime.tryParse('${rows.first['value'] ?? ''}')?.toLocal();
      }

      exportAt = await stateTime(SyncKeys.lastExportAt);
      importAt = await stateTime(SyncKeys.lastImportAt);
    } on Object {
      exportAt = null;
      importAt = null;
    }
    final String? updateVersion = scope.updates?.available == null
        ? null
        : scope.updates!.available!.version;
    snap.syncStatus = HomeSyncStatus(
      available: available,
      signedIn: signedIn,
      lastRun: lastRun,
      lastOutcome: lastOutcome,
      needsCheck: needsCheck,
      blocked: blocked,
      blockedReason: blockedReason,
      backupFrequency: backupFrequency,
      lastBackupAt: lastBackupAt,
      backupPlaces: places,
      exportAt: exportAt,
      importAt: importAt,
      updateVersion: updateVersion,
      unreadNotices: unreadNotices,
    );

    // Page-limited bookmark import: follow the chosen pages-per-import
    // setting on Home and in Needs attention.
    try {
      final ImportPosition? importPos =
          await ImportPositionStore(scope.settingsDao).load('own');
      if (importPos != null && importPos.hasRemaining) {
        final SyncSettings importSettings = SyncSettings.decode(
          await scope.settingsDao.read(SyncService.settingsKey),
        );
        snap.importPending = true;
        snap.importContinueLabel = continueImportLabel(
          pagesPerImport: importSettings.pagesPerImport,
          pagesLeft: importPos.pagesLeft,
          topPending: importPos.topPending,
        );
      }
    } on Object {
      snap.importPending = false;
      snap.importContinueLabel = null;
    }

    // Needs attention.
    final List<AttentionItem> items = <AttentionItem>[];
    if (newChapters > 0) {
      items.add(AttentionItem(AttentionKind.newChapters, newChapters));
    }
    if (hiddenOrDeleted > 0) {
      items.add(AttentionItem(AttentionKind.hiddenOrDeleted, hiddenOrDeleted));
    }
    int pendingEdits = 0;
    try {
      pendingEdits =
          (await TagEditStore.fromAppDatabase(scope.database).waiting()).length;
    } on Object {
      pendingEdits = 0;
    }
    if (pendingEdits > 0) {
      items.add(AttentionItem(AttentionKind.pendingTagEdits, pendingEdits));
    }
    int failedDownloads = 0;
    try {
      final DownloadJob? job = await scope.downloadQueue.latestJob();
      failedDownloads = job?.failed ?? 0;
    } on Object {
      failedDownloads = 0;
    }
    if (failedDownloads > 0) {
      items.add(AttentionItem(AttentionKind.failedDownloads, failedDownloads));
    }
    HealthReport? report;
    try {
      report = await HealthCheck(
        database: scope.database,
        backups: scope.backupService,
      ).run();
    } on Object {
      report = null;
    }
    snap.healthReport = report;
    if (report != null) {
      final int problems = report.lines
          .where((HealthLine line) => line.state != CheckState.pass)
          .length;
      if (problems > 0) {
        items.add(AttentionItem(
          AttentionKind.healthProblems,
          report.failures,
          extra: problems - report.failures,
        ));
      }
    }
    if (backupFrequencyDays > 0 &&
        (lastBackupAt == null ||
            now.difference(lastBackupAt).inHours >= backupFrequencyDays * 24)) {
      items.add(const AttentionItem(AttentionKind.overdueBackup, 1));
    }
    if (snap.syncStatus.needsSignIn) {
      items.add(const AttentionItem(AttentionKind.signInRenew, 1));
    }
    if (snap.importPending && snap.importContinueLabel != null) {
      items.add(AttentionItem(
        AttentionKind.continueImport,
        1,
        label: snap.importContinueLabel,
      ));
    }
    snap.attention = items;

    return snap;
  }
}
