/// Home: the main page, built from widgets I can show, hide, reorder and
/// resize. Each widget loads from saved data and opens at once with a
/// placeholder while the library is read.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/home/home_layout.dart';
import '../../core/home/home_snapshot.dart';
import '../../core/home/tag_curation.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/enums.dart';
import '../../core/models/work_query.dart';
import '../browse/browse_lists.dart';
import '../bulk/bulk_history_screen.dart';
import '../goals/goals_screen.dart';
import '../looking/reading_calendar_screen.dart';
import '../org/shelves_screen.dart';
import '../reading/currently_reading_screen.dart';
import '../series/series_screen.dart';
import '../settings/ao3_screen.dart';
import '../shell/shell_pages.dart' show UpNextPage;
import '../stats/fandom_stats_screen.dart';
import '../taste/taste_screen.dart';
import '../tbr/tbr_screen.dart';
import '../wip/wip_tracker_screen.dart';
import 'bookmark_cleanup_screen.dart';
import 'home_common.dart';
import 'home_customize_sheet.dart';
import 'home_widgets_a.dart';
import 'home_widgets_b.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  AppScope? _scope;
  HomeLayout _layout = HomeLayout.defaults();
  HomePreferences _prefs = const HomePreferences();
  HomeTagCuration _curation = const HomeTagCuration();
  HomeSnapshot? _snap;
  bool _chromeLoaded = false;
  String? _error;
  int _loadToken = 0;
  final Set<HomeWidgetId> _collapsed = <HomeWidgetId>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final AppScope scope = AppScope.of(context);
    if (!identical(scope, _scope)) {
      _scope?.libraryRevision.removeListener(_onLibraryChanged);
      _scope = scope;
      scope.libraryRevision.addListener(_onLibraryChanged);
      _load(chrome: true);
    }
  }

  @override
  void dispose() {
    _scope?.libraryRevision.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    _load();
  }

  Future<void> _load({bool chrome = false}) async {
    final AppScope? scope = _scope;
    if (scope == null) {
      return;
    }
    final int token = ++_loadToken;
    if (chrome) {
      final HomeLayoutStore store = HomeLayoutStore(scope.settingsDao);
      try {
        final HomeLayout layout = await store.loadLayout();
        final HomePreferences prefs = await store.loadPreferences();
        final HomeTagCuration curation =
            await HomeTagCurationStore(scope.settingsDao).load();
        if (!mounted || token != _loadToken) {
          return;
        }
        setState(() {
          _layout = layout;
          _prefs = prefs;
          _curation = curation;
          _chromeLoaded = true;
        });
      } on Object {
        if (!mounted || token != _loadToken) {
          return;
        }
        setState(() => _chromeLoaded = true);
      }
    }
    try {
      final HomeSnapshot snap = await HomeSnapshot.load(scope);
      if (!mounted || token != _loadToken) {
        return;
      }
      setState(() {
        _snap = snap;
        _error = null;
      });
    } on Object catch (error) {
      if (!mounted || token != _loadToken) {
        return;
      }
      setState(() => _error = describeProblem(error).message);
    }
  }

  Future<void> _savePreferences(HomePreferences prefs) async {
    final AppScope? scope = _scope;
    if (scope == null) {
      return;
    }
    await HomeLayoutStore(scope.settingsDao).savePreferences(prefs);
    if (mounted) {
      setState(() => _prefs = prefs);
    }
  }

  Future<void> _saveCuration(HomeTagCuration next) async {
    final AppScope? scope = _scope;
    if (scope == null) {
      return;
    }
    await HomeTagCurationStore(scope.settingsDao).save(next);
    if (mounted) {
      setState(() => _curation = next);
    }
  }

  void _toggleCollapse(HomeWidgetId id) {
    setState(() {
      if (!_collapsed.add(id)) {
        _collapsed.remove(id);
      }
    });
  }

  Future<void> _customize() async {
    final HomeCustomizeResult? result = await showHomeCustomizeSheet(
      context,
      layout: _layout,
      prefs: _prefs,
    );
    if (result == null || !mounted) {
      return;
    }
    final AppScope? scope = _scope;
    if (scope != null) {
      final HomeLayoutStore store = HomeLayoutStore(scope.settingsDao);
      await store.saveLayout(result.layout);
      await store.savePreferences(result.prefs);
    }
    if (mounted) {
      setState(() {
        _layout = result.layout;
        _prefs = result.prefs;
      });
    }
  }

  IconData _iconFor(HomeWidgetId id) {
    switch (id) {
      case HomeWidgetId.continueReading:
        return Icons.auto_stories_outlined;
      case HomeWidgetId.upNext:
        return Icons.queue_play_next_outlined;
      case HomeWidgetId.needsAttention:
        return Icons.notification_important_outlined;
      case HomeWidgetId.syncStatus:
        return Icons.sync_outlined;
      case HomeWidgetId.goals:
        return Icons.flag_outlined;
      case HomeWidgetId.thisWeek:
        return Icons.calendar_view_week_outlined;
      case HomeWidgetId.libraryGlance:
        return Icons.local_library_outlined;
      case HomeWidgetId.updatesDue:
        return Icons.update_outlined;
      case HomeWidgetId.recentlyAdded:
        return Icons.add_circle_outline;
      case HomeWidgetId.recentlyRead:
        return Icons.chrome_reader_mode_outlined;
      case HomeWidgetId.recentlyChanged:
        return Icons.compare_arrows_outlined;
      case HomeWidgetId.tasteSnapshot:
        return Icons.favorite_outline;
      case HomeWidgetId.onThisDay:
        return Icons.history_outlined;
      case HomeWidgetId.tbrHighlights:
        return Icons.bookmark_outline;
      case HomeWidgetId.randomTbr:
        return Icons.shuffle_outlined;
      case HomeWidgetId.recentBulk:
        return Icons.undo_outlined;
      case HomeWidgetId.quickAdd:
        return Icons.link_outlined;
      case HomeWidgetId.fandoms:
        return Icons.explore_outlined;
      case HomeWidgetId.favoriteTags:
        return Icons.sell_outlined;
      case HomeWidgetId.favoriteShipsCharacters:
        return Icons.diversity_3_outlined;
      case HomeWidgetId.favoriteAuthors:
        return Icons.edit_outlined;
      case HomeWidgetId.contentMix:
        return Icons.donut_large_outlined;
      case HomeWidgetId.lengthLanguage:
        return Icons.straighten_outlined;
      case HomeWidgetId.seriesProgress:
        return Icons.collections_bookmark_outlined;
      case HomeWidgetId.shelves:
        return Icons.shelves;
      case HomeWidgetId.exploreTags:
        return Icons.cloud_outlined;
      case HomeWidgetId.oldestUnread:
        return Icons.hourglass_bottom_outlined;
      case HomeWidgetId.favoritesNoDownload:
        return Icons.download_for_offline_outlined;
      case HomeWidgetId.recentlyFinished:
        return Icons.task_alt_outlined;
      case HomeWidgetId.rereadFavorite:
        return Icons.replay_outlined;
      case HomeWidgetId.collectionsChallenges:
        return Icons.emoji_events_outlined;
    }
  }

  Future<void> _pushAndRefresh(Widget page, HomeView view) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (BuildContext _) => page),
    );
    await view.onChanged();
  }

  VoidCallback? _titleTapFor(
    BuildContext context,
    HomeWidgetId id,
    HomeView view,
  ) {
    switch (id) {
      case HomeWidgetId.continueReading:
        return () async {
          await CurrentlyReadingScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.upNext:
        return () => _pushAndRefresh(const UpNextPage(), view);
      case HomeWidgetId.syncStatus:
        return () => _pushAndRefresh(const Ao3Screen(), view);
      case HomeWidgetId.goals:
        return () async {
          await GoalsScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.thisWeek:
        return () async {
          await ReadingCalendarScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.libraryGlance:
        return () async {
          await openHomeLibrary(
              context, const WorkQuery(), tr('home.glance.all_fics'));
          await view.onChanged();
        };
      case HomeWidgetId.updatesDue:
        return () async {
          await WipTrackerScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.recentlyAdded:
        return () async {
          await openHomeLibrary(
              context, const WorkQuery(), tr('home.recent.recently_added'));
          await view.onChanged();
        };
      case HomeWidgetId.recentlyRead:
        return () async {
          await CurrentlyReadingScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.recentlyChanged:
        return () => _pushAndRefresh(const Ao3Screen(), view);
      case HomeWidgetId.tasteSnapshot:
        return () async {
          await TasteScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.tbrHighlights:
      case HomeWidgetId.randomTbr:
        return () async {
          await TbrScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.recentBulk:
        return () async {
          await BulkHistoryScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.fandoms:
        return () => _pushAndRefresh(
            const BrowseListScreen(kind: BrowseKind.fandoms), view);
      case HomeWidgetId.favoriteTags:
      case HomeWidgetId.exploreTags:
        return () => _pushAndRefresh(
            const BrowseListScreen(kind: BrowseKind.tags), view);
      case HomeWidgetId.favoriteShipsCharacters:
        return () => _pushAndRefresh(
            const BrowseListScreen(kind: BrowseKind.ships), view);
      case HomeWidgetId.favoriteAuthors:
        return () => _pushAndRefresh(
            const BrowseListScreen(kind: BrowseKind.authors), view);
      case HomeWidgetId.contentMix:
      case HomeWidgetId.lengthLanguage:
        return () async {
          await FandomStatsScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.seriesProgress:
        return () async {
          await SeriesScreen.open(context);
          await view.onChanged();
        };
      case HomeWidgetId.shelves:
        return () => _pushAndRefresh(const ShelvesScreen(), view);
      case HomeWidgetId.oldestUnread:
        return () => _pushAndRefresh(const BookmarkCleanupScreen(), view);
      case HomeWidgetId.favoritesNoDownload:
        return () async {
          await openHomeLibrary(
            context,
            const WorkQuery(favoritesOnly: true),
            tr('home.glance.favorites'),
          );
          await view.onChanged();
        };
      case HomeWidgetId.recentlyFinished:
        return () async {
          await openHomeLibrary(
            context,
            const WorkQuery(statuses: <ReadingStatus>{ReadingStatus.read}),
            tr('home.recently_finished.title'),
          );
          await view.onChanged();
        };
      case HomeWidgetId.rereadFavorite:
        return () async {
          await openHomeLibrary(
            context,
            const WorkQuery(favoritesOnly: true),
            tr('home.glance.favorites'),
          );
          await view.onChanged();
        };
      case HomeWidgetId.collectionsChallenges:
        return () => _pushAndRefresh(
            const BrowseListScreen(kind: BrowseKind.collections), view);
      case HomeWidgetId.needsAttention:
      case HomeWidgetId.onThisDay:
      case HomeWidgetId.quickAdd:
        return null;
    }
  }

  Widget _childFor(
    BuildContext context,
    HomeWidgetId id,
    HomeSnapshot snap,
    HomeView view,
  ) {
    switch (id) {
      case HomeWidgetId.continueReading:
        return buildContinueReadingWidget(context, snap, view);
      case HomeWidgetId.upNext:
        return buildUpNextWidget(context, snap, view);
      case HomeWidgetId.needsAttention:
        return buildNeedsAttentionWidget(context, snap, view);
      case HomeWidgetId.syncStatus:
        return buildSyncStatusWidget(context, snap, view);
      case HomeWidgetId.goals:
        return buildGoalsWidget(context, snap, view);
      case HomeWidgetId.thisWeek:
        return buildThisWeekWidget(context, snap, view);
      case HomeWidgetId.libraryGlance:
        return buildLibraryGlanceWidget(context, snap, view);
      case HomeWidgetId.updatesDue:
        return buildUpdatesDueWidget(context, snap, view);
      case HomeWidgetId.recentlyAdded:
        return buildRecentlyAddedWidget(context, snap, view);
      case HomeWidgetId.recentlyRead:
        return buildRecentlyReadWidget(context, snap, view);
      case HomeWidgetId.recentlyChanged:
        return buildRecentlyChangedWidget(context, snap, view);
      case HomeWidgetId.tasteSnapshot:
        return buildTasteSnapshotWidget(context, snap, view);
      case HomeWidgetId.onThisDay:
        return buildOnThisDayWidget(context, snap, view);
      case HomeWidgetId.tbrHighlights:
        return buildTbrHighlightsWidget(context, snap, view);
      case HomeWidgetId.randomTbr:
        return buildRandomTbrWidget(context, snap, view);
      case HomeWidgetId.recentBulk:
        return buildRecentBulkWidget(context, snap, view);
      case HomeWidgetId.quickAdd:
        return buildQuickAddWidget(context, snap, view);
      case HomeWidgetId.fandoms:
        return buildFandomsWidget(context, snap, view);
      case HomeWidgetId.favoriteTags:
        return buildFavoriteTagsWidget(context, snap, view);
      case HomeWidgetId.favoriteShipsCharacters:
        return buildFavoriteShipsCharactersWidget(context, snap, view);
      case HomeWidgetId.favoriteAuthors:
        return buildFavoriteAuthorsWidget(context, snap, view);
      case HomeWidgetId.contentMix:
        return buildContentMixWidget(context, snap, view);
      case HomeWidgetId.lengthLanguage:
        return buildLengthLanguageWidget(context, snap, view);
      case HomeWidgetId.seriesProgress:
        return buildSeriesProgressWidget(context, snap, view);
      case HomeWidgetId.shelves:
        return buildShelvesWidget(context, snap, view);
      case HomeWidgetId.exploreTags:
        return buildExploreTagsWidget(context, snap, view);
      case HomeWidgetId.oldestUnread:
        return buildOldestUnreadWidget(context, snap, view);
      case HomeWidgetId.favoritesNoDownload:
        return buildFavoritesNoDownloadWidget(context, snap, view);
      case HomeWidgetId.recentlyFinished:
        return buildRecentlyFinishedWidget(context, snap, view);
      case HomeWidgetId.rereadFavorite:
        return buildRereadFavoriteWidget(context, snap, view);
      case HomeWidgetId.collectionsChallenges:
        return buildCollectionsChallengesWidget(context, snap, view);
    }
  }

  Widget _header(BuildContext context, HomeView view, {required bool wide}) {
    final ThemeData theme = Theme.of(context);
    final HomeSnapshot? snap = _snap;
    final String updated = snap == null
        ? tr('home.header.loading')
        : tr('home.header.last_updated',
            <String, String>{'value1': formatDayTime(snap.loadedAt)});
    // A Wrap lets the title, time and buttons share a row on a wide screen
    // and move onto extra lines on a phone or with large text.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: <Widget>[
        if (wide)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text(tr('home.header.title'),
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
        Text(
          updated,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextButton.icon(
              key: const ValueKey<String>('home-customize'),
              onPressed: _customize,
              icon: const Icon(Icons.tune, size: 18),
              label: Text(tr('home.header.customize')),
            ),
            IconButton(
              key: const ValueKey<String>('home-refresh'),
              tooltip: tr('home.header.refresh'),
              onPressed: () => _load(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final HomeView view = HomeView(
      prefs: _prefs,
      curation: _curation,
      collapsible: false,
      collapsed: _collapsed,
      onChanged: () => _load(),
      onCurationChanged: _saveCuration,
      onPreferencesChanged: _savePreferences,
      onToggleCollapse: _toggleCollapse,
    );
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double width = constraints.maxWidth;
          final int columns = width >= 1250 ? 3 : (width >= 700 ? 2 : 1);
          final bool collapsible = columns == 1;
          final double gap = view.compact ? 8 : 12;
          final double edge = view.compact ? 10 : 16;
          final double colWidth =
              (width - edge * 2 - gap * (columns - 1)) / columns;
          final Widget header = Padding(
            padding: EdgeInsets.fromLTRB(edge, view.compact ? 6 : 10, edge, 4),
            child: _header(context, view, wide: columns > 1),
          );

          if (_snap == null) {
            final List<HomeWidgetConfig> placeholders = _chromeLoaded
                ? _layout.visibleWidgets
                : HomeLayout.defaults().visibleWidgets;
            final List<Widget> cards = <Widget>[];
            for (final HomeWidgetConfig config in placeholders) {
              if (config.id == HomeWidgetId.contentMix &&
                  _prefs.contentMixHidden) {
                continue;
              }
              final int span = columns <= 1
                  ? 1
                  : (config.span >= 2 ? 2 : 1).clamp(1, columns);
              final double cardWidth =
                  span <= 1 ? colWidth : colWidth * span + gap * (span - 1);
              cards.add(SizedBox(
                width: cardWidth,
                child: HomeLoadingCard(
                  title: tr(config.id.titleKey),
                  icon: _iconFor(config.id),
                  compact: view.compact,
                  eInk: view.eInk,
                ),
              ));
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                header,
                if (_error != null)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: edge),
                    child: Text(
                      tr('home.header.load_failed',
                          <String, String>{'value1': _error!}),
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                        edge, 8, edge, view.compact ? 16 : 28),
                    child: Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: cards,
                    ),
                  ),
                ),
              ],
            );
          }

          final HomeSnapshot snap = _snap!;
          final HomeView liveView = HomeView(
            prefs: _prefs,
            curation: _curation,
            collapsible: collapsible,
            collapsed: _collapsed,
            onChanged: () => _load(),
            onCurationChanged: _saveCuration,
            onPreferencesChanged: _savePreferences,
            onToggleCollapse: _toggleCollapse,
          );
          final List<Widget> cards = <Widget>[];
          for (final HomeWidgetConfig config in _layout.visibleWidgets) {
            if (config.id == HomeWidgetId.contentMix &&
                _prefs.contentMixHidden) {
              continue;
            }
            final int span =
                columns <= 1 ? 1 : (config.span >= 2 ? 2 : 1).clamp(1, columns);
            final double cardWidth =
                span <= 1 ? colWidth : colWidth * span + gap * (span - 1);
            cards.add(SizedBox(
              width: cardWidth,
              child: HomeWidgetCard(
                widgetId: config.id.key,
                title: tr(config.id.titleKey),
                icon: _iconFor(config.id),
                compact: liveView.compact,
                eInk: liveView.eInk,
                onTitleTap: _titleTapFor(context, config.id, liveView),
                collapsible: collapsible,
                collapsed: _collapsed.contains(config.id),
                onToggleCollapse: () => _toggleCollapse(config.id),
                child: _childFor(context, config.id, snap, liveView),
              ),
            ));
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              header,
              if (_error != null)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: edge),
                  child: Text(
                    tr('home.header.load_failed',
                        <String, String>{'value1': _error!}),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  key: const ValueKey<String>('home-refresh-indicator'),
                  onRefresh: () => _load(),
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                        edge, 8, edge, view.compact ? 16 : 28),
                    child: cards.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              children: <Widget>[
                                HomeEmpty(text: tr('home.empty_layout')),
                                OutlinedButton(
                                  onPressed: _customize,
                                  child: Text(tr('home.header.customize')),
                                ),
                              ],
                            ),
                          )
                        : Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: cards,
                          ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
