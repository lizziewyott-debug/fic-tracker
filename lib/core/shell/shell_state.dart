/// The side rail, the phone bar and everything I can change about them.
///
/// The state lives in this profile's settings, so each profile has its own
/// rail, pins, recent pages and shortcuts. A backup carries them with the
/// library. Nothing here asks AO3 for anything.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';

/// The groups of pages in the rail. Settings and Help sit at the bottom.
enum ShellSection {
  home('home'),
  library('library'),
  shelves('shelves'),
  browse('browse'),
  track('track'),
  tools('tools'),
  account('account');

  const ShellSection(this.key);

  final String key;

  String get labelKey => 'shell.section.$key';
}

/// Every page the rail and the More menu can open.
enum ShellPageId {
  home('home', ShellSection.home),
  libraryAll('library_all', ShellSection.library),
  libraryReading('library_reading', ShellSection.library),
  libraryTbr('library_tbr', ShellSection.library),
  libraryUpNext('library_up_next', ShellSection.library),
  libraryWaitComplete('library_wait_complete', ShellSection.library),
  libraryFavorites('library_favorites', ShellSection.library),
  libraryDownloaded('library_downloaded', ShellSection.library),
  libraryDeleted('library_deleted', ShellSection.library),
  shelves('shelves', ShellSection.shelves),
  fandoms('fandoms', ShellSection.browse),
  ships('ships', ShellSection.browse),
  authors('authors', ShellSection.browse),
  tags('tags', ShellSection.browse),
  series('series', ShellSection.browse),
  collections('collections', ShellSection.browse),
  wipTracker('wip_tracker', ShellSection.track),
  goals('goals', ShellSection.track),
  bingo('bingo', ShellSection.track),
  calendar('calendar', ShellSection.track),
  stats('stats', ShellSection.track),
  yearReview('year_review', ShellSection.track),
  importSync('import_sync', ShellSection.tools),
  downloads('downloads', ShellSection.tools),
  backups('backups', ShellSection.tools),
  bookmarkTagEdits('bookmark_tag_edits', ShellSection.tools),
  health('health', ShellSection.tools),
  activityLog('activity_log', ShellSection.tools),
  trash('trash', ShellSection.tools),
  settings('settings', ShellSection.account),
  help('help', ShellSection.account);

  const ShellPageId(this.key, this.section);

  final String key;
  final ShellSection section;

  String get labelKey => 'shell.page.$key';
  String get titleKey => 'shell.page.$key.title';
}

/// The five places on the phone bar. Everything else lives under More.
const List<ShellPageId> kPhoneMainPages = <ShellPageId>[
  ShellPageId.home,
  ShellPageId.libraryAll,
  ShellPageId.fandoms,
  ShellPageId.goals,
];

/// Pages on the rail, in section order. Shelves is added by the rail itself
/// because shelves come from the library.
List<ShellPageId> pagesInSection(ShellSection section) => <ShellPageId>[
      for (final ShellPageId page in ShellPageId.values)
        if (page.section == section) page,
    ];

/// Keyboard actions the app can run. A person can change their keys.
enum ShellShortcutAction {
  home('home', 'ctrl+1'),
  library('library', 'ctrl+2'),
  search('search', 'ctrl+f'),
  commandPalette('command', 'ctrl+k'),
  sync('sync', 'ctrl+shift+s'),
  refresh('refresh', 'ctrl+r'),
  shortcutsHelp('keys', 'ctrl+/');

  const ShellShortcutAction(this.key, this.defaultToken);

  final String key;
  final String defaultToken;

  String get labelKey => 'shell.shortcut.$key';

  static ShellShortcutAction? byKey(String key) => ShellShortcutAction.values
      .where((ShellShortcutAction a) => a.key == key)
      .firstOrNull;
}

/// The keys a person may choose. Each one is easy to press on Windows and with
/// a keyboard on Android, and none uses a plain letter by itself.
const List<String> kShortcutTokens = <String>[
  'ctrl+1',
  'ctrl+2',
  'ctrl+3',
  'ctrl+4',
  'ctrl+5',
  'ctrl+6',
  'ctrl+7',
  'ctrl+8',
  'ctrl+9',
  'ctrl+shift+1',
  'ctrl+shift+2',
  'ctrl+shift+3',
  'ctrl+shift+4',
  'ctrl+shift+5',
  'ctrl+shift+s',
  'ctrl+shift+r',
  'ctrl+shift+h',
  'ctrl+f',
  'ctrl+k',
  'ctrl+r',
  'ctrl+/',
  'alt+1',
  'alt+2',
  'alt+3',
  'alt+4',
  'alt+5',
  'alt+h',
  'alt+l',
  'alt+s',
  'none',
  'unset',
];

