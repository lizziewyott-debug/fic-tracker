/// Fandom and Tag Stats: the tags that lead inside each fandom.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/main_screens/fandom_stats.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/tags/tag_group_store.dart';
import '../common/report_widgets.dart';
import '../../core/i18n/strings.dart';

class FandomStatsScreen extends StatefulWidget {
  const FandomStatsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const FandomStatsScreen(),
    ));
  }

  @override
  State<FandomStatsScreen> createState() => _FandomStatsScreenState();
}

class _FandomStatsScreenState extends State<FandomStatsScreen> {
  List<FandomStat> _stats = const <FandomStat>[];
  List<TagGroup> _groups = const <TagGroup>[];
  List<Work> _works = const <Work>[];
  String? _picked;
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
    final List<FandomStat> stats = fandomStats(works);
    final List<TagGroup> groups =
        await TagGroupStore.fromAppDatabase(scope.database).all();
    if (!mounted) {
      return;
    }
    setState(() {
      _stats = stats;
      _groups = groups;
      _works = works;
      _loading = false;
    });
  }

  /// How many fics and words one of my tag groups covers.
  (int, int) _groupFigures(TagGroup group) {
    int fics = 0;
    int words = 0;
    for (final Work work in _works) {
      if (work.tags.any((Tag tag) => group.covers(tag.name))) {
        fics++;
        words += work.wordCount ?? 0;
      }
    }
    return (fics, words);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ReportScaffold(
        title: tr('main.stats.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_stats.isEmpty) {
      return ReportScaffold(
        title: tr('main.stats.title'),
        child: EmptyLine(tr(
            'screen.stats.fandom.stats.screen.no_fandom_tags_in_the_library')),
      );
    }
    final List<FandomStat> shown = _picked == null
        ? _stats
        : <FandomStat>[
            for (final FandomStat stat in _stats)
              if (stat.fandom == _picked) stat,
          ];
    return ReportScaffold(
      title: tr('main.stats.title'),
      child: Column(
        children: <Widget>[
          SectionCard(
            title: tr('screen.stats.fandom.stats.screen.pick_fandom'),
            note: tr(
                'screen.stats.fandom.stats.screen.crossover_counts_under_each_of_its'),
            children: <Widget>[
              DropdownButtonFormField<String?>(
                initialValue: _picked,
                isExpanded: true,
                decoration: InputDecoration(
                    labelText: tr('screen.stats.fandom.stats.screen.fandom')),
                items: <DropdownMenuItem<String?>>[
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      tr('screen.stats.fandom.stats.screen.all_fandoms'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  for (final FandomStat stat in _stats)
                    DropdownMenuItem<String?>(
                      value: stat.fandom,
                      child: Text(
                        tr(
                            'screen.export.notes.export.screen.value1_value2',
                            <String, String>{
                              'value1': stat.fandom,
                              'value2': '${stat.works}'
                            }),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (String? value) => setState(() => _picked = value),
              ),
            ],
          ),
          if (_groups.isNotEmpty)
            SectionCard(
              title: tr('screen.stats.fandom.stats.screen.my_tag_groups'),
              note: tr(
                  'screen.stats.fandom.stats.screen.each_group_covers_every_tag_you'),
              children: <Widget>[
                for (final TagGroup group in _groups)
                  Builder(builder: (BuildContext context) {
                    final (int fics, int words) = _groupFigures(group);
                    return FigureRow(
                      label: group.name,
                      value: count(fics),
                      note: tr(
                          'screen.stats.fandom.stats.screen.value1_words_value2_tags',
                          <String, String>{
                            'value1': count(words),
                            'value2': '${group.tags.length}'
                          }),
                    );
                  }),
              ],
            ),
          for (final FandomStat stat in shown)
            SectionCard(
              title: stat.fandom,
              note: tr(
                  'screen.stats.fandom.stats.screen.value1_fics_top_tags_below',
                  <String, String>{'value1': '${stat.works}'}),
              children: <Widget>[
                if (stat.tags.isEmpty)
                  EmptyLine(tr(
                      'screen.stats.fandom.stats.screen.not_enough_fics_for_tag_list'))
                else
                  for (final TagCount tag in stat.tags)
                    MiniBar(
                      label: tag.name,
                      value: tag.works,
                      max: stat.tags.first.works,
                      note: tr(
                          'screen.stats.fandom.stats.screen.in_value1_of_value2_fics',
                          <String, String>{
                            'value1': '${tag.works}',
                            'value2': '${stat.works}'
                          }),
                    ),
              ],
            ),
        ],
      ),
    );
  }
}
