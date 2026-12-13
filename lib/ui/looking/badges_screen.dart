/// Reading streaks and badges. This page is optional: one switch turns it off,
/// and the app keeps working exactly the same without it.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/db/dao/settings_dao.dart';
import '../../core/looking/reading_calendar.dart';
import '../../core/looking/reread_store.dart';
import '../../core/looking/streaks.dart';
import '../../core/models/work.dart';
import '../../core/i18n/strings.dart';

/// Settings key for the badges page. On unless I turn it off.
const String kBadgesOnKey = 'looking.badges_on';

class BadgesScreen extends StatefulWidget {
  const BadgesScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const BadgesScreen(),
      ),
    );
  }

  @override
  State<BadgesScreen> createState() => _BadgesScreenState();
}

class _BadgesScreenState extends State<BadgesScreen> {
  bool _on = true;
  bool _loading = true;
  StreakInfo _streak = StreakInfo.none;
  List<BadgeInfo> _badges = const <BadgeInfo>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final SettingsDao settings = scope.settingsDao;
    final bool on = await settings.readBool(kBadgesOnKey) ?? true;
    final List<Work> works = await scope.workDao.all();
    final List<Reread> rereads =
        await RereadStore.fromAppDatabase(scope.database).all();
    final List<ReadingEvent> events =
        await ReadingEventStore.fromAppDatabase(scope.database).all();
    final ReadingCalendar calendar = ReadingCalendar.build(
      works: works,
      rereads: rereads,
      events: events,
    );
    final StreakInfo streak = StreakInfo.fromDays(calendar.allDayKeys);

    final List<Work> finished =
        works.where((Work work) => work.dateFinished != null).toList();
    final Map<int, int> wordsByMonth = <int, int>{};
    for (final Work work in finished) {
      final DateTime at = work.dateFinished!;
      final int key = at.year * 12 + at.month;
      wordsByMonth.update(
        key,
        (int value) => value + (work.wordCount ?? 0),
        ifAbsent: () => work.wordCount ?? 0,
      );
    }
    int bestMonth = 0;
    for (final int words in wordsByMonth.values) {
      if (words > bestMonth) {
        bestMonth = words;
      }
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _on = on;
      _streak = streak;
      _badges = Badges.compute(
        worksFinished: finished.length,
        wordsInBestMonth: bestMonth,
        rereads: rereads.length,
        longestStreak: streak.longest,
      );
      _loading = false;
    });
  }

  Future<void> _setOn(bool value) async {
    final AppScope scope = AppScope.of(context);
    setState(() => _on = value);
    await scope.settingsDao.writeBool(kBadgesOnKey, value);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.organize.badges'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: <Widget>[
                    SwitchListTile(
                      key: const ValueKey<String>('badges-on'),
                      contentPadding: EdgeInsets.zero,
                      value: _on,
                      onChanged: _setOn,
                      title: Text(tr(
                          'screen.looking.badges.screen.show_streaks_and_badges')),
                      subtitle: Text(
                        tr('screen.looking.badges.screen.this_is_for_fun_only_turning'),
                      ),
                    ),
                    const Divider(),
                    if (!_on)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          tr('screen.looking.badges.screen.streaks_and_badges_are_off_your'),
                          style: theme.textTheme.bodyMedium,
                        ),
                      )
                    else ...<Widget>[
                      const SizedBox(height: 8),
                      Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      tr('screen.looking.badges.screen.reading_streak'),
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    Text(
                                      _streak.current == 0
                                          ? tr(
                                              'screen.looking.badges.screen.no_streak_right_now')
                                          : tr(
                                              'screen.looking.badges.screen.value1_days_in_row',
                                              <String, String>{
                                                  'value1': '${_streak.current}'
                                                }),
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                tr(
                                    'screen.looking.badges.screen.best_value1',
                                    <String, String>{
                                      'value1': '${_streak.longest}'
                                    }),
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(tr('screen.looking.badges.screen.badges'),
                          style: theme.textTheme.titleMedium),
                      const SizedBox(height: 8),
                      for (final BadgeInfo badge in _badges)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            badge.earned
                                ? Icons.workspace_premium
                                : Icons.radio_button_unchecked,
                            color: badge.earned
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          title: Text(badge.name),
                          subtitle: Text(badge.detail),
                          trailing: badge.earned
                              ? Text(tr('screen.looking.badges.screen.earned'))
                              : Text(
                                  tr('screen.looking.badges.screen.not_yet')),
                        ),
                      const SizedBox(height: 16),
                      Text(
                        tr('screen.looking.badges.screen.streak_needs_one_day_with_reading'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}
