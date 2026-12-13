/// WIP Tracker: how often a work updates, when the next part is due, and which
/// days carried an update this month.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/main_screens/wip_tracker.dart';
import '../../core/models/work.dart';
import '../common/report_widgets.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class WipTrackerScreen extends StatefulWidget {
  const WipTrackerScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const WipTrackerScreen(),
    ));
  }

  @override
  State<WipTrackerScreen> createState() => _WipTrackerScreenState();
}

class _WipTrackerScreenState extends State<WipTrackerScreen> {
  List<WipInfo> _wips = <WipInfo>[];
  List<Work> _all = <Work>[];
  bool _loading = true;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) {
      _load();
    }
  }

  Future<void> _load() async {
    final List<Work> all = await AppScope.of(context).workDao.all();
    final List<WipInfo> wips = trackedWips(all, today: DateTime.now());
    if (!mounted) {
      return;
    }
    setState(() {
      _all = all;
      _wips = wips;
      _loading = false;
    });
  }

  void _shiftMonth(int months) {
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ReportScaffold(
        title: tr('main.wip.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    final Set<int> days = updateDaysInMonth(_all, _month.year, _month.month);
    return ReportScaffold(
      title: tr('main.wip.title'),
      child: Column(
        children: <Widget>[
          SectionCard(
            title: tr('screen.wip.wip.tracker.screen.updates_in_value1',
                <String, String>{'value1': DateFormat.yMMMM().format(_month)}),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: tr('screen.wip.wip.tracker.screen.earlier_month'),
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: tr('screen.wip.wip.tracker.screen.later_month'),
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            children: <Widget>[
              Semantics(
                label: days.isEmpty
                    ? tr(
                        'screen.wip.wip.tracker.screen.no_update_days_this_month')
                    : tr(
                        'screen.wip.wip.tracker.screen.update_days_this_month_value1',
                        <String, String>{
                            'value1': (days.toList()..sort()).join(', ')
                          }),
                child: ExcludeSemantics(
                  child: _MonthGrid(
                    month: _month,
                    markedDays: days,
                  ),
                ),
              ),
            ],
          ),
          if (_wips.isEmpty)
            SectionCard(
              title: tr('screen.wip.wip.tracker.screen.fics_in_progress'),
              children: <Widget>[
                EmptyLine(tr(
                    'screen.wip.wip.tracker.screen.nothing_to_follow_right_now')),
              ],
            )
          else
            for (final WipInfo info in _wips)
              SectionCard(
                title: info.work.title,
                note: info.work.authorLine,
                trailing: TextButton(
                  onPressed: () async {
                    if (info.work.id == null) {
                      return;
                    }
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (BuildContext context) =>
                          WorkDetailScreen(workId: info.work.id!),
                    ));
                    await _load();
                  },
                  child: Text(tr('common.open')),
                ),
                children: <Widget>[
                  FigureRow(
                    label: tr('screen.wip.wip.tracker.screen.last_update'),
                    value: info.lastUpdate == null
                        ? tr(
                            'screen.reading.currently.reading.screen.not_recorded')
                        : shortDate(info.lastUpdate!),
                    note: info.weekdayLabel,
                  ),
                  FigureRow(
                    label: tr('screen.wip.wip.tracker.screen.between_chapters'),
                    value: tr('screen.wip.wip.tracker.screen.about_value1_days',
                        <String, String>{'value1': '${info.gapDays}'}),
                    note: info.estimated
                        ? tr('screen.wip.wip.tracker.screen.estimate')
                        : null,
                  ),
                  FigureRow(
                    label: tr('screen.wip.wip.tracker.screen.next_expected'),
                    value: info.nextExpected == null
                        ? tr('screen.wip.wip.tracker.screen.not_known')
                        : shortDate(info.nextExpected!),
                    note: info.daysLate > 0
                        ? tr('screen.wip.wip.tracker.screen.value1_days_late',
                            <String, String>{'value1': '${info.daysLate}'})
                        : null,
                  ),
                  FigureRow(
                    label: tr('screen.wip.wip.tracker.screen.overdue'),
                    value: info.overdue
                        ? tr('screen.work.work.review.card.yes')
                        : tr('screen.work.work.review.card.no'),
                  ),
                ],
              ),
        ],
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.markedDays});

  final DateTime month;
  final Set<int> markedDays;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final int firstWeekday =
        DateTime(month.year, month.month, 1).weekday; // 1 is Monday.
    final List<Widget> cells = <Widget>[
      for (final String name in <String>[
        tr('screen.looking.reading.calendar.screen.mon'),
        tr('screen.looking.reading.calendar.screen.tue'),
        tr('screen.looking.reading.calendar.screen.wed'),
        tr('screen.looking.reading.calendar.screen.thu'),
        tr('screen.looking.reading.calendar.screen.fri'),
        tr('screen.looking.reading.calendar.screen.sat'),
        tr('screen.looking.reading.calendar.screen.sun')
      ])
        Center(
          child: Text(name, style: theme.textTheme.bodySmall),
        ),
      for (int i = 1; i < firstWeekday; i++) const SizedBox.shrink(),
      for (int day = 1; day <= daysInMonth; day++)
        Center(
          child: Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: markedDays.contains(day)
                ? BoxDecoration(
                    color: theme.colorScheme.primary,
                    shape: BoxShape.circle,
                  )
                : null,
            child: Text(
              '$day',
              style: theme.textTheme.bodySmall?.copyWith(
                color: markedDays.contains(day)
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurface,
                fontWeight: markedDays.contains(day) ? FontWeight.w700 : null,
              ),
            ),
          ),
        ),
    ];
    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: cells,
    );
  }
}
