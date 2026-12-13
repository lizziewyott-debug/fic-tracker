/// The Dashboard: the year so far, at a glance.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/main_screens/dashboard_stats.dart';
import '../../core/main_screens/goals.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/reading/up_next_store.dart';
import '../common/report_widgets.dart';
import '../reader/reader_screen.dart';
import '../work/work_detail_screen.dart';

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
  List<Work> _queue = const <Work>[];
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
        SnackBar(content: Text('${work.title} is no longer in Up next.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final DashboardFigures? figures = _figures;
    if (_loading || figures == null) {
      return const ReportScaffold(
        title: 'Dashboard',
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final int maxMonth = figures.months
        .fold<int>(0, (int m, MonthWords w) => w.words > m ? w.words : m);
    return ReportScaffold(
      title: 'Dashboard',
      child: Column(
        children: <Widget>[
          SectionCard(
            title: 'Up next',
            note: _queue.isEmpty
                ? 'A short queue of what you mean to read soon. Add a fic '
                    'from its page.'
                : 'Drag a fic to change the order.',
            children: <Widget>[
              if (_queue.isEmpty)
                const EmptyLine(
                  'Nothing in Up next yet. Open a fic and choose "Add to Up '
                  'next".',
                )
              else ...<Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    key: const ValueKey<String>('dashboard-continue'),
                    onPressed: () =>
                        ReaderScreen.open(context, _queue.first.id!),
                    icon: const Icon(Icons.chrome_reader_mode_outlined),
                    label: const Text('Continue reading'),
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
                          tooltip: 'Remove ${work.title} from Up next',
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
            title: 'This year, ${figures.year}',
            note: 'Based on ${count(figures.finished)} finished fics.',
            children: <Widget>[
              FigureRow(
                label: 'Stories read',
                value: count(figures.finished),
              ),
              FigureRow(
                label: 'Words read',
                value: count(figures.wordsRead),
                note: 'Goal ${count(figures.goalWords)}',
              ),
              FigureRow(
                label: 'Chapters read',
                value: count(figures.chaptersRead),
              ),
              FigureRow(
                label: 'Goal reached',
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
            title: 'Words by month',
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
            title: 'Reading now',
            children: <Widget>[
              FigureRow(
                label: 'Reading',
                value: count(figures.currentlyReading),
              ),
              FigureRow(
                label: 'WIPs followed',
                value: count(figures.wipsFollowed),
              ),
              FigureRow(
                label: 'Fandoms this year',
                value: count(figures.fandoms.length),
                note: figures.fandoms.take(3).join(', '),
              ),
              FigureRow(
                label: 'Updates due this week',
                value: count(figures.dueThisWeek.length),
              ),
            ],
          ),
          SectionCard(
            title: 'Status breakdown',
            children: <Widget>[
              for (final StatusCount status in figures.statuses)
                FigureRow(
                  label: status.status.label,
                  value: count(status.count),
                ),
            ],
          ),
          // Stage 4 adds the "Newly deleted" list here. Stage 2 adds "On this
          // day". Nothing is shown until those stages are built, so this space
          // stays empty and never shows made-up numbers.
          const SectionCard(
            title: 'Newly deleted',
            note: 'Not built yet. Nothing here until stage 4 of the plan.',
            children: <Widget>[
              EmptyLine('No deleted fics to show.'),
            ],
          ),
          const SectionCard(
            title: 'On this day',
            note: 'Not built yet. Nothing here until stage 2 of the plan.',
            children: <Widget>[
              EmptyLine('No reading from this day in past years.'),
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
