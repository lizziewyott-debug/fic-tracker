/// The first group of Home widgets: reading, sync status, goals and recent
/// activity. Every number comes from the saved library.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/home/home_insights.dart';
import '../../core/main_screens/dashboard_stats.dart';
import '../../core/main_screens/goals.dart';
import '../../core/home/home_snapshot.dart';
import '../../core/i18n/strings.dart';
import '../../core/library/bulk_actions.dart';
import '../../core/library/last_bulk_undo.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';
import '../../core/reading/up_next_store.dart';
import '../../core/sync/sync_service.dart';
import '../bulk/bulk_history_screen.dart';
import '../downloads/downloads_screen.dart';
import '../goals/goals_screen.dart';
import '../looking/reading_calendar_screen.dart';
import '../settings/ao3_screen.dart';
import '../settings/backup_screen.dart';
import '../settings/health_check_screen.dart';
import '../shell/sync_button.dart';
import '../taste/taste_screen.dart';
import '../tbr/tbr_screen.dart';
import '../tags/bookmark_tag_edit_list_screen.dart';
import '../wip/wip_tracker_screen.dart';
import '../dashboard/removed_fics_screen.dart';
import 'home_common.dart';

Widget buildContinueReadingWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<Work> list = snap.continueReading;
  if (list.isEmpty) {
    return HomeEmpty(text: tr('home.continue.empty'));
  }
  return Column(
    children: <Widget>[
      for (final Work work in list.take(6))
        _ContinueRow(work: work, hideTitles: view.hideTitles),
    ],
  );
}

class _ContinueRow extends StatelessWidget {
  const _ContinueRow({required this.work, required this.hideTitles});

  final Work work;
  final bool hideTitles;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int? at = work.currentChapter;
    final int? total = work.chaptersTotal;
    final String chapter = at == null || at <= 0
        ? tr('home.continue.not_started')
        : (total != null && total > 0
            ? tr('home.continue.chapter_of', <String, String>{
                'value1': '$at',
                'value2': '$total',
              })
            : tr('home.continue.chapter', <String, String>{'value1': '$at'}));
    final String last = work.updatedAt == null
        ? ''
        : tr('home.continue.last_read',
            <String, String>{'value1': timeAgo(work.updatedAt)});
    final double progress = work.progress.isFinite ? work.progress : 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          CoverSwatch(work: work, size: 42),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: () => openHomeWork(context, work),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    homeTitle(work, hideTitles),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    <String>[chapter, last]
                        .where((String s) => s.isNotEmpty)
                        .join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 5),
                  HomeProgressBar(
                    value: progress,
                    height: 6,
                    label: tr('home.continue.progress',
                        <String, String>{'value1': work.title}),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            key: ValueKey<String>('home-resume-${work.id}'),
            onPressed: () => resumeWork(context, work),
            child: Text(tr('home.continue.resume')),
          ),
        ],
      ),
    );
  }
}

Widget buildUpNextWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  return _UpNextList(snap: snap, view: view);
}

class _UpNextList extends StatefulWidget {
  const _UpNextList({required this.snap, required this.view});

  final HomeSnapshot snap;
  final HomeView view;

  @override
  State<_UpNextList> createState() => _UpNextListState();
}

class _UpNextListState extends State<_UpNextList> {
  bool _busy = false;

