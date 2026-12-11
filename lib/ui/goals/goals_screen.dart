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
        title: const Text('Yearly word goal'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          decoration: const InputDecoration(labelText: 'Words in the year'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(int.tryParse(controller.text)),
            child: const Text('Save'),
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
      return const ReportScaffold(
        title: 'Reading Goals',
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final int maxMonth = progress.months
        .fold<int>(0, (int m, MonthlyWords w) => w.words > m ? w.words : m);
    final int abs = progress.difference.abs();
    return ReportScaffold(
      title: 'Reading Goals',
      actions: <Widget>[
        IconButton(
          tooltip: 'Change the goal',
          onPressed: () => _editGoal(progress.goalWords),
          icon: const Icon(Icons.edit_outlined),
        ),
      ],
      child: Column(
        children: <Widget>[
          SectionCard(
            title: 'The year ${progress.year}',
            trailing: TextButton(
              onPressed: () => _editGoal(progress.goalWords),
              child: const Text('Change'),
            ),
            children: <Widget>[
              FigureRow(
                label: 'Goal',
                value: count(progress.goalWords),
                note: 'words',
              ),
              FigureRow(
                label: 'Read so far',
                value: count(progress.wordsRead),
                note: '${(progress.fraction * 100).round()}% of the goal',
              ),
              FigureRow(
                label: progress.ahead ? 'Ahead by' : 'Behind by',
                value: count(abs),
                note: 'On plan for today: ${count(progress.expectedByNow)}',
              ),
              FigureRow(
                label: 'Days left',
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
            title: 'Month by month',
            note: 'Words of works finished in each month.',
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
