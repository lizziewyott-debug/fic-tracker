/// Reading Goals: my yearly word goal, the monthly table and the pace.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/db/dao/settings_dao.dart';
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
    final GoalProgress progress = GoalProgress.of(
      works,
      year: DateTime.now().year,
      goalWords: goal,
      today: DateTime.now(),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _progress = progress;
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
        ],
      ),
    );
  }
}