  Future<void> _move(int oldIndex, int newIndex) async {
    if (_busy) {
      return;
    }
    final List<Work> list = widget.snap.upNext;
    if (oldIndex < 0 || oldIndex >= list.length) {
      return;
    }
    int at = newIndex;
    if (at > oldIndex) {
      at -= 1;
    }
    final int? id = list[oldIndex].id;
    if (id == null) {
      return;
    }
    setState(() => _busy = true);
    final AppScope scope = AppScope.of(context);
    await UpNextStore.fromAppDatabase(scope.database).move(id, at);
    await widget.view.onChanged();
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  Future<void> _remove(Work work) async {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await UpNextStore.fromAppDatabase(scope.database).remove(id);
    await widget.view.onChanged();
  }

  Future<void> _pickNext() async {
    final HomeSnapshot snap = widget.snap;
    final List<Work> pool = snap.tbr.isNotEmpty
        ? snap.tbr
        : <Work>[
            for (final Work work in snap.works)
              if (work.readingStatus != ReadingStatus.read &&
                  work.readingStatus != ReadingStatus.dropped &&
                  !work.isWip)
                work,
          ];
    if (pool.isEmpty) {
      homeSnack(context, tr('home.up_next.nothing_to_pick'));
      return;
    }
    final Work pick = pool[math.Random().nextInt(pool.length)];
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('home.up_next.pick_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                CoverSwatch(work: pick, size: 44),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    homeTitle(pick, widget.view.hideTitles),
                    style: Theme.of(dialogContext).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(tr('home.up_next.pick_note')),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.close')),
          ),
          TextButton(
            key: const ValueKey<String>('home-pick-add'),
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await homeAddToUpNext(context, pick);
              await widget.view.onChanged();
            },
            child: Text(tr('home.up_next.add')),
          ),
          FilledButton(
            key: const ValueKey<String>('home-pick-open'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              openHomeWork(context, pick);
            },
            child: Text(tr('common.open')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Work> queue = widget.snap.upNext;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (queue.isEmpty)
          HomeEmpty(text: tr('home.up_next.empty'))
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: queue.length,
            onReorder: _move,
            itemBuilder: (BuildContext context, int index) {
              final Work work = queue[index];
              return Padding(
                key: ValueKey<String>('upnext-${work.id ?? index}'),
                padding: const EdgeInsets.only(bottom: 2),
                child: HomeWorkLine(
                  work: work,
                  hideTitles: widget.view.hideTitles,
                  onTap: () => openHomeWork(context, work),
                  subtitle:
                      work.isWip ? tr('home.fic.wip') : tr('home.fic.complete'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        key: ValueKey<String>('upnext-remove-${work.id}'),
                        tooltip: tr('home.up_next.remove'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _remove(work),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey<String>('home-pick-next'),
            onPressed: _pickNext,
            icon: const Icon(Icons.shuffle, size: 18),
            label: Text(tr('home.up_next.pick')),
          ),
        ),
      ],
    );
  }
}

Widget buildNeedsAttentionWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<AttentionItem> items = snap.attention;
  if (items.isEmpty) {
    return Row(
      children: <Widget>[
        Icon(Icons.check_circle_outline,
            color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(child: Text(tr('home.attention.all_clear'))),
      ],
    );
  }
  return Column(
    children: <Widget>[
      for (final AttentionItem item in items)
        _AttentionRow(item: item, snap: snap, view: view),
    ],
  );
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({
    required this.item,
    required this.snap,
    required this.view,
  });

  final AttentionItem item;
  final HomeSnapshot snap;
  final HomeView view;

  IconData get _icon {
    switch (item.kind) {
      case AttentionKind.newChapters:
        return Icons.new_releases_outlined;
      case AttentionKind.hiddenOrDeleted:
        return Icons.visibility_off_outlined;
      case AttentionKind.pendingTagEdits:
        return Icons.sell_outlined;
      case AttentionKind.failedDownloads:
        return Icons.download_outlined;
      case AttentionKind.healthProblems:
        return Icons.health_and_safety_outlined;
      case AttentionKind.overdueBackup:
        return Icons.backup_outlined;
      case AttentionKind.signInRenew:
        return Icons.login_outlined;
      case AttentionKind.continueImport:
        return Icons.download_outlined;
    }
  }

  String get _title {
    switch (item.kind) {
      case AttentionKind.newChapters:
        return tr('home.attention.new_chapters',
            <String, String>{'value1': '${item.count}'});
      case AttentionKind.hiddenOrDeleted:
        return tr('home.attention.hidden_deleted',
            <String, String>{'value1': '${item.count}'});
      case AttentionKind.pendingTagEdits:
        return tr('home.attention.pending_edits',
            <String, String>{'value1': '${item.count}'});
      case AttentionKind.failedDownloads:
        return tr('home.attention.failed_downloads',
            <String, String>{'value1': '${item.count}'});
      case AttentionKind.healthProblems:
        return tr('home.attention.health_problems',
            <String, String>{'value1': '${item.count}'});
      case AttentionKind.overdueBackup:
        return tr('home.attention.overdue_backup');
      case AttentionKind.signInRenew:
        return tr('home.attention.sign_in_renew');
      case AttentionKind.continueImport:
        return tr('home.attention.continue_import_title');
    }
  }

  String get _button {
    switch (item.kind) {
      case AttentionKind.newChapters:
        return tr('home.attention.view_wips');
      case AttentionKind.hiddenOrDeleted:
        return tr('home.attention.view_removed');
      case AttentionKind.pendingTagEdits:
        return tr('home.attention.review_edits');
      case AttentionKind.failedDownloads:
        return tr('home.attention.open_downloads');
      case AttentionKind.healthProblems:
        return tr('home.attention.open_health');
      case AttentionKind.overdueBackup:
        return tr('home.attention.back_up_now');
      case AttentionKind.signInRenew:
        return tr('home.attention.sign_in');
      case AttentionKind.continueImport:
        return item.label ?? tr('home.attention.continue_import');
    }
  }

  Future<void> _act(BuildContext context) async {
    final AppScope scope = AppScope.of(context);
    switch (item.kind) {
      case AttentionKind.newChapters:
        await WipTrackerScreen.open(context);
      case AttentionKind.hiddenOrDeleted:
        await RemovedFicsScreen.open(context);
      case AttentionKind.pendingTagEdits:
        await Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (BuildContext _) => const BookmarkTagEditListScreen(),
        ));
      case AttentionKind.failedDownloads:
        await Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (BuildContext _) => const DownloadsScreen(),
        ));
      case AttentionKind.healthProblems:
        await HealthCheckScreen.open(context);
      case AttentionKind.overdueBackup:
        try {
          await scope.backupService.backUpEverywhere();
          if (context.mounted) {
            homeSnack(context, tr('home.attention.backup_done'));
          }
        } on Object catch (error) {
          if (context.mounted) {
            homeSnack(
                context,
                tr('home.attention.backup_failed', <String, String>{
                  'value1': describeProblem(error).message
                }));
          }
        }
        await view.onChanged();
      case AttentionKind.signInRenew:
        final bool ok = await homeSignIn(context);
        if (ok) {
          await view.onChanged();
        }
      case AttentionKind.continueImport:
        final SyncService? service = scope.syncService;
        if (service != null) {
          await service.continueImport();
        }
        await view.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String detail =
        item.kind == AttentionKind.healthProblems && item.extra > 0
            ? tr('home.attention.health_extra',
                <String, String>{'value1': '${item.extra}'})
            : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(_icon, size: 20, color: theme.colorScheme.error),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(_title, style: theme.textTheme.bodyMedium),
                if (detail.isNotEmpty)
                  Text(detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: ValueKey<String>('home-attention-${item.kind.name}'),
                    onPressed: () => _act(context),
                    child: Text(_button),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget buildSyncStatusWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  return _SyncStatusBody(snap: snap, view: view);
}

class _SyncStatusBody extends StatelessWidget {
  const _SyncStatusBody({required this.snap, required this.view});

  final HomeSnapshot snap;
  final HomeView view;

  String _backupFrequency(BackupFrequency every) {
    switch (every) {
      case BackupFrequency.off:
        return tr('home.sync.backup_off');
      case BackupFrequency.daily:
        return tr('home.sync.backup_daily');
      case BackupFrequency.weekly:
        return tr('home.sync.backup_weekly');
      case BackupFrequency.monthly:
        return tr('home.sync.backup_monthly');
    }
  }

  String _lastRunText(HomeSyncStatus s) {
    if (s.lastOutcome != null) {
      return '${s.lastOutcome.summary}';
    }
    final dynamic run = s.lastRun;
    if (run == null) {
      return tr('home.sync.never');
    }
    final String when = timeAgo(run.startedAt as DateTime?);
    final String state = '${run.state}';
    if (state == 'failed') {
      return tr('home.sync.last_failed',
          <String, String>{'value1': when, 'value2': '${run.error ?? ''}'});
    }
    return tr('home.sync.last_result', <String, String>{
      'value1': when,
      'value2': '${run.worksNew} new, ${run.worksChanged} changed, '
          '${run.worksFlagged} hidden or deleted',
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppScope scope = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final HomeSyncStatus s = snap.syncStatus;

    Widget row(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 120,
                child: Text(label,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
              Expanded(
                child: Text(value,
                    style: theme.textTheme.bodySmall?.copyWith(color: color)),
              ),
            ],
          ),
        );

    final String ao3 = !s.available
        ? tr('home.sync.sync_off')
        : s.needsCheck
            ? tr('home.sync.needs_check')
            : s.blocked
                ? tr('home.sync.waiting_ao3',
                    <String, String>{'value1': s.blockedReason ?? ''})
                : s.signedIn
                    ? tr('home.sync.signed_in')
                    : tr('home.sync.not_signed_in');

    final List<Widget> rows = <Widget>[
      row(tr('home.sync.last_sync'), _lastRunText(s)),
      row(tr('home.sync.ao3'), ao3,
          color: s.needsCheck || (!s.signedIn && s.available)
              ? theme.colorScheme.error
              : null),
      row(
          tr('home.sync.backup'),
          s.backupFrequency == BackupFrequency.off
              ? _backupFrequency(s.backupFrequency)
              : tr('home.sync.backup_last', <String, String>{
                  'value1': _backupFrequency(s.backupFrequency),
                  'value2': timeAgo(s.lastBackupAt),
                })),
      for (final BackupPlaceStatus place in s.backupPlaces)
        row(
          place.isDevice ? tr('home.sync.this_device') : place.name,
          place.error != null && place.error!.isNotEmpty
              ? tr('home.sync.place_error',
                  <String, String>{'value1': place.error!})
              : timeAgo(place.lastSuccessAt),
          color: place.needsAttention ? theme.colorScheme.error : null,
        ),
      row(tr('home.sync.export'), timeAgo(s.exportAt)),
      row(tr('home.sync.import'), timeAgo(s.importAt)),
    ];

    final Widget? banner = scope.updates == null
        ? null
        : AnimatedBuilder(
            animation: scope.updates!,
            builder: (BuildContext context, Widget? child) {
              final dynamic release = scope.updates!.available;
              if (release == null) {
                return const SizedBox.shrink();
              }
              return Container(
                key: const ValueKey<String>('home-update-banner'),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.system_update_alt),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(tr('home.sync.update_available',
                          <String, String>{'value1': '${release.version}'})),
                    ),
                    TextButton(
                      key: const ValueKey<String>('home-update-now'),
                      onPressed: () async {
                        final bool ok = await scope.updates!.installNow();
                        if (!ok && context.mounted) {
                          homeSnack(
                              context,
                              scope.updates!.message ??
                                  tr('home.sync.update_failed'));
                        }
                      },
                      child: Text(tr('home.sync.update_now')),
                    ),
                  ],
                ),
              );
            },
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (banner != null) banner,
        ...rows,
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            if (s.available) const SyncButton(showStatusLine: false),
            OutlinedButton(
              key: const ValueKey<String>('home-sync-settings'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext _) => const Ao3Screen(),
                ),
              ),
              child: Text(tr('home.sync.settings')),
            ),
            OutlinedButton(
              key: const ValueKey<String>('home-backup-open'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext _) => const BackupScreen(),
                ),
              ),
              child: Text(tr('home.sync.open_backups')),
            ),
          ],
        ),
      ],
    );
  }
}

