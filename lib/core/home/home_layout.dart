/// The Home page widgets, their order, size and switches.
///
/// The layout is saved in this profile's own settings table, so every profile
/// keeps its own Home page and a backup carries it. Nothing here reads or
/// writes AO3.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';

/// One widget on Home. The order here is the default order.
enum HomeWidgetId {
  continueReading('continue_reading', 2),
  upNext('up_next', 1),
  needsAttention('needs_attention', 2),
  syncStatus('sync_status', 2),
  goals('goals', 1),
  thisWeek('this_week', 1),
  libraryGlance('library_glance', 1),
  updatesDue('updates_due', 1),
  recentlyAdded('recently_added', 1),
  recentlyRead('recently_read', 1),
  recentlyChanged('recently_changed', 1),
  tasteSnapshot('taste_snapshot', 1),
  onThisDay('on_this_day', 1),
  tbrHighlights('tbr_highlights', 1),
  randomTbr('random_tbr', 1),
  recentBulk('recent_bulk', 1),
  quickAdd('quick_add', 1),
  fandoms('fandoms', 2),
  favoriteTags('favorite_tags', 2),
  favoriteShipsCharacters('favorite_ships_characters', 2),
  favoriteAuthors('favorite_authors', 1),
  contentMix('content_mix', 1),
  lengthLanguage('length_language', 1),
  seriesProgress('series_progress', 1),
  shelves('shelves', 1),
  exploreTags('explore_tags', 1),
  oldestUnread('oldest_unread', 1),
  favoritesNoDownload('favorites_no_download', 1),
  recentlyFinished('recently_finished', 1),
  rereadFavorite('reread_favorite', 1),
  collectionsChallenges('collections_challenges', 1);

  const HomeWidgetId(this.key, this.defaultSpan);

  /// Stable key used in the saved layout and in translation keys.
  final String key;

  /// 2 means the widget is wide by default on a multi-column Home.
  final int defaultSpan;

  String get titleKey => 'home.widget.$key.title';
  String get noteKey => 'home.widget.$key.note';
}

/// How wide a widget is on a wide screen: one column or two.
enum HomeWidgetSize {
  normal(1, 'home.size.normal'),
  wide(2, 'home.size.wide');

  const HomeWidgetSize(this.span, this.labelKey);

  final int span;
  final String labelKey;
}

/// One widget's saved state.
class HomeWidgetConfig {
  const HomeWidgetConfig({
    required this.id,
    this.visible = true,
    this.span = 1,
  });

  final HomeWidgetId id;
  final bool visible;

  /// 1 or 2. On a phone every widget fills the one column.
  final int span;

  HomeWidgetSize get size =>
      span >= 2 ? HomeWidgetSize.wide : HomeWidgetSize.normal;

  HomeWidgetConfig copyWith({bool? visible, int? span}) => HomeWidgetConfig(
        id: id,
        visible: visible ?? this.visible,
        span: (span ?? this.span) >= 2 ? 2 : 1,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id.key,
        'visible': visible,
        'span': span >= 2 ? 2 : 1,
      };
}

/// The whole Home layout for one profile.
class HomeLayout {
  const HomeLayout({required this.widgets});

  final List<HomeWidgetConfig> widgets;

  /// The default: every widget shown, in the enum order.
  factory HomeLayout.defaults() => HomeLayout(
        widgets: <HomeWidgetConfig>[
          for (final HomeWidgetId id in HomeWidgetId.values)
            HomeWidgetConfig(id: id, visible: true, span: id.defaultSpan),
        ],
      );

