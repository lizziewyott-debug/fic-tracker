/// One place for the main report screens, so the app has one way in.
library;

import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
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
    // Reading the scope here redraws the list when the language changes.
    final LanguageController words = L10nScope.of(context);
    return ReportScaffold(
      title: words.t('main.title'),
      child: Column(
        children: <Widget>[
          _Entry(
            title: words.t('main.dashboard.title'),
            note: words.t('main.dashboard.note'),
            open: words.t('common.open'),
            onOpen: () => DashboardScreen.open(context),
          ),
          _Entry(
            title: words.t('main.currentlyReading.title'),
            note: words.t('main.currentlyReading.note'),
            open: words.t('common.open'),
            onOpen: () => CurrentlyReadingScreen.open(context),
          ),
          _Entry(
            title: words.t('main.wip.title'),
            note: words.t('main.wip.note'),
            open: words.t('common.open'),
            onOpen: () => WipTrackerScreen.open(context),
          ),
          _Entry(
            title: words.t('main.tbr.title'),
            note: words.t('main.tbr.note'),
            open: words.t('common.open'),
            onOpen: () => TbrScreen.open(context),
          ),
          _Entry(
            title: words.t('main.goals.title'),
            note: words.t('main.goals.note'),
            open: words.t('common.open'),
            onOpen: () => GoalsScreen.open(context),
          ),
          _Entry(
            title: words.t('main.stats.title'),
            note: words.t('main.stats.note'),
            open: words.t('common.open'),
            onOpen: () => FandomStatsScreen.open(context),
          ),
          _Entry(
            title: words.t('main.bingo.title'),
            note: words.t('main.bingo.note'),
            open: words.t('common.open'),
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
    required this.open,
    required this.onOpen,
  });

  final String title;
  final String note;
  final String open;
  final Future<void> Function() onOpen;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: title,
      note: note,
      trailing: TextButton(
        onPressed: onOpen,
        child: Text(open),
      ),
    );
  }
}