Widget buildGoalsWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final HomeGoals goals = snap.goals;
  final GoalProgress p = goals.progress;
  final ThemeData theme = Theme.of(context);
  final int month = snap.today.month;
  final int monthWords = p.months[month - 1].words;
  final int monthGoal = p.goalWords <= 0 ? 0 : (p.goalWords / 12).round();
  final String pace = p.ahead
      ? tr('home.goals.ahead',
          <String, String>{'value1': formatNumber(p.difference)})
      : tr('home.goals.behind',
          <String, String>{'value1': formatNumber(-p.difference)});
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: HomeStat(
              value: formatNumber(p.wordsRead),
              label: tr('home.goals.words_of_goal',
                  <String, String>{'value1': formatNumber(p.goalWords)}),
              onTap: () => GoalsScreen.open(context),
            ),
          ),
          Expanded(
            child: HomeStat(
              value: '${(p.fraction * 100).round()}%',
              label: tr('home.goals.year_progress'),
              onTap: () => GoalsScreen.open(context),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      HomeProgressBar(
        value: p.fraction,
        label: tr('home.goals.year_progress'),
      ),
      const SizedBox(height: 6),
      Text(
        pace,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: p.ahead ? theme.colorScheme.primary : theme.colorScheme.error,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        tr('home.goals.month', <String, String>{
          'value1': '$monthWords',
          'value2': '$monthGoal',
        }),
        style: theme.textTheme.bodySmall,
      ),
      HomeProgressBar(
        value: monthGoal <= 0 ? 0 : monthWords / monthGoal,
        height: 6,
        label: tr('home.goals.month_progress'),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 14,
        runSpacing: 6,
        children: <Widget>[
          InkWell(
            onTap: () => GoalsScreen.open(context),
            child: Text(tr('home.goals.streak',
                <String, String>{'value1': '${goals.streak.current}'})),
          ),
          Text(tr('home.goals.longest_streak',
              <String, String>{'value1': '${goals.streak.longest}'})),
          InkWell(
            onTap: () => GoalsScreen.open(context),
            child: Text(tr('home.goals.plans', <String, String>{
              'value1': '${goals.plansTotal}',
              'value2': '${goals.plansBehind}',
            })),
          ),
        ],
      ),
    ],
  );
}

