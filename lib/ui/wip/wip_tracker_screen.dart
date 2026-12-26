/// WIP Tracker: update timing, snooze, mute and a "possibly on hiatus" mark.
///
/// These choices are kept only in this app. Nothing here changes a work's AO3
/// status and nothing is sent to AO3.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/main_screens/wip_tracker.dart';
import '../../core/models/work.dart';
import '../common/report_widgets.dart';
import '../work/work_detail_screen.dart';

enum _WipAction {
  snooze7,
  snooze30,
  snooze90,
  mute,
  markHiatus,
  notHiatus,
  useDayLimit,
}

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
  Map<int, WipMark> _marks = <int, WipMark>{};
  int _hiatusDays = kDefaultWipHiatusDays;
  WipMarkStore? _store;
  bool _loading = true;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = WipMarkStore(AppScope.of(context).settingsDao);
      _load();
    }
  }

  Future<void> _load() async {
    final List<Work> all = await AppScope.of(context).workDao.all();
    final Map<int, WipMark> marks = await _store!.loadAll();
    final int hiatusDays = await _store!.loadHiatusDays();
    final List<WipInfo> wips = trackedWips(all, today: DateTime.now());
    if (!mounted) {
      return;
    }
    setState(() {
      _all = all;
      _wips = wips;
      _marks = marks;
      _hiatusDays = hiatusDays;
      _loading = false;
    });
  }

  void _shiftMonth(int months) {
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
    });
  }

  Future<void> _changeMark(
    int workId,
    WipMark Function(WipMark mark) change,
  ) async {
    final WipMark current = _marks[workId] ?? const WipMark();
    await _store!.setMark(workId, change(current));
    await _load();
  }

  Future<void> _onAction(int workId, _WipAction action) async {
    switch (action) {
      case _WipAction.snooze7:
        await _changeMark(
          workId,
          (WipMark m) => m.copyWith(
            snoozedUntil: DateTime.now().add(const Duration(days: 7)),
          ),
        );
      case _WipAction.snooze30:
        await _changeMark(
          workId,
          (WipMark m) => m.copyWith(
            snoozedUntil: DateTime.now().add(const Duration(days: 30)),
          ),
        );
      case _WipAction.snooze90:
        await _changeMark(
          workId,
          (WipMark m) => m.copyWith(
            snoozedUntil: DateTime.now().add(const Duration(days: 90)),
          ),
        );
      case _WipAction.mute:
        await _changeMark(workId, (WipMark m) => m.copyWith(muted: true));
      case _WipAction.markHiatus:
        await _changeMark(
            workId, (WipMark m) => m.copyWith(possibleHiatus: true));
      case _WipAction.notHiatus:
        await _changeMark(
            workId, (WipMark m) => m.copyWith(possibleHiatus: false));
      case _WipAction.useDayLimit:
        await _changeMark(
            workId, (WipMark m) => m.copyWith(clearPossibleHiatus: true));
    }
  }

  Future<void> _openWork(int workId) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => WorkDetailScreen(workId: workId),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ReportScaffold(
        title: tr('main.wip.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    final DateTime today = DateTime.now();
    final WipArrangement arranged = arrangeWips(
      _wips,
      _marks,
      today: today,
      hiatusDays: _hiatusDays,
    );
    final Set<int> days = updateDaysInMonth(_all, _month.year, _month.month);
    final List<int> choices = <int>[
      ...kWipHiatusDayChoices,
      if (!kWipHiatusDayChoices.contains(_hiatusDays)) _hiatusDays,
    ]..sort();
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
          SectionCard(
            title: tr('wip.hiatus.setting_title'),
            note: tr('wip.hiatus.setting_note'),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(tr('wip.hiatus.after_days')),
                  ),
                  DropdownButton<int>(
                    key: const ValueKey<String>('wip-hiatus-days'),
                    value: _hiatusDays,
                    items: <DropdownMenuItem<int>>[
                      for (final int days in choices)
                        DropdownMenuItem<int>(
                          value: days,
                          child: Text('$days'),
                        ),
                    ],
                    onChanged: (int? value) async {
                      if (value == null) {
                        return;
                      }
                      await _store!.saveHiatusDays(value);
                      if (!mounted) {
                        return;
                      }
                      setState(() => _hiatusDays = value);
                    },
                  ),
                ],
              ),
            ],
          ),
          if (arranged.active.isEmpty)
            SectionCard(
              title: tr('screen.wip.wip.tracker.screen.fics_in_progress'),
              children: <Widget>[
                EmptyLine(tr(
                    'screen.wip.wip.tracker.screen.nothing_to_follow_right_now')),
              ],
            )
          else
            for (final WipDisplay display in arranged.active)
              _ActiveWipCard(
                display: display,
                onOpen: display.info.work.id == null
                    ? null
                    : () => _openWork(display.info.work.id!),
                onAction: display.info.work.id == null
                    ? null
                    : (_WipAction action) =>
                        _onAction(display.info.work.id!, action),
              ),
          if (arranged.snoozed.isNotEmpty) ...<Widget>[
            SectionCard(
              title: tr('wip.section.snoozed'),
              children: <Widget>[
                for (final WipDisplay display in arranged.snoozed)
                  _MarkedWipRow(
                    title: display.info.work.title,
                    note: display.mark.snoozedUntil == null
                        ? tr('wip.section.snoozed')
                        : tr('wip.snoozed_until_value1', <String, String>{
                            'value1': shortDate(display.mark.snoozedUntil!),
                          }),
                    buttonKey:
                        ValueKey<String>('wip-wake-${display.info.work.id}'),
                    buttonLabel: tr('wip.action.wake'),
                    onPressed: display.info.work.id == null
                        ? null
                        : () => _changeMark(
                              display.info.work.id!,
                              (WipMark m) => m.copyWith(clearSnooze: true),
                            ),
                  ),
              ],
            ),
          ],
          if (arranged.muted.isNotEmpty) ...<Widget>[
            SectionCard(
              title: tr('wip.section.muted'),
              children: <Widget>[
                for (final WipDisplay display in arranged.muted)
                  _MarkedWipRow(
                    title: display.info.work.title,
                    note: display.info.work.authorLine,
                    buttonKey:
                        ValueKey<String>('wip-unmute-${display.info.work.id}'),
                    buttonLabel: tr('wip.action.unmute'),
                    onPressed: display.info.work.id == null
                        ? null
                        : () => _changeMark(
                              display.info.work.id!,
                              (WipMark m) => m.copyWith(muted: false),
                            ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ActiveWipCard extends StatelessWidget {
  const _ActiveWipCard({
    required this.display,
    required this.onOpen,
    required this.onAction,
  });

  final WipDisplay display;
  final VoidCallback? onOpen;
  final ValueChanged<_WipAction>? onAction;

  @override
  Widget build(BuildContext context) {
    final WipInfo info = display.info;
    final WipMark mark = display.mark;
    final ThemeData theme = Theme.of(context);
    final int? id = info.work.id;
    return SectionCard(
      title: info.work.title,
      note: info.work.authorLine,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PopupMenuButton<_WipAction>(
            key: ValueKey<String>('wip-actions-$id'),
            tooltip: tr('wip.action.more'),
            onSelected: onAction,
            itemBuilder: (BuildContext context) => <PopupMenuEntry<_WipAction>>[
              PopupMenuItem<_WipAction>(
                key: const ValueKey<String>('wip-action-snooze-7'),
                value: _WipAction.snooze7,
                child: Text(tr('wip.action.snooze_7')),
              ),
              PopupMenuItem<_WipAction>(
                key: const ValueKey<String>('wip-action-snooze-30'),
                value: _WipAction.snooze30,
                child: Text(tr('wip.action.snooze_30')),
              ),
              PopupMenuItem<_WipAction>(
                key: const ValueKey<String>('wip-action-snooze-90'),
                value: _WipAction.snooze90,
                child: Text(tr('wip.action.snooze_90')),
              ),
              PopupMenuItem<_WipAction>(
                key: const ValueKey<String>('wip-action-mute'),
                value: _WipAction.mute,
                child: Text(tr('wip.action.mute')),
              ),
              if (display.possiblyOnHiatus)
                PopupMenuItem<_WipAction>(
                  key: const ValueKey<String>('wip-action-not-hiatus'),
                  value: _WipAction.notHiatus,
                  child: Text(tr('wip.action.not_hiatus')),
                )
              else
                PopupMenuItem<_WipAction>(
                  key: const ValueKey<String>('wip-action-hiatus'),
                  value: _WipAction.markHiatus,
                  child: Text(tr('wip.action.mark_hiatus')),
                ),
              if (mark.possibleHiatus != null)
                PopupMenuItem<_WipAction>(
                  key: const ValueKey<String>('wip-action-use-limit'),
                  value: _WipAction.useDayLimit,
                  child: Text(tr('wip.action.use_day_limit')),
                ),
            ],
          ),
          TextButton(
            onPressed: onOpen,
            child: Text(tr('common.open')),
          ),
        ],
      ),
      children: <Widget>[
        if (display.possiblyOnHiatus) ...<Widget>[
          Container(
            key: ValueKey<String>('wip-hiatus-label-$id'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.pause_circle_outline, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    display.daysSinceUpdate == null
                        ? tr('wip.hiatus.possibly')
                        : tr(
                            'wip.hiatus.possibly_days_value1', <String, String>{
                            'value1': '${display.daysSinceUpdate}',
                          }),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        FigureRow(
          label: tr('screen.wip.wip.tracker.screen.last_update'),
          value: info.lastUpdate == null
              ? tr('screen.reading.currently.reading.screen.not_recorded')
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
    );
  }
}

class _MarkedWipRow extends StatelessWidget {
  const _MarkedWipRow({
    required this.title,
    required this.note,
    required this.buttonKey,
    required this.buttonLabel,
    required this.onPressed,
  });

  final String title;
  final String note;
  final Key buttonKey;
  final String buttonLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                Text(note, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          TextButton(
            key: buttonKey,
            onPressed: onPressed,
            child: Text(buttonLabel),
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
