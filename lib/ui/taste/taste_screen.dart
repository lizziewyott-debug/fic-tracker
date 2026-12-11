/// My taste: what I love and what I do not, read from my own ratings.
///
/// Every tag here can be tapped to open the library filtered to it, or held
/// for the same menu as the work page. Nothing is sent anywhere.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/org/org_store.dart';
import '../../core/taste/taste_profile.dart';
import '../common/report_widgets.dart';
import '../tags/tag_actions.dart';

class TasteScreen extends StatefulWidget {
  const TasteScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const TasteScreen(),
    ));
  }

  @override
  State<TasteScreen> createState() => _TasteScreenState();
}

class _TasteScreenState extends State<TasteScreen> {
  TasteProfile? _profile;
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
    final List<String> blocked =
        await OrgStore(scope.database, scope.workDao).blocked('tag');
    final TasteProfile profile = buildTasteProfile(
      works,
      blockedTags: blocked.toSet(),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _profile = profile;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final TasteProfile? profile = _profile;
    if (_loading || profile == null) {
      return const ReportScaffold(
        title: 'My taste',
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return ReportScaffold(
      title: 'My taste',
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('taste-refresh'),
          onPressed: () {
            setState(() => _loading = true);
            _load();
          },
          icon: const Icon(Icons.refresh),
          tooltip: 'Read my taste again',
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SectionCard(
            title: 'How this page works',
            note: 'It reads only what is already on this device.',
            children: <Widget>[
              EmptyLine(
                'Fic Tracker looks at the ratings you gave and at the tags on '
                'each work. It shows what you rate high and what you rate low. '
                'It changes nothing and it sends nothing to AO3.',
              ),
            ],
          ),
          SectionCard(
            key: const ValueKey<String>('taste-headline'),
            title: 'Your ratings at a glance',
            children: <Widget>[
              FigureRow(
                label: 'Works in the library',
                value: count(profile.works),
              ),
              FigureRow(
                label: 'Works you rated',
                value: count(profile.ratedWorks),
              ),
              FigureRow(
                label: 'Your average rating',
                value: profile.ratedWorks == 0
                    ? 'No ratings yet'
                    : '${profile.averageRating.toStringAsFixed(1)} of 5',
              ),
              FigureRow(
                label: 'Favourites',
                value: count(profile.favourites),
              ),
              FigureRow(
                label: 'Finished',
                value: count(profile.finished),
                note: 'Dropped: ${count(profile.dropped)}',
              ),
            ],
          ),
          if (profile.isThin)
            const SectionCard(
              title: 'Rate a few works first',
              children: <Widget>[
                EmptyLine(
                  'You gave a rating to fewer than three works. Rate more works '
                  'and the lists below become useful.',
                ),
              ],
            ),
          SectionCard(
            key: const ValueKey<String>('taste-loves'),
            title: 'What you love',
            note:
                'Tags you rate 4 or more of 5, with at least three rated works.',
            children: <Widget>[
              if (profile.loved.isEmpty)
                const EmptyLine(
                  'Nothing yet. This needs a few rated works with the same tag.',
                )
              else
                _Chips(profile.loved),
            ],
          ),
          SectionCard(
            title: 'Not for you',
            note:
                'Tags you rate 2 or less of 5, with at least three rated works.',
            children: <Widget>[
              if (profile.notForMe.isEmpty)
                const EmptyLine('Nothing yet. That is good news.')
              else
                _Chips(profile.notForMe),
            ],
          ),
          SectionCard(
            title: 'Fandoms',
            note: 'Your average rating for each fandom.',
            children: <Widget>[
              if (profile.fandoms.isEmpty)
                const EmptyLine('No fandom tags in the library yet.')
              else
                ..._bars(profile.fandoms),
            ],
          ),
          SectionCard(
            title: 'Pairings',
            note: 'A pairing written either way counts once.',
            children: <Widget>[
              if (profile.pairings.isEmpty)
                const EmptyLine('No pairing tags in the library yet.')
              else
                ..._bars(profile.pairings),
            ],
          ),
          SectionCard(
            title: 'Tags you use most',
            note: 'Additional tags, moods and tropes.',
            children: <Widget>[
              if (profile.tags.isEmpty)
                const EmptyLine('No tags in the library yet.')
              else
                ..._bars(profile.tags),
            ],
          ),
          SectionCard(
            title: 'Length',
            note: 'Your average rating for each length of story.',
            children: <Widget>[
              for (final LengthBand band in profile.lengths)
                if (band.works > 0)
                  FigureRow(
                    label: band.label,
                    value: band.ratedWorks == 0
                        ? 'Not rated'
                        : '${band.average.toStringAsFixed(1)} of 5',
                    note: '${count(band.works)} works, '
                        '${count(band.ratedWorks)} rated',
                  ),
              if (profile.bestLength != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'You rate ${profile.bestLength!.label.toLowerCase()} '
                    'stories highest.',
                  ),
                ),
            ],
          ),
          SectionCard(
            title: 'Your ratings',
            note: 'How many works got each rating.',
            children: <Widget>[
              for (int star = 5; star >= 1; star--)
                FigureRow(
                  label: star == 1 ? '1 star' : '$star stars',
                  value: count(profile.ratingCounts[star] ?? 0),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _bars(List<TasteTag> tags) {
    final int max = tags.first.works;
    return <Widget>[
      for (final TasteTag tag in tags) _TasteBar(tag: tag, max: max),
    ];
  }
}

/// One tag line: a bar by how many works, and my average rating beside it.
class _TasteBar extends StatelessWidget {
  const _TasteBar({required this.tag, required this.max});

  final TasteTag tag;
  final int max;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: InkWell(
        key: ValueKey<String>('taste-tag-${tag.name}'),
        onTap: () => openLibraryForTag(context, tag.name),
        onLongPress: () => showTagMenu(context, tag.name),
        onSecondaryTapDown: (TapDownDetails _) =>
            showTagMenu(context, tag.name),
        child: MiniBar(
          label: tag.name,
          value: tag.works,
          max: max,
          note: tag.isRated
              ? '${count(tag.works)} works, average '
                  '${tag.average.toStringAsFixed(1)} of 5'
              : '${count(tag.works)} works, none rated',
        ),
      ),
    );
  }
}

/// Tappable tag chips for the loved and not-for-you lists.
class _Chips extends StatelessWidget {
  const _Chips(this.tags);

  final List<TasteTag> tags;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final TasteTag tag in tags)
          Builder(
            builder: (BuildContext chipContext) => Semantics(
              button: true,
              label: '${tag.name}, average '
                  '${tag.average.toStringAsFixed(1)} of 5. '
                  'Tap to show its works. Hold for more.',
              child: ExcludeSemantics(
                child: GestureDetector(
                  onLongPress: () => showTagMenu(chipContext, tag.name),
                  onSecondaryTapDown: (TapDownDetails _) =>
                      showTagMenu(chipContext, tag.name),
                  child: ActionChip(
                    key: ValueKey<String>('taste-chip-${tag.name}'),
                    avatar: const Icon(Icons.local_fire_department, size: 18),
                    label: Text(
                      '${tag.name} · ${tag.average.toStringAsFixed(1)}',
                    ),
                    onPressed: () => openLibraryForTag(chipContext, tag.name),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
