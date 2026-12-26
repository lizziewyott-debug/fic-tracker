/// Reading Goals: my yearly word goal, the monthly table and the pace, plus
/// my own reading challenges with progress bars.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/db/dao/settings_dao.dart';
import '../../core/main_screens/challenges.dart';
import '../../core/main_screens/goals.dart';
import '../../core/models/work.dart';
import '../common/report_widgets.dart';
import '../../core/i18n/strings.dart';

class GoalsScreen extends StatefulWidget {
  const GoalsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const GoalsScreen(),
    ));
  }

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  GoalProgress? _progress;
  List<ChallengeProgress> _challenges = const <ChallengeProgress>[];
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    final int goal = await GoalsStore(scope.settingsDao).yearWords();
    final List<ReadingChallenge> challenges =
        await ChallengesStore(scope.settingsDao).all();
    final DateTime now = DateTime.now();
    final GoalProgress progress = GoalProgress.of(
      works,
      year: now.year,
      goalWords: goal,
      today: now,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _progress = progress;
      _challenges = challengeProgress(challenges, works);
      _loading = false;
    });
  }

  Future<void> _editGoal(int current) async {
    final SettingsDao settings = AppScope.of(context).settingsDao;
    final TextEditingController controller =
        TextEditingController(text: '$current');
    final int? words = await showDialog<int>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.goals.goals.screen.yearly_word_goal')),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          decoration: InputDecoration(
              labelText: tr('screen.goals.goals.screen.words_in_the_year')),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(int.tryParse(controller.text)),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    if (words == null || words <= 0) {
      return;
    }
    await GoalsStore(settings).setYearWords(words);
    await _load();
  }

  Future<void> _editChallenge([ChallengeProgress? current]) async {
    final SettingsDao settings = AppScope.of(context).settingsDao;
    final ChallengesStore store = ChallengesStore(settings);
    final ReadingChallenge? existing = current?.challenge;
    final TextEditingController name =
        TextEditingController(text: existing?.name ?? '');
    final TextEditingController target =
        TextEditingController(text: existing?.target.toString() ?? '');
    final TextEditingController fandom =
        TextEditingController(text: existing?.fandom ?? '');
    final TextEditingController year =
        TextEditingController(text: '${existing?.year ?? DateTime.now().year}');
    ChallengeKind kind = existing?.kind ?? ChallengeKind.stories;
    String? problem;

    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) {
          return AlertDialog(
            title: Text(
              existing == null
                  ? tr('screen.goals.goals.screen.new_challenge')
                  : tr('screen.goals.goals.screen.edit_challenge'),
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    TextField(
                      key: const ValueKey<String>('challenge-name'),
                      controller: name,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText:
                            tr('screen.goals.goals.screen.challenge_name'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<ChallengeKind>(
                      key: const ValueKey<String>('challenge-kind'),
                      initialValue: kind,
                      decoration: InputDecoration(
                        labelText:
                            tr('screen.goals.goals.screen.challenge_kind'),
                        border: const OutlineInputBorder(),
                      ),
                      items: <DropdownMenuItem<ChallengeKind>>[
                        for (final ChallengeKind value in ChallengeKind.values)
                          DropdownMenuItem<ChallengeKind>(
                            value: value,
                            child: Text(_kindLabel(value)),
                          ),
                      ],
                      onChanged: (ChallengeKind? value) {
                        if (value != null) {
                          setDialogState(() => kind = value);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey<String>('challenge-target'),
                      controller: target,
                      keyboardType: TextInputType.number,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: InputDecoration(
                        labelText: kind == ChallengeKind.words
                            ? tr('screen.goals.goals.screen.target_words')
                            : tr('screen.goals.goals.screen.target_stories'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (kind == ChallengeKind.fandom) ...<Widget>[
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey<String>('challenge-fandom'),
                        controller: fandom,
                        decoration: InputDecoration(
                          labelText:
                              tr('screen.goals.goals.screen.fandom_name'),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey<String>('challenge-year'),
                      controller: year,
                      keyboardType: TextInputType.number,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: InputDecoration(
                        labelText: tr('screen.goals.goals.screen.year'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (problem != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        problem!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                key: const ValueKey<String>('challenge-cancel'),
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(tr('common.cancel')),
              ),
              FilledButton(
                key: const ValueKey<String>('challenge-save'),
                onPressed: () {
                  final String clean = name.text.trim();
                  final int? want = int.tryParse(target.text.trim());
                  final int? when = int.tryParse(year.text.trim());
                  if (clean.isEmpty) {
                    setDialogState(() => problem =
                        tr('screen.goals.goals.screen.challenge_needs_a_name'));
                    return;
                  }
                  if (want == null || want < 1) {
                    setDialogState(() => problem = tr(
                        'screen.goals.goals.screen.challenge_needs_a_target'));
                    return;
                  }
                  if (when == null || when < 1000 || when > 9999) {
                    setDialogState(() => problem =
                        tr('screen.goals.goals.screen.challenge_needs_a_year'));
                    return;
                  }
                  if (kind == ChallengeKind.fandom &&
                      fandom.text.trim().isEmpty) {
                    setDialogState(() => problem = tr(
                        'screen.goals.goals.screen.challenge_needs_a_fandom'));
                    return;
                  }
                  Navigator.of(context).pop(true);
                },
                child: Text(tr('common.save')),
              ),
            ],
          );
        },
      ),
    );
    if (saved != true || !mounted) {
      return;
    }
    final String clean = name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final int want = int.parse(target.text.trim());
    final int when = int.parse(year.text.trim());
    final String fandomText =
        kind == ChallengeKind.fandom ? fandom.text.trim() : '';
    if (existing == null) {
      await store.add(
        name: clean,
        kind: kind,
        target: want,
        fandom: fandomText,
        year: when,
      );
    } else {
      await store.update(
        existing.copyWith(
          name: clean,
          kind: kind,
          target: want,
          fandom: fandomText,
          year: when,
        ),
      );
    }
    await _load();
  }

  Future<void> _openChallenge(ChallengeProgress progress) async {
    await _editChallenge(progress);
  }

  Future<void> _deleteChallenge(ChallengeProgress progress) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.goals.goals.screen.delete_this_challenge')),
        content: Text(tr(
          'screen.goals.goals.screen.delete_challenge_note',
          <String, String>{'value1': progress.challenge.name},
        )),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('challenge-delete-no'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.goals.goals.screen.keep_it')),
          ),
          FilledButton(
            key: const ValueKey<String>('challenge-delete-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.goals.goals.screen.delete_challenge')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await ChallengesStore(scope.settingsDao).remove(progress.challenge.id);
    await _load();
  }

  String _kindLabel(ChallengeKind kind) {
    switch (kind) {
      case ChallengeKind.stories:
        return tr('screen.goals.goals.screen.kind_stories');
      case ChallengeKind.words:
        return tr('screen.goals.goals.screen.kind_words');
      case ChallengeKind.fandom:
        return tr('screen.goals.goals.screen.kind_fandom');
    }
  }

  String _challengeLine(ChallengeProgress progress) {
    final ReadingChallenge challenge = progress.challenge;
    switch (challenge.kind) {
      case ChallengeKind.stories:
        return tr(
            'screen.goals.goals.screen.challenge_stories_progress',
            <String, String>{
              'value1': '${progress.current}',
              'value2': '${progress.target}',
            });
      case ChallengeKind.words:
        return tr(
            'screen.goals.goals.screen.challenge_words_progress',
            <String, String>{
              'value1': '${progress.current}',
              'value2': '${progress.target}',
            });
      case ChallengeKind.fandom:
        return tr(
            'screen.goals.goals.screen.challenge_fandom_progress',
            <String, String>{
              'value1': '${progress.current}',
              'value2': '${progress.target}',
              'value3': challenge.fandom,
            });
    }
  }

  @override
  Widget build(BuildContext context) {
    final GoalProgress? progress = _progress;
    if (_loading || progress == null) {
      return ReportScaffold(
        title: tr('main.goals.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    final int maxMonth = progress.months
        .fold<int>(0, (int m, MonthlyWords w) => w.words > m ? w.words : m);
    final int abs = progress.difference.abs();
    final ThemeData theme = Theme.of(context);
    return ReportScaffold(
      title: tr('main.goals.title'),
      actions: <Widget>[
        IconButton(
          tooltip: tr('screen.goals.goals.screen.change_the_goal'),
          onPressed: () => _editGoal(progress.goalWords),
          icon: const Icon(Icons.edit_outlined),
        ),
      ],
      child: Column(
        children: <Widget>[
          SectionCard(
            title: tr('screen.goals.goals.screen.the_year_value1',
                <String, String>{'value1': '${progress.year}'}),
            trailing: TextButton(
              onPressed: () => _editGoal(progress.goalWords),
              child: Text(tr('screen.looking.rec.card.screen.change')),
            ),
            children: <Widget>[
              FigureRow(
                label: tr('screen.goals.goals.screen.goal'),
                value: count(progress.goalWords),
                note: 'words',
              ),
              FigureRow(
                label: tr('screen.goals.goals.screen.read_so_far'),
                value: count(progress.wordsRead),
                note: tr(
                    'screen.goals.goals.screen.value1_of_the_goal',
                    <String, String>{
                      'value1': '${(progress.fraction * 100).round()}'
                    }),
              ),
              FigureRow(
                label: progress.ahead
                    ? tr('screen.goals.goals.screen.ahead_by')
                    : tr('screen.goals.goals.screen.behind_by'),
                value: count(abs),
                note: tr('screen.goals.goals.screen.on_plan_for_today_value1',
                    <String, String>{'value1': count(progress.expectedByNow)}),
              ),
              FigureRow(
                label: tr('screen.goals.goals.screen.days_left'),
                value: count(progress.daysLeft),
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress.fraction.clamp(0, 1),
                  minHeight: 10,
                ),
              ),
            ],
          ),
          SectionCard(
            title: tr('screen.goals.goals.screen.month_by_month'),
            note:
                tr('screen.goals.goals.screen.words_of_fics_finished_in_each'),
            children: <Widget>[
              for (final MonthlyWords month in progress.months)
                MiniBar(
                  label: DateFormat.MMM().format(
                    DateTime(progress.year, month.month),
                  ),
                  value: month.words,
                  max: maxMonth,
                ),
            ],
          ),
          SectionCard(
            title: tr('screen.goals.goals.screen.custom_challenges'),
            note: tr('screen.goals.goals.screen.custom_challenges_note'),
            trailing: TextButton.icon(
              key: const ValueKey<String>('challenges-add'),
              onPressed: () => _editChallenge(),
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('screen.goals.goals.screen.add_challenge')),
            ),
            children: <Widget>[
              if (_challenges.isEmpty)
                EmptyLine(tr('screen.goals.goals.screen.no_challenges_yet'))
              else
                for (final ChallengeProgress challenge in _challenges)
                  _ChallengeRow(
                    key:
                        ValueKey<String>('challenge-${challenge.challenge.id}'),
                    progress: challenge,
                    line: _challengeLine(challenge),
                    kindLabel: _kindLabel(challenge.challenge.kind),
                    onEdit: () => _openChallenge(challenge),
                    onDelete: () => _deleteChallenge(challenge),
                    theme: theme,
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChallengeRow extends StatelessWidget {
  const _ChallengeRow({
    super.key,
    required this.progress,
    required this.line,
    required this.kindLabel,
    required this.onEdit,
    required this.onDelete,
    required this.theme,
  });

  final ChallengeProgress progress;
  final String line;
  final String kindLabel;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final ReadingChallenge challenge = progress.challenge;
    final int percent = (progress.fraction * 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      challenge.name,
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      '$kindLabel · ${challenge.year}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey<String>('challenge-edit-${challenge.id}'),
                tooltip: tr('screen.goals.goals.screen.edit_challenge'),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                key: ValueKey<String>('challenge-delete-${challenge.id}'),
                tooltip: tr('screen.goals.goals.screen.delete_challenge'),
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
          Text(
            line,
            key: ValueKey<String>('challenge-progress-${challenge.id}'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 4),
          Semantics(
            label: '${challenge.name}: $line, $percent%',
            child: ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress.fraction,
                  minHeight: 10,
                ),
              ),
            ),
          ),
          if (progress.done) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              tr('screen.goals.goals.screen.challenge_done'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
