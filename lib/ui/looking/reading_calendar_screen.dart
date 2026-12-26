/// Reading calendar: one month at a time, with a mark on every day I read.
/// Tap a day to see which works it was.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/looking/reading_calendar.dart';
import '../../core/looking/reread_store.dart';
import '../../core/models/work.dart';
import '../../core/i18n/strings.dart';

class ReadingCalendarScreen extends StatefulWidget {
  const ReadingCalendarScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const ReadingCalendarScreen(),
      ),
    );
  }

  @override
  State<ReadingCalendarScreen> createState() => _ReadingCalendarScreenState();
}

class _ReadingCalendarScreenState extends State<ReadingCalendarScreen> {
  ReadingCalendar _calendar =
      const ReadingCalendar(<String, List<CalendarEntry>>{});
  bool _loading = true;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    final List<Reread> rereads =
        await RereadStore.fromAppDatabase(scope.database).all();
    final List<ReadingEvent> events =
        await ReadingEventStore.fromAppDatabase(scope.database).all();
    if (!mounted) {
      return;
    }
    setState(() {
      _calendar = ReadingCalendar.build(
        works: works,
        rereads: rereads,
        events: events,
      );
      _loading = false;
    });
  }

  void _move(int months) {
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
    });
  }

  Future<void> _openMonth() async {
    final DateTime? chosen = await showDatePicker(
      context: context,
      initialDate: _month,
      firstDate: DateTime(1990),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
      helpText: tr('screen.looking.reading.calendar.screen.go_to_month'),
    );
    if (chosen != null && mounted) {
      setState(() => _month = DateTime(chosen.year, chosen.month));
    }
  }

  void _showDay(DateTime day) {
    final List<CalendarEntry> entries = _calendar.on(day);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        final ThemeData theme = Theme.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  DateFormat.yMMMMEEEEd().format(day),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (entries.isEmpty)
                  Text(
                    tr('screen.looking.reading.calendar.screen.no_reading_on_this_day'),
                    style: theme.textTheme.bodyMedium,
                  )
                else
                  ...entries.map(
                    (CalendarEntry entry) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.title),
                      subtitle: Text(entry.sourceLabel),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DateFormat title = DateFormat.yMMMM();
    final int daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final int firstWeekday =
        DateTime(_month.year, _month.month, 1).weekday; // Monday is 1.
    final Map<DateTime, List<CalendarEntry>> marked =
        _calendar.month(_month.year, _month.month);

    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.organize.calendar'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        IconButton(
                          key: const ValueKey<String>('month-back'),
                          onPressed: () => _move(-1),
                          tooltip: tr(
                              'screen.looking.reading.calendar.screen.the_month_before'),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Expanded(
                          child: InkWell(
                            onTap: _openMonth,
                            child: Text(
                              title.format(_month),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey<String>('month-forward'),
                          onPressed: () => _move(1),
                          tooltip: tr(
                              'screen.looking.reading.calendar.screen.the_month_after'),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                          'screen.looking.reading.calendar.screen.value1_days_with_reading_this_month',
                          <String, String>{
                            'value1':
                                '${_calendar.dayCount(_month.year, _month.month)}'
                          }),
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        for (final String day in <String>[
                          tr('screen.looking.reading.calendar.screen.mon'),
                          tr('screen.looking.reading.calendar.screen.tue'),
                          tr('screen.looking.reading.calendar.screen.wed'),
                          tr('screen.looking.reading.calendar.screen.thu'),
                          tr('screen.looking.reading.calendar.screen.fri'),
                          tr('screen.looking.reading.calendar.screen.sat'),
                          tr('screen.looking.reading.calendar.screen.sun'),
                        ])
                          Expanded(
                            child: Text(
                              day,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    GridView.count(
                      crossAxisCount: 7,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      childAspectRatio: 0.9,
                      children: <Widget>[
                        for (int blank = 1; blank < firstWeekday; blank++)
                          const SizedBox.shrink(),
                        for (int day = 1; day <= daysInMonth; day++)
                          _dayCell(
                            theme,
                            DateTime(_month.year, _month.month, day),
                            (marked[DateTime(_month.year, _month.month, day)] ??
                                    const <CalendarEntry>[])
                                .length,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      tr('screen.looking.reading.calendar.screen.day_has_mark_when_you_started'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _dayCell(ThemeData theme, DateTime day, int count) {
    final bool hasReading = count > 0;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: hasReading
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: ValueKey<String>('day-${dayKey(day)}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => _showDay(day),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    '${day.day}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: hasReading
                          ? theme.colorScheme.onPrimaryContainer
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (hasReading)
                    Text(
                      '$count',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