Widget buildThisWeekWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final HomeWeek week = snap.week;
  final WeekSummary s = week.summary;
  final ThemeData theme = Theme.of(context);
  final Color strong = theme.colorScheme.primary;
  final Color faint = theme.colorScheme.surfaceContainerHighest;
  final int max = week.heatMax;
  final String minutes = s.readingMinutes > 0
      ? tr('home.week.reading_time_value',
          <String, String>{'value1': '${s.readingMinutes}'})
      : tr('home.week.reading_time_none');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Expanded(
            child: HomeStat(
              value: formatCompactWords(s.wordsRead),
              label: tr('home.week.words'),
              onTap: () => ReadingCalendarScreen.open(context),
            ),
          ),
          Expanded(
            child: HomeStat(
              value: '${s.chaptersRead}',
              label: tr('home.week.chapters'),
              onTap: () => ReadingCalendarScreen.open(context),
            ),
          ),
          Expanded(
            child: HomeStat(
              value: '${s.finished}',
              label: tr('home.week.finished'),
              onTap: () => ReadingCalendarScreen.open(context),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Semantics(
        label: tr('home.week.heatmap_label'),
        child: SizedBox(
          height: 54,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int weekIndex = 0; weekIndex < 12; weekIndex++)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      for (int day = 0; day < 7; day++)
                        Padding(
                          padding: const EdgeInsets.all(1.2),
                          child: Container(
                            height: 5,
                            decoration: BoxDecoration(
                              color: week.heat[weekIndex * 7 + day] == 0
                                  ? faint
                                  : strong.withValues(
                                      alpha: max <= 0
                                          ? 0.4
                                          : 0.25 +
                                              0.75 *
                                                  (week.heat[
                                                          weekIndex * 7 + day] /
                                                      max)),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 6),
      Row(
        children: <Widget>[
          Expanded(
            child: Text(
              tr('home.week.reading_time_estimate',
                  <String, String>{'value1': minutes}),
              style: theme.textTheme.bodySmall,
            ),
          ),
          TextButton(
            onPressed: () => ReadingCalendarScreen.open(context),
            child: Text(tr('home.week.open_calendar')),
          ),
        ],
      ),
    ],
  );
}

Widget buildLibraryGlanceWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final HomeLibraryGlance g = snap.glance;
  Widget chip(String label, int count) => Padding(
        padding: const EdgeInsets.only(right: 6, bottom: 6),
        child: HomePill(text: '$label $count'),
      );
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: HomeStat(
              value: formatNumber(g.total),
              label: tr('home.glance.fics'),
              onTap: () => openHomeLibrary(
                  context, const WorkQuery(), tr('home.glance.all_fics')),
            ),
          ),
          Expanded(
            child: HomeStat(
              value: formatNumber(g.downloaded),
              label: tr('home.glance.downloaded'),
              onTap: () => openHomeLibrary(
                  context,
                  const WorkQuery(downloadedOnly: true),
                  tr('home.glance.downloaded')),
            ),
          ),
          Expanded(
            child: HomeStat(
              value: formatBytes(g.storageBytes),
              label: tr('home.glance.storage'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        children: <Widget>[
          for (final ReadingStatus status in ReadingStatus.values)
            if ((g.byStatus[status] ?? 0) > 0)
              chip(status.label, g.byStatus[status]!),
          chip(tr('home.glance.wip'), g.wips),
          chip(tr('home.glance.finished_ao3'), g.finishedStatus),
          chip(tr('home.glance.not_downloaded'), g.notDownloaded),
          if (g.deleted > 0) chip(tr('home.glance.deleted'), g.deleted),
          if (g.hidden > 0) chip(tr('home.glance.hidden'), g.hidden),
        ],
      ),
      if (g.total == 0) HomeEmpty(text: tr('home.glance.empty')),
      if (g.deleted > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => RemovedFicsScreen.open(context),
            child: Text(tr('home.glance.view_deleted')),
          ),
        ),
    ],
  );
}

