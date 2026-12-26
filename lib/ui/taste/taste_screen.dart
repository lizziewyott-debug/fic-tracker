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
import '../../core/i18n/strings.dart';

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
      return ReportScaffold(
        title: tr('settings.organize.taste'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    return ReportScaffold(
      title: tr('settings.organize.taste'),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('taste-refresh'),
          onPressed: () {
            setState(() => _loading = true);
            _load();
          },
          icon: const Icon(Icons.refresh),
          tooltip: tr('screen.taste.taste.screen.read_my_taste_again'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionCard(
            title: tr('screen.taste.taste.screen.how_this_page_works'),
            note: tr('screen.taste.taste.screen.it_reads_only_what_is_already'),
            children: <Widget>[
              EmptyLine(
                tr('screen.taste.taste.screen.fic_tracker_looks_at_the_ratings'),
              ),
            ],
          ),
          SectionCard(
            key: const ValueKey<String>('taste-headline'),
            title: tr('screen.taste.taste.screen.your_ratings_at_glance'),
            children: <Widget>[
              FigureRow(
                label: tr('screen.taste.taste.screen.fics_in_the_library'),
                value: count(profile.works),
              ),
              FigureRow(
                label: tr('screen.taste.taste.screen.fics_you_rated'),
                value: count(profile.ratedWorks),
              ),
              FigureRow(
                label: tr('screen.taste.taste.screen.your_average_rating'),
                value: profile.ratedWorks == 0
                    ? tr('screen.taste.taste.screen.no_ratings_yet')
                    : tr(
                        'screen.looking.rereads.screen.value1_of',
                        <String, String>{
                            'value1': profile.averageRating.toStringAsFixed(1)
                          }),
              ),
              FigureRow(
                label: tr('screen.browse.tag.page.screen.favourites'),
                value: count(profile.favourites),
              ),
              FigureRow(
                label: tr('screen.looking.looking.back.screen.finished'),
                value: count(profile.finished),
                note: tr('screen.taste.taste.screen.dropped_value1',
                    <String, String>{'value1': count(profile.dropped)}),
              ),
            ],
          ),
          if (profile.isThin)
            SectionCard(
              title: tr('screen.taste.taste.screen.rate_few_fics_first'),
              children: <Widget>[
                EmptyLine(
                  tr('screen.taste.taste.screen.you_gave_rating_to_fewer_than'),
                ),
              ],
            ),
          SectionCard(
            key: const ValueKey<String>('taste-loves'),
            title: tr('screen.taste.taste.screen.what_you_love'),
            note: tr('screen.taste.taste.screen.tags_you_rate_or_more_of'),
            children: <Widget>[
              if (profile.loved.isEmpty)
                EmptyLine(
                  tr('screen.taste.taste.screen.nothing_yet_this_needs_few_rated'),
                )
              else
                _Chips(profile.loved),
            ],
          ),
          SectionCard(
            title: tr('screen.taste.taste.screen.not_for_you'),
            note: tr('screen.taste.taste.screen.tags_you_rate_or_less_of'),
            children: <Widget>[
              if (profile.notForMe.isEmpty)
                EmptyLine(tr(
                    'screen.taste.taste.screen.nothing_yet_that_is_good_news'))
              else
                _Chips(profile.notForMe),
            ],
          ),
          SectionCard(
            title: tr('screen.reader.reader.details.panel.fandoms'),
            note: tr(
                'screen.taste.taste.screen.your_average_rating_for_each_fandom'),
            children: <Widget>[
              if (profile.fandoms.isEmpty)
                EmptyLine(tr(
                    'screen.stats.fandom.stats.screen.no_fandom_tags_in_the_library'))
              else
                ..._bars(profile.fandoms),
            ],
          ),
          SectionCard(
            title: tr('screen.taste.taste.screen.pairings'),
            note: tr(
                'screen.taste.taste.screen.pairing_written_either_way_counts_once'),
            children: <Widget>[
              if (profile.pairings.isEmpty)
                EmptyLine(tr(
                    'screen.taste.taste.screen.no_pairing_tags_in_the_library'))
              else
                ..._bars(profile.pairings),
            ],
          ),
          SectionCard(
            title: tr('screen.taste.taste.screen.tags_you_use_most'),
            note: tr(
                'screen.taste.taste.screen.additional_tags_moods_and_tropes'),
            children: <Widget>[
              if (profile.tags.isEmpty)
                EmptyLine(
                    tr('screen.taste.taste.screen.no_tags_in_the_library_yet'))
              else
                ..._bars(profile.tags),
            ],
          ),
          SectionCard(
            title: tr('screen.taste.taste.screen.length'),
            note: tr(
                'screen.taste.taste.screen.your_average_rating_for_each_length'),
            children: <Widget>[
              for (final LengthBand band in profile.lengths)
                if (band.works > 0)
                  FigureRow(
                    label: band.label,
                    value: band.ratedWorks == 0
                        ? tr('screen.work.work.detail.screen.not_rated')
                        : tr(
                            'screen.looking.rereads.screen.value1_of',
                            <String, String>{
                                'value1': band.average.toStringAsFixed(1)
                              }),
                    note: tr(
                        'screen.taste.taste.screen.value1_fics_value2_rated',
                        <String, String>{
                          'value1': count(band.works),
                          'value2': count(band.ratedWorks)
                        }),
                  ),
              if (profile.bestLength != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr(
                        'screen.taste.taste.screen.you_rate_value1_stories_highest',
                        <String, String>{
                          'value1': profile.bestLength!.label.toLowerCase()
                        }),
                  ),
                ),
            ],
          ),
          SectionCard(
            title: tr('screen.taste.taste.screen.your_ratings'),
            note: tr('screen.taste.taste.screen.how_many_fics_got_each_rating'),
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
              ? tr(
                  'screen.taste.taste.screen.value1_fics_average_value2_of',
                  <String, String>{
                      'value1': count(tag.works),
                      'value2': tag.average.toStringAsFixed(1)
                    })
              : tr('screen.taste.taste.screen.value1_fics_none_rated',
                  <String, String>{'value1': count(tag.works)}),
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
              label: tr(
                  'screen.taste.taste.screen.value1_average_value2_of_tap_to',
                  <String, String>{
                    'value1': tag.name,
                    'value2': tag.average.toStringAsFixed(1)
                  }),
              onTap: () => openLibraryForTag(chipContext, tag.name),
              onLongPress: () => showTagMenu(chipContext, tag.name),
              child: ExcludeSemantics(
                child: GestureDetector(
                  onLongPress: () => showTagMenu(chipContext, tag.name),
                  onSecondaryTapDown: (TapDownDetails _) =>
                      showTagMenu(chipContext, tag.name),
                  child: ActionChip(
                    key: ValueKey<String>('taste-chip-${tag.name}'),
                    avatar: const Icon(Icons.local_fire_department, size: 18),
                    label: Text(
                      tr('screen.app.value1_value2', <String, String>{
                        'value1': tag.name,
                        'value2': tag.average.toStringAsFixed(1)
                      }),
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
