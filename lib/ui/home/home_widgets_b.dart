/// The second group of Home widgets: fandoms, curated tags, authors, content
/// mix, length, series, shelves, TBR and collections.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/home/home_insights.dart';
import '../../core/home/home_layout.dart';
import '../../core/home/home_snapshot.dart';
import '../../core/home/tag_curation.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';
import '../browse/browse_lists.dart';
import '../browse/tag_page_screen.dart';
import '../org/organize_screen.dart';
import '../org/shelves_screen.dart';
import '../series/series_screen.dart';
import '../stats/fandom_stats_screen.dart';
import 'bookmark_cleanup_screen.dart';
import 'favorite_tags_sheet.dart';
import 'home_common.dart';

Widget buildFandomsWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<FandomStat> stats = buildFandoms(
    works: snap.works,
    rank: view.prefs.fandomRank,
    canonical: snap.canonical,
    groups: snap.tagGroups,
    blockedTags: snap.blockedTags,
    spoilersOn: snap.spoilersOn,
    year: snap.year,
  );
  final List<FandomStat> shown = stats.take(8).toList(growable: false);
  final ThemeData theme = Theme.of(context);
  final bool largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
  final Widget rankLabel = Text(
    tr('home.fandoms.rank_by'),
    style: theme.textTheme.bodySmall,
  );
  final Widget rankPicker = DropdownButton<FandomRank>(
    key: const ValueKey<String>('home-fandoms-rank'),
    value: view.prefs.fandomRank,
    isDense: true,
    isExpanded: largeText,
    onChanged: (FandomRank? rank) async {
      if (rank != null) {
        await view.onPreferencesChanged(view.prefs.copyWith(fandomRank: rank));
      }
    },
    items: <DropdownMenuItem<FandomRank>>[
      for (final FandomRank rank in FandomRank.values)
        DropdownMenuItem<FandomRank>(
          value: rank,
          child: Text(tr(rank.labelKey), overflow: TextOverflow.ellipsis),
        ),
    ],
  );
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      if (largeText) ...<Widget>[
        rankLabel,
        rankPicker,
      ] else
        Row(
          children: <Widget>[
            Expanded(child: rankLabel),
            rankPicker,
          ],
        ),
      if (shown.isEmpty)
        HomeEmpty(text: tr('home.fandoms.empty'))
      else
        for (final FandomStat stat in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              key: ValueKey<String>('home-fandom-${stat.name}'),
              onTap: () =>
                  TagPageScreen.open(context, stat.name, isShip: false),
              borderRadius: BorderRadius.circular(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 2,
                    children: <Widget>[
                      Text(
                        stat.name,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (stat.isNewThisYear)
                        HomePill(text: tr('home.fandoms.new_this_year')),
                      if (stat.avgRatingText.isNotEmpty)
                        Text(
                          stat.averageRating.toStringAsFixed(1),
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tr('home.fandoms.counts', <String, String>{
                      'value1': '${stat.fics}',
                      'value2': '${stat.read}',
                      'value3': '${stat.unread}',
                      'value4': '${stat.wordsRead}',
                    }),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  HomeProgressBar(
                    value: stat.readFraction,
                    height: 6,
                    label: tr('home.fandoms.progress',
                        <String, String>{'value1': stat.name}),
                  ),
                ],
              ),
            ),
          ),
      if (stats.length > shown.length)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext _) =>
                    const BrowseListScreen(kind: BrowseKind.fandoms),
              ),
            ),
            child: Text(tr('home.common.see_all')),
          ),
        ),
    ],
  );
}

extension on FandomStat {
  /// The rating text is empty when none of the fics in the fandom is rated.
  String get avgRatingText =>
      ratedCount > 0 ? averageRating.toStringAsFixed(1) : '';
}

Widget buildFavoriteTagsWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  return _FavoriteTags(snap: snap, view: view);
}

class _FavoriteTags extends StatefulWidget {
  const _FavoriteTags({required this.snap, required this.view});

  final HomeSnapshot snap;
  final HomeView view;

  @override
  State<_FavoriteTags> createState() => _FavoriteTagsState();
}

class _FavoriteTagsState extends State<_FavoriteTags> {
  CuratedTagView _view = CuratedTagView.mostCommon;
  bool _bookmarkView = false;