/// A short readable name for a key token.
String shortcutLabel(String token) {
  if (token == 'none' || token == 'unset' || token.isEmpty) {
    return '';
  }
  final List<String> parts = token.split('+');
  return parts.map((String part) {
    switch (part) {
      case 'ctrl':
        return 'Ctrl';
      case 'shift':
        return 'Shift';
      case 'alt':
        return 'Alt';
      default:
        return part.length == 1 ? part.toUpperCase() : part.toUpperCase();
    }
  }).join('+');
}

/// Everything the shell remembers for this profile.
class ShellState {
  ShellState({
    this.railExpanded = true,
    this.railWidth = 248,
    Set<ShellSection>? collapsedSections,
    Set<ShellSection>? hiddenSections,
    Map<ShellSection, String>? sectionNames,
    List<String>? pinned,
    List<String>? recent,
    Map<String, String>? shortcuts,
    this.tourDone = false,
  })  : collapsedSections = collapsedSections ?? <ShellSection>{},
        hiddenSections = hiddenSections ?? <ShellSection>{},
        sectionNames = sectionNames ?? <ShellSection, String>{},
        pinned = pinned ?? <String>[],
        recent = recent ?? <String>[],
        shortcuts = shortcuts ?? <String, String>{};

  /// True when the rail shows labels. False means icons only.
  bool railExpanded;

  /// How wide the rail is when open, in logical pixels.
  double railWidth;

  /// Sections whose rows are folded away.
  final Set<ShellSection> collapsedSections;

  /// Sections I chose to hide. Home cannot be hidden.
  final Set<ShellSection> hiddenSections;

  /// My own display names for sections. Nothing is saved in the library.
  final Map<ShellSection, String> sectionNames;

  /// Page keys and `shelf:<id>` keys pinned at the top, in my order.
  final List<String> pinned;

  /// Recently opened page keys, newest first.
  final List<String> recent;

  /// My keys, as action key -> token. Missing actions use the default.
  final Map<String, String> shortcuts;

  /// True after I finish or skip the short tour.
  bool tourDone;

  static const int recentLimit = 8;

  ShellState copyWith({
    bool? railExpanded,
    double? railWidth,
    Set<ShellSection>? collapsedSections,
    Set<ShellSection>? hiddenSections,
    Map<ShellSection, String>? sectionNames,
    List<String>? pinned,
    List<String>? recent,
    Map<String, String>? shortcuts,
    bool? tourDone,
  }) =>
      ShellState(
        railExpanded: railExpanded ?? this.railExpanded,
        railWidth: railWidth ?? this.railWidth,
        collapsedSections: collapsedSections ?? this.collapsedSections,
        hiddenSections: hiddenSections ?? this.hiddenSections,
        sectionNames: sectionNames ?? this.sectionNames,
        pinned: pinned ?? this.pinned,
        recent: recent ?? this.recent,
        shortcuts: shortcuts ?? this.shortcuts,
        tourDone: tourDone ?? this.tourDone,
      );

  String sectionLabel(ShellSection section) {
    final String? own = sectionNames[section];
    return (own == null || own.trim().isEmpty) ? section.labelKey : own.trim();
  }

  String shortcutFor(ShellShortcutAction action) =>
      shortcuts[action.key] ?? action.defaultToken;

  bool isHidden(ShellSection section) =>
      section != ShellSection.home && hiddenSections.contains(section);

  ShellState withRail({bool? expanded, double? width}) => copyWith(
        railExpanded: expanded ?? railExpanded,
        railWidth: width == null ? railWidth : width.clamp(190.0, 420.0),
      );

  ShellState withSectionCollapsed(ShellSection section, bool collapsed) {
    final Set<ShellSection> next = Set<ShellSection>.of(collapsedSections);
    if (collapsed) {
      next.add(section);
    } else {
      next.remove(section);
    }
    return copyWith(collapsedSections: next);
  }

  ShellState withSectionHidden(ShellSection section, bool hidden) {
    if (section == ShellSection.home || section == ShellSection.account) {
      return this;
    }
    final Set<ShellSection> next = Set<ShellSection>.of(hiddenSections);
    if (hidden) {
      next.add(section);
    } else {
      next.remove(section);
    }
    return copyWith(hiddenSections: next);
  }

  ShellState withSectionName(ShellSection section, String? name) {
    final Map<ShellSection, String> next =
        Map<ShellSection, String>.of(sectionNames);
    if (name == null || name.trim().isEmpty) {
      next.remove(section);
    } else {
      next[section] = name.trim();
    }
    return copyWith(sectionNames: next);
  }

  ShellState withPinned(List<String> next) =>
      copyWith(pinned: next.take(24).toList(growable: false));

  ShellState pin(String id) =>
      pinned.contains(id) ? this : withPinned(<String>[...pinned, id]);

  ShellState unpin(String id) => withPinned(
        pinned.where((String item) => item != id).toList(growable: false),
      );

