/// Stage 10: the reading calendar, rereads, the year in review and badges.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/org/org_store.dart';
import '../../core/i18n/strings.dart';

/// Opens the looking back screen.
class LookingBackScreen extends StatefulWidget {
  const LookingBackScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
            builder: (BuildContext _) => const LookingBackScreen()),
      );

  @override
  State<LookingBackScreen> createState() => _LookingBackScreenState();
}

class _LookingBackScreenState extends State<LookingBackScreen> {
  final GlobalKey _cardKey = GlobalKey();
  late OrgStore _store;
  int _year = DateTime.now().year;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  YearReview? _review;
  Map<DateTime, ReadingDay> _days = const <DateTime, ReadingDay>{};
  List<Map<String, Object?>> _rereads = const <Map<String, Object?>>[];
  Map<int, Work> _works = const <int, Work>{};
  int _streak = 0;
  bool _badges = true;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store =
        OrgStore(AppScope.of(context).database, AppScope.of(context).workDao);
    if (_loading) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final YearReview review = await _store.review(_year);
    final Map<DateTime, ReadingDay> days = await _store.readingDays(months: 24);
    final List<Map<String, Object?>> rereads = await _store.rereads();
    final List<Work> all = await scope.workDao.all();
    final int streak = await _store.streak();
    final String? badges = await scope.settingsDao.read(OrgStore.badgesKey);
    if (!mounted) {
      return;
    }
    setState(() {
      _review = review;
      _days = days;
      _rereads = rereads;
      _works = <int, Work>{
        for (final Work work in all)
          if (work.id != null) work.id!: work,
      };
      _streak = streak;
      _badges = badges != '0';
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('settings.organize.lookingBack')),
        actions: <Widget>[
          IconButton(
            tooltip: tr(
                'screen.looking.looking.back.screen.save_the_year_card_as_picture'),
            onPressed: _savePicture,
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                RepaintBoundary(key: _cardKey, child: _reviewCard()),
                const SizedBox(height: 16),
                _calendarCard(),
                const SizedBox(height: 16),
                _rereadCard(),
                const SizedBox(height: 16),
                _badgeCard(),
                const SizedBox(height: 24),
              ],
            ),
    );
  }

  Widget _reviewCard() {
    final YearReview review = _review!;
    final ThemeData theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(tr('screen.looking.looking.back.screen.my_year_in_reading'),
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            DropdownButton<int>(
              value: _year,
              underline: const SizedBox.shrink(),
              items: <DropdownMenuItem<int>>[
                for (int y = DateTime.now().year;
                    y >= DateTime.now().year - 5;
                    y--)
                  DropdownMenuItem<int>(value: y, child: Text('$y')),
              ],
              onChanged: (int? value) async {
                if (value == null) {
                  return;
                }
                setState(() {
                  _year = value;
                  _loading = true;
                });
                await _load();
              },
            ),
            const SizedBox(height: 8),
            if (review.isEmpty)
              Text(tr(
                  'screen.looking.looking.back.screen.no_finished_fics_in_this_year'))
            else ...<Widget>[
              _line('${review.finished}',
                  tr('screen.looking.looking.back.screen.fics_finished')),
              _line('${review.words}',
                  tr('screen.looking.looking.back.screen.words_read')),
              _line('${review.daysRead}',
                  tr('screen.looking.looking.back.screen.days_with_reading')),
              _line('${review.rereads}',
                  tr('screen.looking.looking.back.screen.rereads_finished')),
              if (review.longestTitle.isNotEmpty)
                _line(
                    review.longestTitle,
                    tr('screen.looking.looking.back.screen.longest_value1_words',
                        <String, String>{'value1': '${review.longestWords}'})),
              if (review.topFandoms.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(tr('screen.looking.looking.back.screen.top_fandoms'),
                    style: theme.textTheme.titleSmall),
                for (final MapEntry<String, int> e in review.topFandoms)
                  Text(tr('screen.app.value1_value2', <String, String>{
                    'value1': '${e.value}',
                    'value2': e.key
                  })),
              ],
              if (review.topPairings.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(tr('screen.looking.looking.back.screen.top_pairings'),
                    style: theme.textTheme.titleSmall),
                for (final MapEntry<String, int> e in review.topPairings)
                  Text(tr('screen.app.value1_value2', <String, String>{
                    'value1': '${e.value}',
                    'value2': e.key
                  })),
              ],
              if (review.topAuthors.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(tr('screen.looking.looking.back.screen.top_authors'),
                    style: theme.textTheme.titleSmall),
                for (final MapEntry<String, int> e in review.topAuthors)
                  Text(tr('screen.app.value1_value2', <String, String>{
                    'value1': '${e.value}',
                    'value2': e.key
                  })),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _line(String value, String label) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(tr('screen.looking.looking.back.screen.value1_value2',
            <String, String>{'value1': value, 'value2': label})),
      );

  Future<void> _savePicture() async {
    final RenderObject? object = _cardKey.currentContext?.findRenderObject();
    if (object is! RenderRepaintBoundary) {
      return;
    }
    final ui.Image image = await object.toImage(pixelRatio: 2);
    final ByteData? bytes =
        await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null || !mounted) {
      return;
    }
    final Directory folder =
        Directory('${AppScope.of(context).rootFolder}/pictures');
    await folder.create(recursive: true);
    final File file = File('${folder.path}/year-$_year.png');
    await file.writeAsBytes(bytes.buffer.asUint8List());
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(tr('screen.looking.looking.back.screen.saved_to_value1',
              <String, String>{'value1': file.path}))),
    );
  }

  // ---------------------------------------------------------------- calendar

  Widget _calendarCard() {
    final DateTime first = DateTime(_month.year, _month.month, 1);
    final int daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final int lead = (first.weekday + 6) % 7; // Monday first.
    final List<Widget> cells = <Widget>[
      for (int i = 0; i < lead; i++) const SizedBox.shrink(),
      for (int day = 1; day <= daysInMonth; day++)
        _dayCell(DateTime(_month.year, _month.month, day)),
    ];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                IconButton(
                  tooltip:
                      tr('screen.looking.looking.back.screen.month_before'),
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(
                    () => _month = DateTime(_month.year, _month.month - 1),
                  ),
                ),
                Expanded(
                  child: Text(
                    tr(
                        'screen.looking.looking.back.screen.value1_value2',
                        <String, String>{
                          'value1': _monthLabel(_month),
                          'value2': '${_month.year}'
                        }),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: tr('screen.looking.looking.back.screen.month_after'),
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(
                    () => _month = DateTime(_month.year, _month.month + 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                for (final String name in const <String>[
                  'M', 'T', 'W', 'T', 'F', 'S', 'S', //
                ])
                  Expanded(
                    child: Center(
                      child: Text(name,
                          style: Theme.of(context).textTheme.labelSmall),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Table(
              children: <TableRow>[
                for (int row = 0; row * 7 < cells.length; row++)
                  TableRow(
                    children: <Widget>[
                      for (int col = 0; col < 7; col++)
                        if (row * 7 + col < cells.length)
                          cells[row * 7 + col]
                        else
                          const SizedBox.shrink(),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(tr(
                'screen.looking.looking.back.screen.filled_square_means_you_read_that',
                <String, String>{
                  'value1': _streak > 0
                      ? tr(
                          'screen.looking.looking.back.screen.your_streak_value1_day_value2',
                          <String, String>{
                              'value1': '$_streak',
                              'value2': _streak == 1 ? '' : 's'
                            })
                      : ''
                })),
          ],
        ),
      ),
    );
  }

  static String _monthLabel(DateTime month) => <String>[
        tr('screen.looking.looking.back.screen.january'),
        tr('screen.looking.looking.back.screen.february'),
        tr('screen.looking.looking.back.screen.march'),
        tr('screen.looking.looking.back.screen.april'),
        tr('screen.looking.looking.back.screen.may'),
        tr('screen.looking.looking.back.screen.june'), //
        tr('screen.looking.looking.back.screen.july'),
        tr('screen.looking.looking.back.screen.august'),
        tr('screen.looking.looking.back.screen.september'),
        tr('screen.looking.looking.back.screen.october'),
        tr('screen.looking.looking.back.screen.november'),
        tr('screen.looking.looking.back.screen.december'),
      ][month.month - 1];

  Widget _dayCell(DateTime day) {
    final ReadingDay? info = _days[day];
    final ThemeData theme = Theme.of(context);
    final bool today = day.year == DateTime.now().year &&
        day.month == DateTime.now().month &&
        day.day == DateTime.now().day;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: info == null
              ? null
              : info.finished > 0
                  ? theme.colorScheme.primary
                  : theme.colorScheme.primaryContainer,
          border: today ? Border.all(color: theme.colorScheme.primary) : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: SizedBox(
          height: 34,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text('${day.day}', style: theme.textTheme.labelSmall),
              if (info != null)
                Icon(
                  info.finished > 0 ? Icons.star : Icons.square,
                  size: 10,
                  semanticLabel: info.finished > 0
                      ? tr('screen.looking.looking.back.screen.finished_fic')
                      : 'read',
                  color: info.finished > 0
                      ? theme.colorScheme.onPrimary
                      : theme.colorScheme.onPrimaryContainer,
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- rereads

  Widget _rereadCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(tr('settings.organize.rereads'),
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                TextButton.icon(
                  onPressed: _addReread,
                  icon: const Icon(Icons.add),
                  label: Text(tr('screen.common.quick.add.dialog.add')),
                ),
              ],
            ),
            if (_rereads.isEmpty)
              Text(tr('screen.looking.looking.back.screen.no_rereads_yet'))
            else
              for (final Map<String, Object?> row in _rereads.take(30))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(_titleOf(row)),
                  subtitle: Text(_rereadLine(row)),
                  trailing: IconButton(
                    tooltip: tr(
                        'screen.looking.looking.back.screen.remove_this_reread'),
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      await _store.deleteReread(row['id']! as int);
                      await _load();
                    },
                  ),
                ),
          ],
        ),
      ),
    );
  }

  String _titleOf(Map<String, Object?> row) {
    final Work? work = _works[row['work_id']];
    return work?.title ??
        tr('screen.looking.looking.back.screen.fic_you_no_longer_have');
  }

  String _rereadLine(Map<String, Object?> row) {
    final List<String> parts = <String>[];
    final Object? started = row['started_at'];
    final Object? finished = row['finished_at'];
    if (started is int) {
      parts.add(tr(
          'screen.looking.looking.back.screen.started_value1', <String, String>{
        'value1': _date(DateTime.fromMillisecondsSinceEpoch(started))
      }));
    }
    if (finished is int) {
      parts.add(tr(
          'screen.looking.looking.back.screen.finished_value1',
          <String, String>{
            'value1': _date(DateTime.fromMillisecondsSinceEpoch(finished))
          }));
    }
    final Object? rating = row['personal_rating'];
    if (rating is int && rating > 0) {
      parts.add(tr('screen.looking.looking.back.screen.value1_of_10',
          <String, String>{'value1': '$rating'}));
    }
    final Object? thoughts = row['thoughts'];
    if (thoughts is String && thoughts.isNotEmpty) {
      parts.add(thoughts);
    }
    return parts.isEmpty
        ? tr('screen.looking.looking.back.screen.no_dates')
        : parts.join(' · ');
  }

  static String _date(DateTime when) =>
      '${when.day.toString().padLeft(2, '0')}/${when.month.toString().padLeft(2, '0')}/${when.year}';

  Future<void> _addReread() async {
    final List<Work> all = await AppScope.of(context).workDao.all();
    if (!mounted) {
      return;
    }
    final List<Work> finished = <Work>[
      for (final Work work in all)
        if (work.id != null) work,
    ]..sort((Work a, Work b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final _RereadDraft? draft = await showDialog<_RereadDraft>(
      context: context,
      builder: (BuildContext _) => _RereadDialog(works: finished),
    );
    if (draft == null) {
      return;
    }
    await _store.addReread(
      draft.workId,
      startedAt: draft.startedAt,
      finishedAt: draft.finishedAt,
      rating: draft.rating,
      thoughts: draft.thoughts,
    );
    await _load();
  }

  // ------------------------------------------------------------------ badges

  Widget _badgeCard() {
    final bool hasStreak = _streak >= 3;
    final bool hasHundred = (_review?.finished ?? 0) >= 10;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(tr('settings.organize.badges'),
                style: Theme.of(context).textTheme.titleMedium),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _badges,
              onChanged: (bool value) async {
                await AppScope.of(context)
                    .settingsDao
                    .write(OrgStore.badgesKey, value ? '1' : '0');
                if (!mounted) {
                  return;
                }
                setState(() => _badges = value);
              },
              title: Text(
                  tr('screen.looking.badges.screen.show_streaks_and_badges')),
              subtitle: Text(tr(
                  'screen.looking.looking.back.screen.turn_this_off_to_hide_them')),
            ),
            if (_badges) ...<Widget>[
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  Chip(
                    avatar: const Icon(Icons.local_fire_department_outlined,
                        size: 18),
                    label: Text(_streak > 0
                        ? tr(
                            'screen.looking.looking.back.screen.value1_day_streak',
                            <String, String>{'value1': '$_streak'})
                        : tr('screen.looking.looking.back.screen.no_streak')),
                  ),
                  if (hasStreak)
                    Chip(
                      avatar:
                          const Icon(Icons.military_tech_outlined, size: 18),
                      label: Text(tr(
                          'screen.looking.looking.back.screen.three_days_in_row')),
                    ),
                  if (hasHundred) ...<Widget>[
                    Chip(
                      avatar: const Icon(Icons.auto_stories_outlined, size: 18),
                      label: Text(tr(
                          'screen.looking.looking.back.screen.ten_fics_in_year')),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RereadDraft {
  const _RereadDraft({
    required this.workId,
    this.startedAt,
    this.finishedAt,
    this.rating,
    this.thoughts,
  });

  final int workId;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final int? rating;
  final String? thoughts;
}

class _RereadDialog extends StatefulWidget {
  const _RereadDialog({required this.works});

  final List<Work> works;

  @override
  State<_RereadDialog> createState() => _RereadDialogState();
}

class _RereadDialogState extends State<_RereadDialog> {
  Work? _work;
  DateTime? _started;
  DateTime? _finished;
  int? _rating;
  final TextEditingController _thoughts = TextEditingController();

  Future<void> _pickDate({required bool start}) async {
    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked == null) {
      return;
    }
    setState(() {
      if (start) {
        _started = picked;
      } else {
        _finished = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: Text(tr('screen.looking.looking.back.screen.reread')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            DropdownButtonFormField<Work>(
              initialValue: _work,
              isExpanded: true,
              decoration: InputDecoration(
                  labelText: tr('screen.looking.looking.back.screen.fic')),
              items: <DropdownMenuItem<Work>>[
                for (final Work work in widget.works)
                  DropdownMenuItem<Work>(
                    value: work,
                    child: Text(work.title, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (Work? value) => setState(() => _work = value),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: <Widget>[
                OutlinedButton(
                  onPressed: () => _pickDate(start: true),
                  child: Text(_started == null
                      ? tr('screen.looking.looking.back.screen.started')
                      : tr('screen.looking.looking.back.screen.started_on')),
                ),
                OutlinedButton(
                  onPressed: () => _pickDate(start: false),
                  child: Text(_finished == null
                      ? tr('screen.looking.looking.back.screen.finished')
                      : tr('screen.looking.looking.back.screen.finished_on')),
                ),
              ],
            ),
            if (_started != null || _finished != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() {
                    _started = null;
                    _finished = null;
                  }),
                  child: Text(
                      tr('screen.looking.looking.back.screen.clear_dates')),
                ),
              ),
            const SizedBox(height: 8),
            Text(tr('screen.bulk.bulk.bar.my_rating'),
                style: theme.textTheme.labelLarge),
            Row(
              children: <Widget>[
                Expanded(
                  child: Slider(
                    value: (_rating ?? 0).toDouble(),
                    max: 10,
                    divisions: 10,
                    label: '${_rating ?? 0}',
                    onChanged: (double value) =>
                        setState(() => _rating = value.round()),
                  ),
                ),
                Text('${_rating ?? 0}'),
              ],
            ),
            TextField(
              controller: _thoughts,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                  labelText: tr(
                      'screen.looking.looking.back.screen.thoughts_only_you_see_these')),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('common.cancel'))),
        FilledButton(
          onPressed: _work?.id == null
              ? null
              : () => Navigator.pop(
                  context,
                  _RereadDraft(
                    workId: _work!.id!,
                    startedAt: _started,
                    finishedAt: _finished,
                    rating: (_rating ?? 0) == 0 ? null : _rating,
                    thoughts: _thoughts.text,
                  )),
          child: Text(tr('screen.looking.looking.back.screen.save_reread')),
        ),
      ],
    );
  }
}