  Future<void> _manage(List<CuratedTag> allTags) async {
    final HomeView view = widget.view;
    final FavoriteTagsResult? result = await showFavoriteTagsManageSheet(
      context,
      curation: view.effectiveCuration,
      tags: allTags,
      prefs: view.prefs,
    );
    if (result == null || !mounted) {
      return;
    }
    await view.onCurationChanged(result.curation);
    await view.onPreferencesChanged(result.prefs);
  }

  Future<void> _togglePin(CuratedTag tag) async {
    final HomeView view = widget.view;
    final HomeTagCuration next = view.curation.withPinned(tag.key, !tag.pinned);
    await view.onCurationChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final HomeSnapshot snap = widget.snap;
    final HomeView view = widget.view;
    final ThemeData theme = Theme.of(context);
    final HomeTagCuration curation = view.effectiveCuration;

    final List<CuratedTag> allTags = buildCuratedTags(
      works: snap.works,
      kind: TagKind.freeform,
      curation: curation,
      groups: snap.tagGroups,
      canonical: snap.canonical,
      blockedTags: snap.blockedTags,
      spoilersOn: snap.spoilersOn,
      year: snap.year,
    );
    final List<CuratedTag> bookmarkTags = buildBookmarkTags(
      works: snap.works,
      blockedBookmarkTags: snap.blockedBookmarkTags,
      spoilersOn: snap.spoilersOn,
    );

    final List<CuratedTagView> views = <CuratedTagView>[
      CuratedTagView.mostCommon,
      CuratedTagView.mostLoved,
      CuratedTagView.risingThisYear,
      if (view.prefs.showDropTags) CuratedTagView.mostDropped,
    ];
    if (!views.contains(_view)) {
      _view = CuratedTagView.mostCommon;
    }
    final List<CuratedTag> shown = _bookmarkView
        ? bookmarkTags.take(12).toList(growable: false)
        : visibleTags(
            allTags,
            _view,
            includeDropped: view.prefs.showDropTags,
            limit: 12,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            if (!_bookmarkView)
              DropdownButton<CuratedTagView>(
                key: const ValueKey<String>('home-tags-view'),
                value: _view,
                isDense: true,
                isExpanded: MediaQuery.textScalerOf(context).scale(14) > 18,
                onChanged: (CuratedTagView? next) {
                  if (next != null) {
                    setState(() => _view = next);
                  }
                },
                items: <DropdownMenuItem<CuratedTagView>>[
                  for (final CuratedTagView v in views)
                    DropdownMenuItem<CuratedTagView>(
                      value: v,
                      child:
                          Text(tr(v.labelKey), overflow: TextOverflow.ellipsis),
                    ),
                ],
              ),
            FilterChip(
              key: const ValueKey<String>('home-tags-bookmarks'),
              label: Text(tr('home.tags.my_bookmark_tags')),
              selected: _bookmarkView,
              onSelected: (bool on) => setState(() => _bookmarkView = on),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (shown.isEmpty)
          HomeEmpty(
              text: _bookmarkView
                  ? tr('home.tags.no_bookmark_tags')
                  : tr('home.tags.empty'))
        else
          for (final CuratedTag tag in shown)
            _TagRow(
              tag: tag,
              bookmark: _bookmarkView,
              hideTitles: view.hideTitles,
              onTap: () {
                final Set<String> names = tag.filterNames.toSet();
                openHomeLibrary(
                  context,
                  _bookmarkView
                      ? WorkQuery(bookmarkTags: names)
                      : WorkQuery(tags: names),
                  tag.name,
                );
              },
              onPin: _bookmarkView ? null : () => _togglePin(tag),
              onWhy: () => showWhyTagListed(context, tag, _bookmarkView),
            ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('home-tags-manage'),
              onPressed: () => _manage(allTags),
              icon: const Icon(Icons.tune, size: 18),
              label: Text(tr('home.tags.manage')),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext _) =>
                      const BrowseListScreen(kind: BrowseKind.tags),
                ),
              ),
              child: Text(tr('home.common.see_all')),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          _bookmarkView
              ? tr('home.tags.bookmark_note')
              : tr('home.tags.curated_note',
                  <String, String>{'value1': '${view.prefs.tagMinFics}'}),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _TagRow extends StatelessWidget {
  const _TagRow({
    required this.tag,
    required this.bookmark,
    required this.hideTitles,
    required this.onTap,
    required this.onPin,
    required this.onWhy,
  });

  final CuratedTag tag;
  final bool bookmark;
  final bool hideTitles;
  final VoidCallback onTap;
  final VoidCallback? onPin;
  final VoidCallback onWhy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String detail = bookmark
        ? tr('home.tags.line', <String, String>{
            'value1': '${tag.ficCount}',
          })
        : tr('home.tags.line_rated', <String, String>{
            'value1': '${tag.ficCount}',
            'value2': tag.ratedCount == 0
                ? tr('home.tags.no_rating')
                : tag.averageRating.toStringAsFixed(1),
          });
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: InkWell(
              key: ValueKey<String>('home-tag-${tag.key}'),
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tag.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!bookmark)
            IconButton(
              key: ValueKey<String>('home-tag-pin-${tag.key}'),
              tooltip: tag.pinned ? tr('home.tags.unpin') : tr('home.tags.pin'),
              visualDensity: VisualDensity.compact,
              onPressed: onPin,
              icon: Icon(
                tag.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                size: 19,
              ),
            ),
          IconButton(
            key: ValueKey<String>('home-tag-why-${tag.key}'),
            tooltip: tr('home.tags.why'),
            visualDensity: VisualDensity.compact,
            onPressed: onWhy,
            icon: const Icon(Icons.info_outline, size: 18),
          ),
        ],
      ),
    );
  }
}

Widget buildFavoriteShipsCharactersWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final HomeTagCuration curation = view.effectiveCuration;
  final List<CuratedTag> shipsAll = buildCuratedTags(
    works: snap.works,
    kind: TagKind.relationship,
    curation: curation,
    groups: snap.tagGroups,
    canonical: snap.canonical,
    blockedTags: snap.blockedTags,
    spoilersOn: snap.spoilersOn,
    year: snap.year,
  );
  final List<CuratedTag> ships =
      visibleTags(shipsAll, CuratedTagView.mostLoved, limit: 6);
  final List<CuratedTag> charsAll = buildCuratedTags(
    works: snap.works,
    kind: TagKind.character,
    curation: curation,
    groups: snap.tagGroups,
    canonical: snap.canonical,
    characterMerges: snap.characterMerges,
    blockedTags: snap.blockedTags,
    spoilersOn: snap.spoilersOn,
    year: snap.year,
  );
  final List<CuratedTag> chars =
      visibleTags(charsAll, CuratedTagView.mostLoved, limit: 6);
  final ThemeData theme = Theme.of(context);
  Widget section(String label, List<CuratedTag> tags, bool isShip) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        if (tags.isEmpty)
          HomeEmpty(
              text: isShip
                  ? tr('home.ships.empty_ships')
                  : tr('home.ships.empty_chars'))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final CuratedTag tag in tags)
                ActionChip(
                  key: ValueKey<String>(
                      'home-${isShip ? 'ship' : 'char'}-${tag.key}'),
                  label: Text(
                    tag.ratedCount > 0
                        ? '${tag.name} · ${tag.ficCount} · ${tag.averageRating.toStringAsFixed(1)}'
                        : '${tag.name} · ${tag.ficCount}',
                  ),
                  onPressed: () {
                    if (isShip) {
                      TagPageScreen.open(context, tag.name, isShip: true);
                    } else {
                      openHomeLibrary(
                        context,
                        WorkQuery(tags: tag.filterNames.toSet()),
                        tag.name,
                      );
                    }
                  },
                ),
            ],
          ),
      ],
    );
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      section(tr('home.ships.ships'), ships, true),
      const SizedBox(height: 8),
      section(tr('home.ships.characters'), chars, false),
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (BuildContext _) =>
                  const BrowseListScreen(kind: BrowseKind.ships),
            ),
          ),
          child: Text(tr('home.common.see_all')),
        ),
      ),
    ],
  );
}

Widget buildFavoriteAuthorsWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<AuthorStat> authors = buildAuthors(
    works: snap.works,
    blockedAuthors: snap.blockedAuthors,
    year: snap.year,
  );
  final List<AuthorStat> shown = authors.take(8).toList(growable: false);
  final ThemeData theme = Theme.of(context);
  if (shown.isEmpty) {
    return HomeEmpty(text: tr('home.authors.empty'));
  }
  return Column(
    children: <Widget>[
      for (final AuthorStat author in shown)
        InkWell(
          key: ValueKey<String>('home-author-${author.name}'),
          onTap: () => openHomeLibrary(
            context,
            WorkQuery(search: author.name),
            author.name,
          ),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 16,
                  child: Text(
                    author.name.isEmpty ? '?' : author.name[0].toUpperCase(),
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        author.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        tr('home.authors.line', <String, String>{
                          'value1': '${author.ficCount}',
                          'value2': author.ratedCount == 0
                              ? tr('home.tags.no_rating')
                              : author.averageRating.toStringAsFixed(1),
                          'value3': '${author.favourites}',
                        }),
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (author.newWorks > 0)
                  HomePill(
                    text: tr('home.authors.new_works',
                        <String, String>{'value1': '${author.newWorks}'}),
                  ),
              ],
            ),
          ),
        ),
    ],
  );
}