Widget buildUpdatesDueWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final ThemeData theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Text(tr('home.updates.this_week'), style: theme.textTheme.labelLarge),
      const SizedBox(height: 4),
      if (snap.updatesThisWeek.isEmpty)
        HomeEmpty(text: tr('home.updates.none_due'))
      else
        for (final DueUpdate due in snap.updatesThisWeek.take(4))
          HomeWorkLine(
            work: due.work,
            hideTitles: view.hideTitles,
            onTap: () => openHomeWork(context, due.work),
            subtitle: expectedDay(due.expected, snap.today),
          ),
      const SizedBox(height: 8),
      Text(tr('home.updates.recent'), style: theme.textTheme.labelLarge),
      const SizedBox(height: 4),
      if (snap.recentUpdates.isEmpty)
        HomeEmpty(text: tr('home.updates.none_recent'))
      else
        for (final Work work in snap.recentUpdates.take(4))
          HomeWorkLine(
            work: work,
            hideTitles: view.hideTitles,
            onTap: () => openHomeWork(context, work),
            subtitle: tr('home.updates.updated_ago',
                <String, String>{'value1': timeAgo(work.lastUpdated)}),
          ),
    ],
  );
}

Widget buildRecentlyAddedWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  if (snap.recentlyAdded.isEmpty) {
    return HomeEmpty(text: tr('home.recent.nothing_added'));
  }
  return Column(
    children: <Widget>[
      for (final Work work in snap.recentlyAdded)
        HomeWorkLine(
          work: work,
          hideTitles: view.hideTitles,
          onTap: () => openHomeWork(context, work),
          subtitle: formatDay(work.createdAt ?? work.bookmarkedAt),
        ),
    ],
  );
}

