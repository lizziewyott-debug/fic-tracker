/// Fandom and Tag Stats: the tags that lead inside each fandom.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/main_screens/fandom_stats.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/tags/tag_group_store.dart';
import '../common/report_widgets.dart';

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
      return const ReportScaffold(
        title: 'Fandom and Tag Stats',
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_stats.isEmpty) {
      return const ReportScaffold(
        title: 'Fandom and Tag Stats',
        child: EmptyLine('No fandom tags in the library yet.'),
      );
    }
    final List<FandomStat> shown = _picked == null
        ? _stats
        : <FandomStat>[
            for (final FandomStat stat in _stats)
              if (stat.fandom == _picked) stat,
          ];
    return ReportScaffold(
      title: 'Fandom and Tag Stats',
      child: Column(
        children: <Widget>[
          SectionCard(
            title: 'Pick a fandom',
            note: 'A crossover counts under each of its fandoms.',
            children: <Widget>[
              DropdownButtonFormField<String?>(
                initialValue: _picked,
                decoration: const InputDecoration(labelText: 'Fandom'),
                items: <DropdownMenuItem<String?>>[
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All fandoms'),
                  ),
                  for (final FandomStat stat in _stats)
                    DropdownMenuItem<String?>(
                      value: stat.fandom,
                      child: Text(
                        '${stat.fandom} (${stat.works})',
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
              title: 'My tag groups',
              note: 'Each group covers every tag you put in it, and no tag on '
                  'a fic changes.',
              children: <Widget>[
                for (final TagGroup group in _groups)
                  Builder(builder: (BuildContext context) {
                    final (int fics, int words) = _groupFigures(group);
                    return FigureRow(
                      label: group.name,
                      value: count(fics),
                      note: '${count(words)} words · ${group.tags.length} '
                          'tags',
                    );
                  }),
              ],
            ),
          for (final FandomStat stat in shown)
            SectionCard(
              title: stat.fandom,
              note: '${stat.works} fics, top tags below',
              children: <Widget>[
                if (stat.tags.isEmpty)
                  const EmptyLine('Not enough fics for a tag list yet.')
                else
                  for (final TagCount tag in stat.tags)
                    MiniBar(
                      label: tag.name,
                      value: tag.works,
                      max: stat.tags.first.works,
                      note: 'in ${tag.works} of ${stat.works} fics',
                    ),
              ],
            ),
        ],
      ),
    );
  }
}