Widget buildContentMixWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final ContentMix mix =
      buildContentMix(snap.works, spoilersOn: snap.spoilersOn);
  final ThemeData theme = Theme.of(context);
  if (mix.isEmpty && mix.withoutCategory == 0) {
    return HomeEmpty(text: tr('home.content_mix.empty'));
  }
  Widget bars(String title, List<NameCount> items) {
    final int max = items.fold<int>(
        0, (int best, NameCount n) => n.count > best ? n.count : best);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        if (items.isEmpty)
          HomeEmpty(text: tr('home.content_mix.none_yet'))
        else
          for (final NameCount item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 110,
                    child: Text(item.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  Expanded(
                    child: HomeProgressBar(
                      value: max <= 0 ? 0 : item.count / max,
                      height: 6,
                      label: item.name,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 32,
                    child: Text('${item.count}', textAlign: TextAlign.right),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      bars(tr('home.content_mix.ratings'), mix.ratings),
      const SizedBox(height: 8),
      bars(tr('home.content_mix.categories'), mix.categories),
      if (mix.withoutCategory > 0) ...<Widget>[
        const SizedBox(height: 4),
        Text(
          tr('home.content_mix.without_category',
              <String, String>{'value1': '${mix.withoutCategory}'}),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => FandomStatsScreen.open(context),
          child: Text(tr('home.common.open_stats')),
        ),
      ),
    ],
  );
}

Widget buildLengthLanguageWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final LengthSummary length =
      buildLengthSummary(snap.works, spoilersOn: snap.spoilersOn);
  final ThemeData theme = Theme.of(context);
  if (length.withWordCount == 0) {
    return HomeEmpty(text: tr('home.length.empty'));
  }
  Widget band(String label, int count) => Expanded(
        child: HomeStat(value: '$count', label: label),
      );
  final String longest = length.longestRead == null
      ? tr('home.length.no_longest')
      : tr('home.length.longest_value', <String, String>{
          'value1': homeTitle(length.longestRead!, view.hideTitles),
          'value2': formatNumber(length.longestRead!.wordCount ?? 0),
        });
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        children: <Widget>[
          band(tr('home.length.short'), length.short),
          band(tr('home.length.medium'), length.medium),
          band(tr('home.length.long'), length.long),
          band(tr('home.length.epic'), length.epic),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        tr('home.length.average', <String, String>{
          'value1': formatNumber(length.averageLength),
        }),
        style: theme.textTheme.bodyMedium,
      ),
      const SizedBox(height: 2),
      Text(longest, style: theme.textTheme.bodySmall),
      const SizedBox(height: 2),
      Text(
        tr('home.length.over_100k',
            <String, String>{'value1': '${length.over100k}'}),
        style: theme.textTheme.bodySmall,
      ),
      if (length.languages.isNotEmpty) ...<Widget>[
        const SizedBox(height: 8),
        Text(tr('home.length.languages'), style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: <Widget>[
            for (final NameCount lang in length.languages.take(8))
              HomePill(text: '${lang.name} ${lang.count}'),
          ],
        ),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => FandomStatsScreen.open(context),
          child: Text(tr('home.common.open_stats')),
        ),
      ),
    ],
  );
}

Widget buildSeriesProgressWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<SeriesProgress> list = snap.series.take(6).toList(growable: false);
  if (list.isEmpty) {
    return HomeEmpty(text: tr('home.series.empty'));
  }
  final ThemeData theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final SeriesProgress series in list)
        InkWell(
          onTap: () => SeriesScreen.open(context),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        series.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${series.read}/${series.total}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                HomeProgressBar(
                  value: series.total == 0 ? 0 : series.read / series.total,
                  height: 5,
                  label: series.name,
                ),
                const SizedBox(height: 3),
                Text(
                  series.next == null
                      ? tr('home.series.all_caught_up')
                      : tr('home.series.next', <String, String>{
                          'value1': homeTitle(series.next!, view.hideTitles),
                        }),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => SeriesScreen.open(context),
          child: Text(tr('home.common.see_all')),
        ),
      ),
    ],
  );
}

