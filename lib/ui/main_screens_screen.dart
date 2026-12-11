/// One place for the main report screens, so the app has one way in.
library;

import 'package:flutter/material.dart';

import 'bingo/bingo_screen.dart';
import 'common/report_widgets.dart';
import 'dashboard/dashboard_screen.dart';
import 'goals/goals_screen.dart';
import 'reading/currently_reading_screen.dart';
import 'stats/fandom_stats_screen.dart';
import 'tbr/tbr_screen.dart';
import 'wip/wip_tracker_screen.dart';

class MainScreensScreen extends StatelessWidget {
  const MainScreensScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const MainScreensScreen(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ReportScaffold(
      title: 'Reading overview',
      child: Column(
        children: <Widget>[
          _Entry(
            title: 'Dashboard',
            note: 'The year so far: stories, words, chapters, fandoms and the '
                'goal, with words by month.',
            onOpen: () => DashboardScreen.open(context),
          ),
          _Entry(
            title: 'Currently Reading',
            note: 'What you are in the middle of, with a progress bar and a '
                'button for the next chapter.',
            onOpen: () => CurrentlyReadingScreen.open(context),
          ),
          _Entry(
            title: 'WIP Tracker',
            note: 'How often a work updates, when the next part is due, and '
                'which days carried an update.',
            onOpen: () => WipTrackerScreen.open(context),
          ),
          _Entry(
            title: 'TBR List',
            note: 'What waits to be read, in your order, by priority.',
            onOpen: () => TbrScreen.open(context),
          ),
          _Entry(
            title: 'Reading Goals',
            note: 'Your yearly word goal, month by month, and how far ahead or '
                'behind you are.',
            onOpen: () => GoalsScreen.open(context),
          ),
          _Entry(
            title: 'Fandom and Tag Stats',
            note: 'The tags that lead inside each fandom. A crossover counts '
                'under each of its fandoms.',
            onOpen: () => FandomStatsScreen.open(context),
          ),
          _Entry(
            title: 'Reading Bingo',
            note: 'A saved 5x5 card. Tap a square to mark it.',
            onOpen: () => BingoScreen.open(context),
          ),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.title,
    required this.note,
    required this.onOpen,
  });

  final String title;
  final String note;
  final Future<void> Function() onOpen;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: title,
      note: note,
      trailing: TextButton(
        onPressed: onOpen,
        child: const Text('Open'),
      ),
    );
  }
}
