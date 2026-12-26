/// Reading plans: a finish day for a fic, and the pace that day asks for.
///
/// The plan only reads the library. It never sends anything to AO3, and a
/// paused plan is never called behind.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/reading/reading_plan.dart';
import '../../theme/palettes.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class ReadingPlanScreen extends StatefulWidget {
  const ReadingPlanScreen({super.key, this.workId});

  /// One fic's plan when set. Every plan when null.
  final int? workId;

  static Future<void> open(BuildContext context, {int? workId}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => ReadingPlanScreen(workId: workId),
      ),
    );
  }

  @override
  State<ReadingPlanScreen> createState() => _ReadingPlanScreenState();
}

class _ReadingPlanScreenState extends State<ReadingPlanScreen> {
  ReadingPlanStore? _store;
  Work? _work;
  ReadingPlan? _plan;
  PlanPace? _pace;
  List<(Work, ReadingPlan, PlanPace)> _plans =
      const <(Work, ReadingPlan, PlanPace)>[];
  bool _loading = true;
  String? _problem;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      final AppScope scope = AppScope.of(context);
      _store = ReadingPlanStore(scope.database, scope.workDao);
      _load();
    }
  }

  Future<void> _load() async {
    final ReadingPlanStore store = _store!;
    final AppScope scope = AppScope.of(context);
    try {
      if (widget.workId != null) {
        final Work? work = await scope.workDao.findById(widget.workId!);
        final ReadingPlan? plan = await store.forWork(widget.workId!);
        if (!mounted) {
          return;
        }
        setState(() {
          _work = work;
          _plan = plan;
          _pace =
              work == null || plan == null ? null : store.paceFor(work, plan);
          _loading = false;
        });
        return;
      }
      final Map<int, ReadingPlan> all = await store.all();
      final List<Work> works = await scope.workDao.findByIds(all.keys.toList());
      final List<(Work, ReadingPlan, PlanPace)> list = <(
        Work,
        ReadingPlan,
        PlanPace
      )>[
        for (final Work work in works)
          if (work.id != null && all[work.id] != null)
            (work, all[work.id]!, store.paceFor(work, all[work.id]!)),
      ]..sort(
          ((Work, ReadingPlan, PlanPace) a, (Work, ReadingPlan, PlanPace) b) =>
              a.$2.targetDate.compareTo(b.$2.targetDate));
      if (!mounted) {
        return;
      }
      setState(() {
        _plans = list;
        _loading = false;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _problem = tr(
              'screen.reading.reading.plan.screen.the_plans_could_not_be_read',
              <String, String>{'value1': describeProblem(error).message});
        });
      }
    }
  }

  Future<void> _pickDate() async {
    final ReadingPlanStore store = _store!;
    final Work? work = _work;
    if (work?.id == null) {
      return;
    }
    final DateTime now = DateTime.now();
    final DateTime start =
        _plan?.targetDate ?? now.add(const Duration(days: 30));
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: start.isBefore(now) ? now : start,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
      helpText: tr('screen.reading.reading.plan.screen.finish_this_fic_by'),
    );
    if (picked == null || !mounted) {
      return;
    }
    final ReadingPlan plan = ReadingPlan(
      workId: work!.id!,
      targetDate: picked,
      paused: _plan?.paused ?? false,
    );
    await store.save(plan);
    if (!mounted) {
      return;
    }
    setState(() {
      _plan = plan;
      _pace = store.paceFor(work, plan);
    });
  }

  Future<void> _pause(bool paused) async {
    final ReadingPlanStore store = _store!;
    final ReadingPlan? plan = _plan;
    final Work? work = _work;
    if (plan == null || work == null) {
      return;
    }
    await store.pause(plan.workId, paused);
    if (!mounted) {
      return;
    }
    final ReadingPlan next = plan.copyWith(paused: paused);
    setState(() {
      _plan = next;
      _pace = store.paceFor(work, next);
    });
  }

  Future<void> _remove() async {
    final ReadingPlan? plan = _plan;
    if (plan == null) {
      return;
    }
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.reading.reading.plan.screen.remove_this_plan')),
        content: Text(
          tr('screen.reading.reading.plan.screen.the_finish_day_goes_away_the'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            key: const ValueKey<String>('reading-plan-remove-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child:
                Text(tr('screen.reading.reading.plan.screen.remove_the_plan')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    await _store!.remove(plan.workId);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('settings.downloads.plans'))),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_problem != null) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('settings.downloads.plans'))),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _problem!,
            key: const ValueKey<String>('reading-plan-problem'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      );
    }
    if (widget.workId != null) {
      return _oneFic(context);
    }
    return _allPlans(context);
  }

  Widget _oneFic(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final Work? work = _work;
    final ReadingPlan? plan = _plan;
    final PlanPace? pace = _pace;

    return Scaffold(
      appBar: AppBar(
          title: Text(tr('screen.reading.reading.plan.screen.reading_plan'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (work == null)
            Text(tr(
                'screen.reading.reading.plan.screen.this_fic_is_no_longer_in'))
          else ...<Widget>[
            Semantics(
              header: true,
              child: Text(work.title, style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: 2),
            Text(
              work.authorLine,
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
            const SizedBox(height: 16),
            if (plan == null || pace == null) ...<Widget>[
              Text(
                tr('screen.reading.reading.plan.screen.no_plan_yet_pick_the_day'),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey<String>('reading-plan-pick'),
                onPressed: _pickDate,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(
                    tr('screen.reading.reading.plan.screen.pick_finish_day')),
              ),
            ] else ...<Widget>[
              Text(
                tr(
                    'screen.reading.reading.plan.screen.finish_by_value1',
                    <String, String>{
                      'value1': DateFormat.yMMMMd().format(plan.targetDate)
                    }),
                key: const ValueKey<String>('reading-plan-date'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              if (plan.paused)
                Text(
                  tr('screen.reading.reading.plan.screen.paused_the_pace_is_not_counted'),
                  key: const ValueKey<String>('reading-plan-paused'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: palette.mutedText),
                ),
              const SizedBox(height: 12),
              Semantics(
                label: pace.sentence,
                child: Text(
                  pace.sentence,
                  key: const ValueKey<String>('reading-plan-pace'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: pace.progress.clamp(0.0, 1.0)),
              const SizedBox(height: 4),
              Text(
                tr(
                    'screen.reading.reading.plan.screen.value1_read_value2_chapter_and_value3',
                    <String, String>{
                      'value1': '${(pace.progress * 100).round()}',
                      'value2': '${pace.chaptersLeft}',
                      'value3': '${pace.wordsLeft}'
                    }),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
              ),
              if (pace.behind) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    tr('screen.reading.reading.plan.screen.behind_the_finish_day_is_here',
                        <String, String>{'value1': '${pace.chaptersLeft}'}),
                    key: const ValueKey<String>('reading-plan-behind'),
                    style: TextStyle(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    key: const ValueKey<String>('reading-plan-change'),
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(tr(
                        'screen.reading.reading.plan.screen.change_the_day')),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('reading-plan-pause'),
                    onPressed: () => _pause(!plan.paused),
                    icon: Icon(
                      plan.paused ? Icons.play_arrow : Icons.pause,
                      size: 18,
                    ),
                    label: Text(plan.paused
                        ? tr(
                            'screen.reading.reading.plan.screen.start_the_plan_again')
                        : tr('screen.reading.reading.plan.screen.pause')),
                  ),
                  TextButton.icon(
                    key: const ValueKey<String>('reading-plan-remove'),
                    onPressed: _remove,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(tr(
                        'screen.reading.reading.plan.screen.remove_the_plan')),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            TextButton.icon(
              onPressed: () {
                if (work.id != null) {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (BuildContext _) =>
                        WorkDetailScreen(workId: work.id!),
                  ));
                }
              },
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label:
                  Text(tr('screen.reading.reading.plan.screen.open_the_fic')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _allPlans(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.downloads.plans'))),
      body: _plans.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr('screen.reading.reading.plan.screen.no_plans_yet_open_fic_and'),
                key: const ValueKey<String>('reading-plan-empty'),
                style: theme.textTheme.bodyMedium,
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              itemCount: _plans.length,
              itemBuilder: (BuildContext context, int index) {
                final (Work, ReadingPlan, PlanPace) item = _plans[index];
                final Work work = item.$1;
                final ReadingPlan plan = item.$2;
                final PlanPace pace = item.$3;
                return ListTile(
                  key: ValueKey<String>('reading-plan-${work.id}'),
                  leading: Icon(
                    plan.paused ? Icons.pause_circle_outline : Icons.event,
                    color: pace.behind
                        ? theme.colorScheme.error
                        : palette.mutedText,
                  ),
                  title: Text(work.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    tr(
                        'screen.reading.reading.plan.screen.finish_by_value1_value2_value3',
                        <String, String>{
                          'value1': DateFormat.yMMMMd().format(plan.targetDate),
                          'value2': plan.paused
                              ? tr('screen.reading.reading.plan.screen.paused')
                              : '',
                          'value3': pace.sentence
                        }),
                  ),
                  isThreeLine: true,
                  trailing: pace.behind
                      ? Chip(
                          label: Text(
                              tr('screen.reading.reading.plan.screen.behind')),
                          backgroundColor: theme.colorScheme.errorContainer,
                          labelStyle: TextStyle(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        )
                      : null,
                  onTap: () async {
                    if (work.id == null) {
                      return;
                    }
                    await ReadingPlanScreen.open(context, workId: work.id!);
                    await _load();
                  },
                );
              },
            ),
    );
  }
}
