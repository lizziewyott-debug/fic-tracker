/// The Dashboard: the year so far, at a glance.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/main_screens/dashboard_stats.dart';
import '../../core/main_screens/goals.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../common/report_widgets.dart';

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
    if (!mounted) {
      return;
    }
    setState(() {
      _figures = figures;
      _loading = false;
    });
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
            title: 'This year, ${figures.year}',
            note: 'Based on ${count(figures.finished)} finished works.',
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
              EmptyLine('No deleted works to show.'),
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