Widget buildRecentlyReadWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  if (snap.recentlyRead.isEmpty) {
    return HomeEmpty(text: tr('home.recent.nothing_read'));
  }
  return Column(
    children: <Widget>[
      for (final Work work in snap.recentlyRead)
        HomeWorkLine(
          work: work,
          hideTitles: view.hideTitles,
          onTap: () => openHomeWork(context, work),
          subtitle: tr('home.recent.read_status',
              <String, String>{'value1': work.readingStatus.label}),
        ),
    ],
  );
}

Widget buildRecentlyChangedWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  final HomeSyncStatus s = snap.syncStatus;
  final String report = s.lastOutcome != null
      ? '${s.lastOutcome.summary}'
      : s.lastRun != null
          ? tr('home.sync.last_result', <String, String>{
              'value1': timeAgo(s.lastRun!.startedAt),
              'value2':
                  '${s.lastRun!.worksNew} new, ${s.lastRun!.worksChanged} changed',
            })
          : tr('home.recent.no_sync_report');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Text(report,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(fontStyle: FontStyle.italic)),
      const SizedBox(height: 6),
      if (snap.recentlyChanged.isEmpty)
        HomeEmpty(text: tr('home.recent.nothing_changed'))
      else
        for (final Work work in snap.recentlyChanged.take(5))
          HomeWorkLine(
            work: work,
            hideTitles: view.hideTitles,
            onTap: () => openHomeWork(context, work),
            subtitle: timeAgo(work.lastSyncedAt ?? work.updatedAt),
          ),
    ],
  );
}