Widget buildShelvesWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<HomeShelf> shelves = snap.shelves;
  if (shelves.isEmpty) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        HomeEmpty(text: tr('home.shelves.empty')),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => const ShelvesScreen(),
              ),
            ),
            child: Text(tr('home.shelves.manage')),
          ),
        ),
      ],
    );
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final HomeShelf item in shelves)
        InkWell(
          key: ValueKey<String>('home-shelf-${item.shelf.id}'),
          onTap: () => OrganizeScreen.open(context),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    if (item.pinned)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(Icons.push_pin,
                            size: 15,
                            color: Theme.of(context).colorScheme.primary),
                      ),
                    Expanded(
                      child: Text(
                        item.shelf.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    HomePill(
                      text: tr('home.shelves.count',
                          <String, String>{'value1': '${item.count}'}),
                    ),
                  ],
                ),
                if (item.works.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      item.works
                          .map((Work w) => homeTitle(w, view.hideTitles))
                          .join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (BuildContext _) => const ShelvesScreen(),
            ),
          ),
          child: Text(tr('home.shelves.manage')),
        ),
      ),
    ],
  );
}

Widget buildExploreTagsWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<CuratedTag> all = buildCuratedTags(
    works: snap.works,
    kind: TagKind.freeform,
    curation: view.effectiveCuration,
    groups: snap.tagGroups,
    canonical: snap.canonical,
    blockedTags: snap.blockedTags,
    spoilersOn: snap.spoilersOn,
    year: snap.year,
  );
  final List<CuratedTag> tags =
      visibleTags(all, CuratedTagView.mostCommon, limit: 20);
  if (tags.isEmpty) {
    return HomeEmpty(text: tr('home.explore.empty'));
  }
  return Wrap(
    spacing: 6,
    runSpacing: 6,
    children: <Widget>[
      for (final CuratedTag tag in tags)
        ActionChip(
          key: ValueKey<String>('home-explore-${tag.key}'),
          label: Text(tag.name),
          onPressed: () => openHomeLibrary(
            context,
            WorkQuery(tags: tag.filterNames.toSet()),
            tag.name,
          ),
        ),
    ],
  );
}

Widget buildOldestUnreadWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<Work> list = snap.oldestUnread;
  if (list.isEmpty) {
    return HomeEmpty(text: tr('home.oldest.empty'));
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final Work work in list.take(6))
        HomeWorkLine(
          work: work,
          hideTitles: view.hideTitles,
          onTap: () => openHomeWork(context, work),
          subtitle: tr('home.oldest.bookmarked', <String, String>{
            'value1': timeAgo(work.bookmarkedAt ?? work.createdAt),
          }),
          trailing: IconButton(
            key: ValueKey<String>('home-oldest-add-${work.id}'),
            tooltip: tr('home.up_next.add'),
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              await homeAddToUpNext(context, work);
              await view.onChanged();
            },
            icon: const Icon(Icons.playlist_add),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const ValueKey<String>('home-open-cleanup'),
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (BuildContext _) => const BookmarkCleanupScreen(),
            ),
          ),
          child: Text(tr('home.oldest.cleanup')),
        ),
      ),
    ],
  );
}

Widget buildFavoritesNoDownloadWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  return _FavoritesNoDownload(snap: snap, view: view);
}

class _FavoritesNoDownload extends StatefulWidget {
  const _FavoritesNoDownload({required this.snap, required this.view});

  final HomeSnapshot snap;
  final HomeView view;

  @override
  State<_FavoritesNoDownload> createState() => _FavoritesNoDownloadState();
}

class _FavoritesNoDownloadState extends State<_FavoritesNoDownload> {
  final Set<int> _busy = <int>{};

