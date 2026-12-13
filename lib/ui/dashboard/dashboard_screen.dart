/// The Dashboard: the year so far, at a glance.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/main_screens/dashboard_stats.dart';
import '../../core/main_screens/goals.dart';
import '../../core/main_screens/removed_and_days.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/reading/up_next_store.dart';
import '../common/report_widgets.dart';
import '../reader/reader_screen.dart';
import '../work/work_detail_screen.dart';
import 'removed_fics_screen.dart';
import '../../core/i18n/strings.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const DashboardScreen(),
    ));
  }

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DashboardFigures? _figures;
  bool _loading = true;
  List<Work> _queue = <Work>[];
  List<Work> _reading = <Work>[];
  List<RemovedFic> _removed = <RemovedFic>[];
  List<DayMemory> _memories = <DayMemory>[];
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_figures == null) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    final int goal = await GoalsStore(scope.settingsDao).yearWords();
    final int year = DateTime.now().year;
    final DashboardFigures figures = DashboardFigures.of(
      works,
      year: year,
      goalWords: goal,
      today: DateTime.now(),
    );
    final List<UpNextEntry> entries =
        await UpNextStore.fromAppDatabase(scope.database).entries();
    final Map<int, Work> byId = <int, Work>{
      for (final Work work in works)
        if (work.id != null) work.id!: work,
    };
    final List<Work> queue = <Work>[
      for (final UpNextEntry entry in entries)
        if (byId[entry.workId] != null) byId[entry.workId]!,
    ];
    if (!mounted) {
      return;
    }
    setState(() {
      _figures = figures;
      _queue = queue;
      _reading = readingNow(works);
      _removed = RemovedFics.of(works);
      _memories = onThisDay(works, DateTime.now(), limit: 5);
      _loading = false;
    });
  }

  Future<void> _reorderQueue(int oldIndex, int newIndex) async {
    if (_busy) {
      return;
    }
    int at = newIndex;
    if (at > oldIndex) {
      at -= 1;
    }
    final int? id = _queue[oldIndex].id;
    if (id == null) {
      return;
    }
    setState(() => _busy = true);
    final AppScope scope = AppScope.of(context);
    await UpNextStore.fromAppDatabase(scope.database).move(id, at);
    await _load();
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  Future<void> _removeFromQueue(Work work) async {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await UpNextStore.fromAppDatabase(scope.database).remove(id);
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(tr(
                'screen.dashboard.dashboard.screen.value1_is_no_longer_in_up',
                <String, String>{'value1': work.title}))),
      );
    }
  }

  Future<void> _openWork(int workId) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext _) => WorkDetailScreen(workId: workId),
    ));
    if (mounted) {
      await _load();
    }
  }

  /// "7 Apr", without a year, for a short line.
  static String _monthDay(DateTime at) {
    final List<String> months = <String>[
      tr('screen.work.work.format.jan'),
      tr('screen.work.work.format.feb'),
      tr('screen.work.work.format.mar'),
      tr('screen.work.work.format.apr'),
      tr('screen.looking.looking.back.screen.may'),
      tr('screen.work.work.format.jun'),
      tr('screen.work.work.format.jul'),
      tr('screen.work.work.format.aug'),
      tr('screen.work.work.format.sep'),
      tr('screen.work.work.format.oct'),
      tr('screen.work.work.format.nov'),
      tr('screen.work.work.format.dec'),
    ];
    return tr(
        'screen.looking.looking.back.screen.value1_value2', <String, String>{
      'value1': '${at.day}',
      'value2': months[at.month - 1]
    });
  }

  @override
  Widget build(BuildContext context) {
    final DashboardFigures? figures = _figures;
    if (_loading || figures == null) {
      return ReportScaffold(
        title: tr('main.dashboard.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    final int maxMonth = figures.months
        .fold<int>(0, (int m, MonthWords w) => w.words > m ? w.words : m);
    return ReportScaffold(
      title: tr('main.dashboard.title'),
      child: Column(
        children: <Widget>[
          SectionCard(
            title: tr('screen.dashboard.dashboard.screen.up_next'),
            note: _queue.isEmpty
                ? tr(
                    'screen.dashboard.dashboard.screen.short_queue_of_what_you_mean')
                : tr(
                    'screen.dashboard.dashboard.screen.drag_fic_to_change_the_order'),
            children: <Widget>[
              if (_queue.isEmpty)
                EmptyLine(
                  tr('screen.dashboard.dashboard.screen.nothing_in_up_next_yet_open'),
                )
              else ...<Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    key: const ValueKey<String>('dashboard-continue'),
                    onPressed: () =>
                        ReaderScreen.open(context, _queue.first.id!),
                    icon: const Icon(Icons.chrome_reader_mode_outlined),
                    label: Text(tr(
                        'screen.dashboard.dashboard.screen.continue_reading')),
                  ),
                ),
                const SizedBox(height: 8),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: _queue.length,
                  onReorder: _reorderQueue,
                  itemBuilder: (BuildContext context, int index) {
                    final Work work = _queue[index];
                    return Material(
                      key: ValueKey<int>(work.id!),
                      type: MaterialType.transparency,
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const Icon(Icons.drag_handle),
                        ),
                        title: Text(
                          work.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          work.authorLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (BuildContext _) =>
                                  WorkDetailScreen(workId: work.id!),
                            ),
                          );
                          await _load();
                        },
                        trailing: IconButton(
                          tooltip: tr(
                              'screen.dashboard.dashboard.screen.remove_value1_from_up_next',
                              <String, String>{'value1': work.title}),
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => _removeFromQueue(work),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
          SectionCard(
            title: tr('screen.dashboard.dashboard.screen.this_year_value1',
                <String, String>{'value1': '${figures.year}'}),
            note: tr(
                'screen.dashboard.dashboard.screen.based_on_value1_finished_fics',
                <String, String>{'value1': count(figures.finished)}),
            children: <Widget>[
              FigureRow(
                label: tr('screen.dashboard.dashboard.screen.stories_read'),
                value: count(figures.finished),
              ),
              FigureRow(
                label: tr('screen.looking.year.in.review.screen.words_read'),
                value: count(figures.wordsRead),
                note: tr('screen.dashboard.dashboard.screen.goal_value1',
                    <String, String>{'value1': count(figures.goalWords)}),
              ),
              FigureRow(
                label: tr('screen.dashboard.dashboard.screen.chapters_read'),
                value: count(figures.chaptersRead),
              ),
              FigureRow(
                label: tr('screen.dashboard.dashboard.screen.goal_reached'),
                value: '${(figures.goalFraction * 100).round()}%',
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: figures.goalFraction.clamp(0, 1),
                  minHeight: 10,
                ),
              ),
            ],
          ),
          SectionCard(
            title: tr('screen.dashboard.dashboard.screen.words_by_month'),
            children: <Widget>[
              for (final MonthWords month in figures.months)
                MiniBar(
                  label: figures.monthLabels[month.month - 1],
                  value: month.words,
                  max: maxMonth,
                ),
            ],
          ),
          SectionCard(
            title: tr('screen.dashboard.dashboard.screen.reading_now'),
            children: <Widget>[
              FigureRow(
                label: tr('help.reading.topic'),
                value: count(figures.currentlyReading),
              ),
              FigureRow(
                label: tr('screen.dashboard.dashboard.screen.wips_followed'),
                value: count(figures.wipsFollowed),
              ),
              FigureRow(
                label:
                    tr('screen.dashboard.dashboard.screen.fandoms_this_year'),
                value: count(figures.fandoms.length),
                note: figures.fandoms.take(3).join(', '),
              ),
              FigureRow(
                label: tr(
                    'screen.dashboard.dashboard.screen.updates_due_this_week'),
                value: count(figures.dueThisWeek.length),
              ),
              if (_reading.isNotEmpty) ...<Widget>[
                const Divider(height: 16),
                for (final Work work in _reading)
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      key: ValueKey<String>('dashboard-reading-${work.id}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        work.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            work.chaptersTotal == null
                                ? work.authorLine
                                : tr(
                                    'screen.reader.reader.screen.value1_chapter_value2_of_value3',
                                    <String, String>{
                                        'value1': work.authorLine,
                                        'value2': '${work.currentChapter ?? 0}',
                                        'value3': '${work.chaptersTotal}'
                                      }),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: work.progress,
                              minHeight: 5,
                            ),
                          ),
                        ],
                      ),
                      onTap: () => _openWork(work.id!),
                    ),
                  ),
              ],
              if (figures.dueThisWeek.isNotEmpty) ...<Widget>[
                const Divider(height: 16),
                for (final DueUpdate due in figures.dueThisWeek.take(5))
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        due.overdue
                            ? Icons.error_outline
                            : Icons.update_outlined,
                        size: 18,
                      ),
                      title: Text(
                        due.work.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        due.overdue
                            ? tr(
                                'screen.dashboard.dashboard.screen.chapter_was_expected_on_value1',
                                <String, String>{
                                    'value1': _monthDay(due.expected)
                                  })
                            : tr(
                                'screen.dashboard.dashboard.screen.chapter_is_expected_around_value1',
                                <String, String>{
                                    'value1': _monthDay(due.expected)
                                  }),
                      ),
                      onTap: () => _openWork(due.work.id!),
                    ),
                  ),
              ],
            ],
          ),
          SectionCard(
            title: tr('screen.dashboard.dashboard.screen.status_breakdown'),
            children: <Widget>[
              for (final StatusCount status in figures.statuses)
                FigureRow(
                  label: status.status.label,
                  value: count(status.count),
                ),
            ],
          ),
          SectionCard(
            title: tr('screen.dashboard.dashboard.screen.newly_deleted'),
            note: _removed.isEmpty
                ? tr(
                    'screen.dashboard.dashboard.screen.fics_ao3_no_longer_shows_they')
                : tr(
                    'screen.dashboard.dashboard.screen.value1_fics_ao3_no_longer_shows',
                    <String, String>{'value1': count(_removed.length)}),
            trailing: _removed.isEmpty
                ? null
                : TextButton(
                    key: const ValueKey<String>('dashboard-open-removed'),
                    onPressed: () async {
                      await RemovedFicsScreen.open(context);
                      await _load();
                    },
                    child: Text(
                        tr('screen.dashboard.dashboard.screen.see_the_list')),
                  ),
            children: <Widget>[
              if (_removed.isEmpty)
                EmptyLine(tr(
                    'screen.dashboard.dashboard.screen.no_fic_you_saved_is_gone'))
              else
                for (final RemovedFic fic in _removed.take(3))
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      key: ValueKey<String>('dashboard-removed-${fic.work.id}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading:
                          const Icon(Icons.remove_circle_outline, size: 18),
                      title: Text(
                        fic.work.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        fic.removedAt == null
                            ? fic.work.authorLine
                            : tr(
                                'screen.dashboard.dashboard.screen.value1_gone_since_value2',
                                <String, String>{
                                    'value1': fic.work.authorLine,
                                    'value2': _monthDay(fic.removedAt!)
                                  }),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _openWork(fic.work.id!),
                    ),
                  ),
            ],
          ),
          SectionCard(
            title: tr('screen.dashboard.dashboard.screen.on_this_day'),
            note: _memories.isEmpty
                ? tr(
                    'screen.dashboard.dashboard.screen.fics_you_finished_on_this_day')
                : tr(
                    'screen.dashboard.dashboard.screen.fics_you_finished_on_value1_in',
                    <String, String>{'value1': _monthDay(DateTime.now())}),
            children: <Widget>[
              if (_memories.isEmpty)
                EmptyLine(tr(
                    'screen.dashboard.dashboard.screen.no_fic_finished_on_this_day'))
              else
                for (final DayMemory memory in _memories)
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      key: ValueKey<String>(
                          'dashboard-memory-${memory.work.id}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading:
                          const Icon(Icons.auto_stories_outlined, size: 18),
                      title: Text(
                        memory.work.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        tr(
                            'screen.dashboard.dashboard.screen.value1_finished_value2',
                            <String, String>{
                              'value1': memory.whenLabel,
                              'value2': '${memory.finished.year}'
                            }),
                      ),
                      onTap: () => _openWork(memory.work.id!),
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The status labels used above, kept next to the figures for the screen
/// reader.
String dashboardStatusLabel(ReadingStatus status) => status.label;