Widget buildTasteSnapshotWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  final TasteSnapshot taste = snap.taste;
  if (!taste.isEnough) {
    return HomeEmpty(text: tr('home.taste.not_enough'));
  }
  final ThemeData theme = Theme.of(context);
  Widget block(String title, List<NameCount> items) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: theme.textTheme.labelMedium),
          const SizedBox(height: 2),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              for (final NameCount item in items)
                HomePill(text: '${item.name} (${item.count})'),
            ],
          ),
        ],
      ),
    );
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      block(tr('home.taste.top_fandoms'), taste.topFandoms),
      block(tr('home.taste.top_ships'), taste.topShips),
      block(tr('home.taste.top_authors'), taste.topAuthors),
      const SizedBox(height: 4),
      Wrap(
        spacing: 16,
        runSpacing: 4,
        children: <Widget>[
          Text(taste.ratedCount == 0
              ? tr('home.taste.no_ratings')
              : tr('home.taste.average_rating', <String, String>{
                  'value1': taste.averageRating.toStringAsFixed(1),
                })),
          Text(taste.decidedCount == 0
              ? tr('home.taste.no_finish_rate')
              : tr('home.taste.finish_rate', <String, String>{
                  'value1': '${(taste.finishRate * 100).round()}',
                })),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => TasteScreen.open(context),
          child: Text(tr('home.taste.open')),
        ),
      ),
    ],
  );
}

Widget buildOnThisDayWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  if (snap.onThisDay.isEmpty) {
    return HomeEmpty(text: tr('home.on_this_day.empty'));
  }
  return Column(
    children: <Widget>[
      for (final dynamic memory in snap.onThisDay)
        HomeWorkLine(
          work: memory.work as Work,
          hideTitles: view.hideTitles,
          onTap: () => openHomeWork(context, memory.work as Work),
          subtitle: tr('home.on_this_day.years_ago', <String, String>{
            'value1': '${memory.yearsAgo}',
            'value2': formatDay(memory.finished as DateTime),
          }),
        ),
    ],
  );
}

Widget buildTbrHighlightsWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  if (snap.tbrHighlights.isEmpty) {
    return HomeEmpty(text: tr('home.tbr.empty'));
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final Work work in snap.tbrHighlights)
        HomeWorkLine(
          work: work,
          hideTitles: view.hideTitles,
          onTap: () => openHomeWork(context, work),
          subtitle: work.priority == Priority.none
              ? tr('home.tbr.in_tbr')
              : tr('home.tbr.priority', <String, String>{
                  'value1': work.priority.label,
                }),
          trailing: IconButton(
            key: ValueKey<String>('home-tbr-add-${work.id}'),
            tooltip: tr('home.up_next.add'),
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              await homeAddToUpNext(context, work);
              await view.onChanged();
            },
            icon: const Icon(Icons.playlist_add),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => TbrScreen.open(context),
          child: Text(tr('home.tbr.open')),
        ),
      ),
    ],
  );
}

Widget buildRandomTbrWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  return _RandomTbrList(snap: snap, view: view);
}

class _RandomTbrList extends StatefulWidget {
  const _RandomTbrList({required this.snap, required this.view});

  final HomeSnapshot snap;
  final HomeView view;

  @override
  State<_RandomTbrList> createState() => _RandomTbrListState();
}

class _RandomTbrListState extends State<_RandomTbrList> {
  int _seed = 1;