  @override
  Widget build(BuildContext context) {
    final List<Work> list = widget.snap.favoritesNoDownload;
    if (list.isEmpty) {
      return HomeEmpty(text: tr('home.no_download.empty'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final Work work in list.take(6))
          HomeWorkLine(
            work: work,
            hideTitles: widget.view.hideTitles,
            onTap: () => openHomeWork(context, work),
            subtitle: work.isWip && !work.isFavorite
                ? tr('home.no_download.wip_no_copy')
                : tr('home.no_download.favorite_no_copy'),
            trailing: FilledButton.tonal(
              key: ValueKey<String>('home-download-${work.id}'),
              onPressed: work.id == null || _busy.contains(work.id)
                  ? null
                  : () async {
                      final int id = work.id!;
                      setState(() => _busy.add(id));
                      final bool ok = await homeDownload(context, work);
                      if (mounted) {
                        setState(() => _busy.remove(id));
                      }
                      if (ok && context.mounted) {
                        homeSnack(context, tr('home.no_download.started'));
                      }
                      await widget.view.onChanged();
                    },
              child: Text(tr('home.no_download.download')),
            ),
          ),
      ],
    );
  }
}

Widget buildRecentlyFinishedWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<Work> list = snap.recentlyFinished;
  if (list.isEmpty) {
    return HomeEmpty(text: tr('home.recently_finished.empty'));
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final Work work in list.take(5))
        HomeWorkLine(
          work: work,
          hideTitles: view.hideTitles,
          onTap: () => openHomeWork(context, work),
          subtitle: tr('home.recently_finished.line', <String, String>{
            'value1': formatDay(work.dateFinished ?? work.updatedAt),
          }),
          trailing: IconButton(
            key: ValueKey<String>('home-finished-link-${work.id}'),
            tooltip: tr('home.fic.copy_ao3_link'),
            visualDensity: VisualDensity.compact,
            onPressed: () => copyAo3Link(context, work),
            icon: const Icon(Icons.link),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          tr('home.recently_finished.reminder'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    ],
  );
}

Widget buildRereadFavoriteWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  return _RereadFavorite(snap: snap, view: view);
}

class _RereadFavorite extends StatefulWidget {
  const _RereadFavorite({required this.snap, required this.view});

  final HomeSnapshot snap;
  final HomeView view;

  @override
  State<_RereadFavorite> createState() => _RereadFavoriteState();
}

class _RereadFavoriteState extends State<_RereadFavorite> {
  int _seed = 1;

  Work? _pick() {
    final List<Work> pool = widget.snap.rereadFavorites;
    if (pool.isEmpty) {
      return null;
    }
    return pool[math.Random(_seed).nextInt(pool.length)];
  }

  @override
  Widget build(BuildContext context) {
    final Work? work = _pick();
    if (work == null) {
      return HomeEmpty(text: tr('home.reread.empty'));
    }
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        HomeWorkLine(
          work: work,
          hideTitles: widget.view.hideTitles,
          onTap: () => openHomeWork(context, work),
          subtitle: work.personalRating == null
              ? tr('home.reread.favorite')
              : tr('home.reread.favorite_rated', <String, String>{
                  'value1': '${work.personalRating}',
                }),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('home-reread-shuffle'),
              onPressed: () => setState(() => _seed++),
              icon: const Icon(Icons.shuffle, size: 18),
              label: Text(tr('home.random.shuffle')),
            ),
            FilledButton.tonal(
              key: ValueKey<String>('home-reread-open-${work.id}'),
              onPressed: () {
                if (work.isDownloaded) {
                  resumeWork(context, work);
                } else {
                  openHomeWork(context, work);
                }
              },
              child: Text(tr('home.reread.read_again')),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          tr('home.reread.note'),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

Widget buildCollectionsChallengesWidget(
  BuildContext context,
  HomeSnapshot snap,
  HomeView view,
) {
  final List<CollectionProgress> list =
      snap.collections.take(8).toList(growable: false);
  if (list.isEmpty) {
    return HomeEmpty(text: tr('home.collections.empty'));
  }
  final ThemeData theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final CollectionProgress item in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext _) =>
                    const BrowseListScreen(kind: BrowseKind.collections),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (item.isChallenge)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: HomePill(text: tr('home.collections.challenge')),
                      ),
                    const SizedBox(width: 6),
                    Text('${item.read}/${item.total}',
                        style: theme.textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 4),
                HomeProgressBar(
                  value: item.fraction,
                  height: 5,
                  label: item.name,
                ),
              ],
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (BuildContext _) =>
                  const BrowseListScreen(kind: BrowseKind.collections),
            ),
          ),
          child: Text(tr('home.common.see_all')),
        ),
      ),
    ],
  );
}
