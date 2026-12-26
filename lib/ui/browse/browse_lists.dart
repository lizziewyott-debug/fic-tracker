/// Browse pages for the side rail: fandoms, ships and characters, authors,
/// tags, series and collections.
///
/// Everything is read from the saved library only. Nothing is sent to AO3 and
/// no tag on a fic is changed. Tapping a row opens the tag page or the Library
/// already filtered to match.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/home/home_insights.dart';
import '../../core/home/home_layout.dart';
import '../../core/home/tag_curation.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';
import '../../core/org/org_store.dart';
import '../../core/safety/block_filter.dart';
import '../../core/tags/tag_merge_store.dart';
import '../library/library_screen.dart';
import '../org/organize_screen.dart';
import '../series/series_screen.dart';
import 'tag_page_screen.dart';

enum BrowseKind { fandoms, ships, authors, tags, series, collections }

class BrowseListScreen extends StatefulWidget {
  const BrowseListScreen({super.key, required this.kind});

  final BrowseKind kind;

  @override
  State<BrowseListScreen> createState() => _BrowseListScreenState();
}

class _BrowseListScreenState extends State<BrowseListScreen> {
  bool _loading = true;
  String? _problem;

  List<FandomStat> _fandoms = const <FandomStat>[];
  List<CuratedTag> _ships = const <CuratedTag>[];
  List<CuratedTag> _characters = const <CuratedTag>[];
  List<AuthorStat> _authors = const <AuthorStat>[];
  List<CuratedTag> _tags = const <CuratedTag>[];
  List<SeriesGroup> _series = const <SeriesGroup>[];
  List<CollectionProgress> _collections = const <CollectionProgress>[];

  String get _titleKey {
    switch (widget.kind) {
      case BrowseKind.fandoms:
        return 'browse.list.title.fandoms';
      case BrowseKind.ships:
        return 'browse.list.title.ships';
      case BrowseKind.authors:
        return 'browse.list.title.authors';
      case BrowseKind.tags:
        return 'browse.list.title.tags';
      case BrowseKind.series:
        return 'browse.list.title.series';
      case BrowseKind.collections:
        return 'browse.list.title.collections';
    }
  }