  ShellState reorderPinned(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= pinned.length) {
      return this;
    }
    int target = newIndex;
    if (target > oldIndex) {
      target -= 1;
    }
    target = target.clamp(0, pinned.length - 1);
    final List<String> next = List<String>.of(pinned);
    final String moved = next.removeAt(oldIndex);
    next.insert(target, moved);
    return withPinned(next);
  }

  ShellState visited(String id) {
    final List<String> next = <String>[
      id,
      for (final String item in recent)
        if (item != id) item,
    ].take(recentLimit).toList(growable: false);
    return copyWith(recent: next);
  }

  ShellState withShortcut(ShellShortcutAction action, String token) {
    final Map<String, String> next = Map<String, String>.of(shortcuts);
    if (token == action.defaultToken) {
      next.remove(action.key);
    } else {
      next[action.key] = token;
    }
    return copyWith(shortcuts: next);
  }

  /// A token can be used by one action only. Giving it to [action] takes it
  /// away from the action that had it before.
  ShellState assignShortcut(ShellShortcutAction action, String token) {
    ShellState next = this;
    if (token != 'none' && token != 'unset') {
      for (final ShellShortcutAction other in ShellShortcutAction.values) {
        if (other != action && next.shortcutFor(other) == token) {
          next = next.withShortcut(other, 'unset');
        }
      }
    }
    return next.withShortcut(action, token);
  }

  ShellState resetShortcuts() => copyWith(shortcuts: <String, String>{});

  Map<String, Object?> toJson() => <String, Object?>{
        'railExpanded': railExpanded,
        'railWidth': railWidth,
        'collapsedSections':
            collapsedSections.map((ShellSection s) => s.key).toList(),
        'hiddenSections':
            hiddenSections.map((ShellSection s) => s.key).toList(),
        'sectionNames': <String, String>{
          for (final MapEntry<ShellSection, String> e in sectionNames.entries)
            e.key.key: e.value,
        },
        'pinned': pinned,
        'recent': recent,
        'shortcuts': shortcuts,
        'tourDone': tourDone,
      };

  String encode() => jsonEncode(toJson());

  static ShellSection? _section(String key) =>
      ShellSection.values.where((ShellSection s) => s.key == key).firstOrNull;

  static ShellState decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return ShellState();
    }
    try {
      final Object? parsed = jsonDecode(raw);
      if (parsed is! Map) {
        return ShellState();
      }
      final Set<ShellSection> collapsed = <ShellSection>{};
      final Set<ShellSection> hidden = <ShellSection>{};
      final Map<ShellSection, String> names = <ShellSection, String>{};
      if (parsed['collapsedSections'] is List) {
        for (final Object? item in parsed['collapsedSections']! as List) {
          final ShellSection? s = _section('$item');
          if (s != null) {
            collapsed.add(s);
          }
        }
      }
      if (parsed['hiddenSections'] is List) {
        for (final Object? item in parsed['hiddenSections']! as List) {
          final ShellSection? s = _section('$item');
          if (s != null &&
              s != ShellSection.home &&
              s != ShellSection.account) {
            hidden.add(s);
          }
        }
      }
      if (parsed['sectionNames'] is Map) {
        for (final MapEntry<Object?, Object?> entry
            in (parsed['sectionNames']! as Map).entries) {
          final ShellSection? s = _section('${entry.key}');
          if (s != null &&
              entry.value is String &&
              '${entry.value}'.trim().isNotEmpty) {
            names[s] = '${entry.value}'.trim();
          }
        }
      }
      final List<String> pinned = _strings(parsed['pinned']).take(24).toList();
      final List<String> recent =
          _strings(parsed['recent']).take(recentLimit).toList();
      final Map<String, String> shortcuts = <String, String>{};
      if (parsed['shortcuts'] is Map) {
        for (final MapEntry<Object?, Object?> entry
            in (parsed['shortcuts']! as Map).entries) {
          final ShellShortcutAction? action =
              ShellShortcutAction.byKey('${entry.key}');
          final String token = '${entry.value}';
          if (action != null &&
              (kShortcutTokens.contains(token) || token == 'unset')) {
            shortcuts[action.key] = token;
          }
        }
      }
      final Object? width = parsed['railWidth'];
      return ShellState(
        railExpanded: parsed['railExpanded'] is bool
            ? parsed['railExpanded']! as bool
            : true,
        railWidth: width is num ? width.toDouble().clamp(190.0, 420.0) : 248,
        collapsedSections: collapsed,
        hiddenSections: hidden,
        sectionNames: names,
        pinned: pinned,
        recent: recent,
        shortcuts: shortcuts,
        tourDone: parsed['tourDone'] == true,
      );
    } on Object {
      return ShellState();
    }
  }

  static List<String> _strings(Object? value) => <String>[
        if (value is List)
          for (final Object? item in value)
            if (item is String && item.trim().isNotEmpty) item.trim(),
      ];
}

/// Saves and reads the shell state in this profile's settings.
class ShellStateStore {
  ShellStateStore(this._settings);

  final SettingsDao _settings;

  static const String key = 'shell.state';

  Future<ShellState> load() async =>
      ShellState.decode(await _settings.read(key));

  Future<void> save(ShellState state) => _settings.write(key, state.encode());
}