  /// Reads a saved layout. A damaged or older value never loses a widget:
  /// missing widgets are added at the end with their default state.
  static HomeLayout decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return HomeLayout.defaults();
    }
    try {
      final Object? parsed = jsonDecode(raw);
      if (parsed is! List) {
        return HomeLayout.defaults();
      }
      final Map<String, HomeWidgetConfig> found = <String, HomeWidgetConfig>{};
      for (final Object? item in parsed) {
        if (item is! Map) {
          continue;
        }
        final String key = '${item['id'] ?? ''}';
        final HomeWidgetId? id = HomeWidgetId.values
            .where((HomeWidgetId w) => w.key == key)
            .firstOrNull;
        if (id == null || found.containsKey(id.key)) {
          continue;
        }
        final Object? span = item['span'];
        found[id.key] = HomeWidgetConfig(
          id: id,
          visible: item['visible'] is bool ? item['visible']! as bool : true,
          span: (span is num && span.toInt() >= 2) ? 2 : 1,
        );
      }
      if (found.isEmpty) {
        return HomeLayout.defaults();
      }
      final List<HomeWidgetConfig> ordered = <HomeWidgetConfig>[
        ...found.values,
        for (final HomeWidgetId id in HomeWidgetId.values)
          if (!found.containsKey(id.key))
            HomeWidgetConfig(id: id, visible: true, span: id.defaultSpan),
      ];
      return HomeLayout(widgets: ordered);
    } on Object {
      return HomeLayout.defaults();
    }
  }

  String encode() => jsonEncode(<Map<String, Object?>>[
        for (final HomeWidgetConfig widget in widgets) widget.toJson(),
      ]);

  HomeWidgetConfig configFor(HomeWidgetId id) => widgets.firstWhere(
        (HomeWidgetConfig w) => w.id == id,
        orElse: () => HomeWidgetConfig(id: id, span: id.defaultSpan),
      );

  List<HomeWidgetConfig> get visibleWidgets =>
      widgets.where((HomeWidgetConfig w) => w.visible).toList(growable: false);

  List<HomeWidgetId> get visibleIds =>
      visibleWidgets.map((HomeWidgetConfig w) => w.id).toList(growable: false);

  bool isVisible(HomeWidgetId id) => configFor(id).visible;

  HomeLayout withVisible(HomeWidgetId id, bool visible) => HomeLayout(
        widgets: <HomeWidgetConfig>[
          for (final HomeWidgetConfig widget in widgets)
            widget.id == id ? widget.copyWith(visible: visible) : widget,
        ],
      );

  HomeLayout withSize(HomeWidgetId id, HomeWidgetSize size) => HomeLayout(
        widgets: <HomeWidgetConfig>[
          for (final HomeWidgetConfig widget in widgets)
            widget.id == id ? widget.copyWith(span: size.span) : widget,
        ],
      );

  /// Moves widget [id] to its new place in the whole list (0 is first).
  HomeLayout moved(HomeWidgetId id, int toIndex) {
    final List<HomeWidgetConfig> next = List<HomeWidgetConfig>.of(widgets);
    final int from = next.indexWhere((HomeWidgetConfig w) => w.id == id);
    if (from < 0) {
      return this;
    }
    final HomeWidgetConfig item = next.removeAt(from);
    final int at = toIndex.clamp(0, next.length);
    next.insert(at, item);
    return HomeLayout(widgets: next);
  }

  /// Moves a visible widget using its place in the visible list.
  ///
  /// Hidden widgets stay where they are; their places in the saved list do not
  /// jump when a visible one moves past them.
  HomeLayout reorderVisible(int oldIndex, int newIndex) {
    final List<HomeWidgetId> visible = List<HomeWidgetId>.of(visibleIds);
    if (oldIndex < 0 || oldIndex >= visible.length) {
      return this;
    }
    int target = newIndex;
    if (target > oldIndex) {
      target -= 1;
    }
    target = target.clamp(0, visible.length - 1);
    final HomeWidgetId moved = visible.removeAt(oldIndex);
    visible.insert(target, moved);
    // The span follows the widget, not the place it lands in.
    final Map<HomeWidgetId, HomeWidgetConfig> old =
        <HomeWidgetId, HomeWidgetConfig>{
      for (final HomeWidgetConfig w in widgets) w.id: w,
    };
    int index = 0;
    final List<HomeWidgetConfig> ordered = <HomeWidgetConfig>[];
    for (final HomeWidgetConfig w in widgets) {
      if (w.visible) {
        final HomeWidgetId id = visible[index++];
        ordered.add(old[id] ?? HomeWidgetConfig(id: id));
      } else {
        ordered.add(w);
      }
    }
    return HomeLayout(widgets: ordered);
  }

  /// Moves a visible widget up or down by one place, for keyboard users and
  /// screen readers.
  HomeLayout moveVisibleBy(HomeWidgetId id, int delta) {
    final List<HomeWidgetId> visible = visibleIds;
    final int at = visible.indexOf(id);
    if (at < 0) {
      return this;
    }
    final int target = at + delta;
    if (target < 0 || target >= visible.length) {
      return this;
    }
    return reorderVisible(at, target > at ? target + 1 : target);
  }
}