  String get _emptyKey {
    switch (widget.kind) {
      case BrowseKind.fandoms:
        return 'browse.list.empty.fandoms';
      case BrowseKind.ships:
        return 'browse.list.empty.ships';
      case BrowseKind.authors:
        return 'browse.list.empty.authors';
      case BrowseKind.tags:
        return 'browse.list.empty.tags';
      case BrowseKind.series:
        return 'browse.list.empty.series';
      case BrowseKind.collections:
        return 'browse.list.empty.collections';
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _problem = null;
      });
    }
    try {
      final AppScope scope = AppScope.of(context);
      final List<Work> all = await scope.workDao.all();
      final OrgStore org = OrgStore(scope.database, scope.workDao);
      final BlockFilter block = await org.blockFilter();
      final List<Work> visible = block.apply(<Work>[
        for (final Work work in all)
          if (!work.isHidden && !work.isDeletedOnAo3) work,
      ]);
      switch (widget.kind) {
        case BrowseKind.fandoms:
          _fandoms = buildFandoms(
            works: visible,
            rank: FandomRank.count,
            blockedTags: block.tags,
            spoilersOn: await org.spoilersOn(),
          );
        case BrowseKind.ships:
          final List<CuratedTag> shipTags = buildCuratedTags(
            works: visible,
            kind: TagKind.relationship,
            curation: const HomeTagCuration(),
            blockedTags: block.tags,
          );
          _ships = visibleTags(
            shipTags,
            CuratedTagView.mostCommon,
            limit: 200,
          );
          Map<String, String> merges = const <String, String>{};
          try {
            merges = await TagMergeStore.fromAppDatabase(scope.database)
                .characterMerges();
          } on Object {
            merges = const <String, String>{};
          }
          final List<CuratedTag> characterTags = buildCuratedTags(
            works: visible,
            kind: TagKind.character,
            curation: const HomeTagCuration(),
            characterMerges: merges,
            blockedTags: block.tags,
          );
          _characters = visibleTags(
            characterTags,
            CuratedTagView.mostCommon,
            limit: 200,
          );
        case BrowseKind.authors:
          _authors =
              buildAuthors(works: visible, blockedAuthors: block.authors);
        case BrowseKind.tags:
          final List<CuratedTag> tagTags = buildCuratedTags(
            works: visible,
            kind: TagKind.freeform,
            curation: const HomeTagCuration(),
            blockedTags: block.tags,
          );
          _tags = visibleTags(
            tagTags,
            CuratedTagView.mostCommon,
            limit: 200,
          );
        case BrowseKind.series:
          _series = await org.series();
        case BrowseKind.collections:
          _collections = buildCollections(visible);
      }
      if (!mounted) {
        return;
      }
      setState(() => _loading = false);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _problem = tr('browse.list.problem',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  void _openLibrary(WorkQuery query) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => LibraryScreen(initialQuery: query),
      ),
    );
  }

  String _rating(double value) => value.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr(_titleKey))),
      body: _loading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(tr('browse.list.loading')),
                ],
              ),
            )
          : _problem != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(_problem!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(tr('common.tryAgain')),
                        ),
                      ],
                    ),
                  ),
                )
              : _body(theme),
    );
  }

  Widget _body(ThemeData theme) {
    final List<Widget> children = <Widget>[];
    switch (widget.kind) {
      case BrowseKind.fandoms:
        for (final FandomStat stat in _fandoms) {
          final String detail =
              tr('browse.list.fandom.read_unread', <String, String>{
            'value1': '${stat.read}',
            'value2': '${stat.unread}',
          });
          children.add(ListTile(
            key: ValueKey<String>('browse-fandom-${stat.name}'),
            title: Row(
              children: <Widget>[
                Expanded(child: Text(stat.name)),
                if (stat.isNewThisYear)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Chip(
                      label: Text(tr('browse.list.fandom.new')),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SizedBox(height: 4),
                Text(tr('browse.list.fics',
                    <String, String>{'value1': '${stat.fics}'})),
                Text(detail),
                if (stat.ratedCount > 0)
                  Text(tr('browse.list.fandom.avg_rating',
                      <String, String>{'value1': _rating(stat.averageRating)})),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: stat.readFraction,
                  semanticsLabel: detail,
                ),
              ],
            ),
            onTap: () => TagPageScreen.open(
              context,
              stat.name,
              isShip: false,
            ),
          ));
        }
      case BrowseKind.ships:
        if (_ships.isNotEmpty) {
          children.add(Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              tr('browse.list.section.ships'),
              style: theme.textTheme.titleMedium,
            ),
          ));
          for (final CuratedTag tag in _ships) {
            children.add(_tagTile(
              theme,
              tag,
              keyPrefix: 'browse-ship',
              onTap: () => TagPageScreen.open(
                context,
                tag.originalName,
                isShip: true,
              ),
            ));
          }
        }
        if (_characters.isNotEmpty) {
          children.add(Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              tr('browse.list.section.characters'),
              style: theme.textTheme.titleMedium,
            ),
          ));
          for (final CuratedTag tag in _characters) {
            children.add(_tagTile(
              theme,
              tag,
              keyPrefix: 'browse-character',
              onTap: () =>
                  _openLibrary(WorkQuery(tags: tag.filterNames.toSet())),
            ));
          }
        }
      case BrowseKind.authors:
        for (final AuthorStat stat in _authors) {
          children.add(ListTile(
            key: ValueKey<String>('browse-author-${stat.name}'),
            title: Text(stat.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(tr('browse.list.author.detail', <String, String>{
                  'value1': '${stat.ficCount}',
                  'value2': '${stat.favourites}',
                })),
                if (stat.ratedCount > 0)
                  Text(tr('browse.list.author.rating',
                      <String, String>{'value1': _rating(stat.averageRating)})),
                if (stat.newWorks > 0)
                  Text(tr('browse.list.author.new',
                      <String, String>{'value1': '${stat.newWorks}'})),
              ],
            ),
            onTap: () => _openLibrary(WorkQuery(search: stat.name)),
          ));
        }
      case BrowseKind.tags:
        for (final CuratedTag tag in _tags) {
          children.add(_tagTile(
            theme,
            tag,
            keyPrefix: 'browse-tag',
            onTap: () => _openLibrary(WorkQuery(tags: tag.filterNames.toSet())),
          ));
        }
      case BrowseKind.series:
        for (final SeriesGroup group in _series) {
          final Work? next = group.nextToRead;
          children.add(ListTile(
            key: ValueKey<String>('browse-series-${group.name}'),
            title: Text(group.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(tr('browse.list.series.total',
                    <String, String>{'value1': '${group.works.length}'})),
                if (group.missing.isNotEmpty)
                  Text(tr('browse.list.series.missing',
                      <String, String>{'value1': '${group.missing.length}'})),
                if (next != null)
                  Text(tr('browse.list.series.next',
                      <String, String>{'value1': next.title})),
              ],
            ),
            onTap: () => SeriesScreen.open(context),
          ));
        }
      case BrowseKind.collections:
        for (final CollectionProgress collection in _collections) {
          children.add(ListTile(
            key: ValueKey<String>('browse-collection-${collection.name}'),
            title: Row(
              children: <Widget>[
                Expanded(child: Text(collection.name)),
                if (collection.isChallenge)
                  Chip(
                    label: Text(tr('browse.list.collection.challenge')),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SizedBox(height: 4),
                Text(tr('browse.list.collection.progress', <String, String>{
                  'value1': '${collection.read}',
                  'value2': '${collection.total}',
                })),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: collection.fraction),
              ],
            ),
          ));
        }
        children.add(Padding(
          padding: const EdgeInsets.all(16),
          child: OutlinedButton.icon(
            onPressed: () => OrganizeScreen.open(context),
            icon: const Icon(Icons.collections_bookmark_outlined),
            label: Text(tr('browse.list.open_organize')),
          ),
        ));
    }

    if (children.isEmpty ||
        (widget.kind == BrowseKind.collections && _collections.isEmpty)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr(_emptyKey),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
        ),
      );
    }
    return ListView(children: children);
  }

  Widget _tagTile(
    ThemeData theme,
    CuratedTag tag, {
    required String keyPrefix,
    required VoidCallback onTap,
  }) {
    final String count = tr('browse.list.tag.detail',
        <String, String>{'value1': '${tag.ficCount}'});
    return ListTile(
      key: ValueKey<String>('$keyPrefix-${tag.key}'),
      title: Text(tag.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(count),
          if (tag.ratedCount > 0)
            Text(tr('browse.list.tag.avg_rating',
                <String, String>{'value1': _rating(tag.averageRating)})),
        ],
      ),
      onTap: onTap,
    );
  }
}