  List<Work> _picks() {
    final List<Work> pool = List<Work>.of(widget.snap.tbr);
    if (pool.isEmpty) {
      return const <Work>[];
    }
    final math.Random random = math.Random(_seed);
    pool.shuffle(random);
    return pool.take(3).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final List<Work> picks = _picks();
    if (picks.isEmpty) {
      return HomeEmpty(text: tr('home.random.empty'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final Work work in picks)
          HomeWorkLine(
            work: work,
            hideTitles: widget.view.hideTitles,
            onTap: () => openHomeWork(context, work),
            subtitle: work.wordCount == null
                ? null
                : tr('home.fic.words',
                    <String, String>{'value1': formatNumber(work.wordCount!)}),
            trailing: IconButton(
              key: ValueKey<String>('home-random-add-${work.id}-$_seed'),
              tooltip: tr('home.up_next.add'),
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                await homeAddToUpNext(context, work);
                await widget.view.onChanged();
              },
              icon: const Icon(Icons.playlist_add),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey<String>('home-random-shuffle'),
            onPressed: () => setState(() => _seed++),
            icon: const Icon(Icons.shuffle, size: 18),
            label: Text(tr('home.random.shuffle')),
          ),
        ),
      ],
    );
  }
}

Widget buildRecentBulkWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  final List<BulkHistoryEntry> entries = snap.recentBulk;
  if (entries.isEmpty) {
    return HomeEmpty(text: tr('home.bulk.empty'));
  }
  final bool canUndo = snap.bulkUndo != null;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (int i = 0; i < entries.take(4).length; i++)
        Builder(builder: (BuildContext context) {
          final BulkHistoryEntry entry = entries[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(entry.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium),
                      Text(
                        tr('home.bulk.line', <String, String>{
                          'value1': '${entry.count}',
                          'value2': timeAgo(entry.at),
                        }),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (i == 0 && canUndo)
                  TextButton(
                    key: const ValueKey<String>('home-bulk-undo'),
                    onPressed: () async {
                      final bool done = await LastBulkUndo.run();
                      if (context.mounted) {
                        homeSnack(
                            context,
                            done
                                ? tr('home.bulk.undone')
                                : tr('home.bulk.nothing_to_undo'));
                      }
                      await view.onChanged();
                    },
                    child: Text(tr('home.bulk.undo')),
                  ),
              ],
            ),
          );
        }),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => BulkHistoryScreen.open(context),
          child: Text(tr('home.bulk.open')),
        ),
      ),
    ],
  );
}

Widget buildQuickAddWidget(
    BuildContext context, HomeSnapshot snap, HomeView view) {
  return _QuickAdd(snap: snap, view: view);
}

class _QuickAdd extends StatefulWidget {
  const _QuickAdd({required this.snap, required this.view});

  final HomeSnapshot snap;
  final HomeView view;

  @override
  State<_QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends State<_QuickAdd> {
  final TextEditingController _link = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _ok = true;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final String text = _link.text.trim();
    if (text.isEmpty || _busy) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final service = scope.syncService;
    if (service == null) {
      setState(() {
        _message = tr('home.quick_add.sync_off');
        _ok = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final Work? work = await service.addByLink(text);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        if (work == null) {
          _message = tr('home.quick_add.not_found');
          _ok = false;
        } else {
          _message = tr(
              'home.quick_add.added', <String, String>{'value1': work.title});
          _ok = true;
          _link.clear();
          scope.libraryRevision.value++;
        }
      });
      await widget.view.onChanged();
    } on Ao3RateLimited {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = tr('home.quick_add.rate_limited');
          _ok = false;
        });
      }
    } on Ao3NeedsSignIn {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = tr('home.quick_add.needs_sign_in');
          _ok = false;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = tr('home.quick_add.failed',
              <String, String>{'value1': describeProblem(error).message});
          _ok = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(tr('home.quick_add.note'), style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const ValueKey<String>('home-quick-add-field'),
                controller: _link,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: tr('home.quick_add.hint'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey<String>('home-quick-add-button'),
              onPressed: _busy ? null : _add,
              child: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(tr('home.quick_add.add')),
            ),
          ],
        ),
        if (_message != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            _message!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: _ok ? theme.colorScheme.primary : theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: 4),
        Text(
          tr('home.quick_add.request_note'),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