/// How Home looks and ranks some of its widgets.
class HomePreferences {
  const HomePreferences({
    this.compact = false,
    this.eInk = false,
    this.hideTitles = false,
    this.showDropTags = false,
    this.contentMixHidden = false,
    this.fandomRank = FandomRank.count,
    this.tagMinFics = 2,
  });

  /// Less space around and between widgets.
  final bool compact;

  /// Plain, slow, high-contrast look with no animation.
  final bool eInk;

  /// Show a blank title instead of the fic's name on Home.
  final bool hideTitles;

  /// Show the "Tags I drop most" view in Favorite tags.
  final bool showDropTags;

  /// Hide the Content mix widget from Home without changing its saved order.
  final bool contentMixHidden;

  final FandomRank fandomRank;

  /// Smallest number of fics a tag needs to be listed.
  final int tagMinFics;

  HomePreferences copyWith({
    bool? compact,
    bool? eInk,
    bool? hideTitles,
    bool? showDropTags,
    bool? contentMixHidden,
    FandomRank? fandomRank,
    int? tagMinFics,
  }) =>
      HomePreferences(
        compact: compact ?? this.compact,
        eInk: eInk ?? this.eInk,
        hideTitles: hideTitles ?? this.hideTitles,
        showDropTags: showDropTags ?? this.showDropTags,
        contentMixHidden: contentMixHidden ?? this.contentMixHidden,
        fandomRank: fandomRank ?? this.fandomRank,
        tagMinFics: tagMinFics ?? this.tagMinFics,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'compact': compact,
        'eInk': eInk,
        'hideTitles': hideTitles,
        'showDropTags': showDropTags,
        'contentMixHidden': contentMixHidden,
        'fandomRank': fandomRank.name,
        'tagMinFics': tagMinFics,
      };

  String encode() => jsonEncode(toJson());

  static HomePreferences decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const HomePreferences();
    }
    try {
      final Object? parsed = jsonDecode(raw);
      if (parsed is! Map) {
        return const HomePreferences();
      }
      final String rank = '${parsed['fandomRank'] ?? ''}';
      final FandomRank fandomRank = FandomRank.values.firstWhere(
        (FandomRank r) => r.name == rank,
        orElse: () => FandomRank.count,
      );
      final Object? min = parsed['tagMinFics'];
      final int minFics = min is num ? min.toInt().clamp(1, 20) : 2;
      return HomePreferences(
        compact: parsed['compact'] == true,
        eInk: parsed['eInk'] == true,
        hideTitles: parsed['hideTitles'] == true,
        showDropTags: parsed['showDropTags'] == true,
        contentMixHidden: parsed['contentMixHidden'] == true,
        fandomRank: fandomRank,
        tagMinFics: minFics,
      );
    } on Object {
      return const HomePreferences();
    }
  }
}

/// How Fandoms ranks its list.
enum FandomRank {
  count('home.fandom.rank.count'),
  wordsRead('home.fandom.rank.words'),
  averageRating('home.fandom.rank.rating');

  const FandomRank(this.labelKey);

  final String labelKey;
}

/// Saves and reads the Home layout in this profile's settings.
class HomeLayoutStore {
  HomeLayoutStore(this._settings);

  final SettingsDao _settings;

  static const String layoutKey = 'home.layout';
  static const String preferencesKey = 'home.preferences';

  Future<HomeLayout> loadLayout() async =>
      HomeLayout.decode(await _settings.read(layoutKey));

  Future<void> saveLayout(HomeLayout layout) =>
      _settings.write(layoutKey, layout.encode());

  Future<void> resetLayout() => _settings.remove(layoutKey);

  Future<HomePreferences> loadPreferences() async =>
      HomePreferences.decode(await _settings.read(preferencesKey));

  Future<void> savePreferences(HomePreferences preferences) =>
      _settings.write(preferencesKey, preferences.encode());
}
