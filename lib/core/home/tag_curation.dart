/// Curated tags for Home: the tags I enjoy, not just the tags that appear most.
///
/// The rules:
/// - fandom, ship and character tags have their own widgets, so they are left
///   out of Favorite tags; my bookmark tags are a separate view;
/// - noisy and administrative tags are ignored by default, and I can edit the
///   ignore list;
/// - AO3's canonical names and my own tag groups count synonyms together;
/// - blocked tags never appear;
/// - a tag is ranked with my ratings, favourites, finished vs dropped fics and
///   recent reading, and must cover at least a minimum number of fics;
/// - pin, hide, rename (display only) and add by hand are saved per profile;
/// - nothing here changes a tag on a fic or on AO3.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../tags/canonical_tag.dart';
import '../tags/tag_group_store.dart';
import '../tags/tag_rules.dart';

/// Tags ignored by default: placeholder, rating, warning and category lines.
const List<String> kDefaultIgnoredTags = <String>[
  'Additional Tags to Be Added',
  'More Tags to Be Added',
  'Tags to Be Added',
  'Other Additional Tags to Be Added',
  'Tags May Change',
  'No Archive Warnings Apply',
  'Creator Chose Not To Use Archive Warnings',
  'Author Chose Not To Use Archive Warnings',
  'Graphic Depictions Of Violence',
  'Major Character Death',
  'Underage',
  'Underage Sex',
  'Rape/Non-Con',
  'Not Rated',
  'General Audiences',
  'Teen And Up Audiences',
  'Mature',
  'Explicit',
  'Unrated',
  'F/M',
  'M/M',
  'F/F',
  'Multi',
  'Gen',
  'Other',
];

/// The views a person can pick in Favorite tags.
enum CuratedTagView {
  mostCommon('home.tags.view.common'),
  mostLoved('home.tags.view.loved'),
  risingThisYear('home.tags.view.rising'),
  mostDropped('home.tags.view.dropped');

  const CuratedTagView(this.labelKey);

  final String labelKey;
}

/// Saved choices for the curated tag widgets.
class HomeTagCuration {
  const HomeTagCuration({
    this.ignoredOverride,
    this.pinned = const <String>{},
    this.hidden = const <String>{},
    this.renamed = const <String, String>{},
    this.added = const <String>[],
    this.minFics = 2,
    this.showDropTags = false,
  });

  /// Null means the default ignore list. An empty list means I removed them
  /// all on purpose.
  final List<String>? ignoredOverride;

  final Set<String> pinned;
  final Set<String> hidden;

  /// Curation key to the name shown. Display only.
  final Map<String, String> renamed;

  /// Tag names I added by hand. They do not change any fic.
  final List<String> added;

  final int minFics;
  final bool showDropTags;

  List<String> get ignored => ignoredOverride ?? kDefaultIgnoredTags;

  bool get usesDefaultIgnoreList => ignoredOverride == null;

  Set<String> get ignoredKeys => ignored
      .map(TagRules.comparisonKey)
      .where((String k) => k.isNotEmpty)
      .toSet();

  /// The stable key for one raw tag name.
  static String keyFor(TagKind kind, String name) {
    final String root = kind == TagKind.relationship
        ? TagRules.pairKey(name)
        : TagRules.comparisonKey(name);
    return '${kind.dbValue}|$root';
  }

  static String manualKey(String name) =>
      'manual|${TagRules.comparisonKey(name)}';

  bool isPinned(String key) => pinned.contains(key);
  bool isHidden(String key) => hidden.contains(key);

  String displayName(String key, String fallback) {
    final String? own = renamed[key];
    return (own == null || own.trim().isEmpty) ? fallback : own.trim();
  }

  HomeTagCuration copyWith({
    List<String>? ignoredOverride,
    bool clearIgnoredOverride = false,
    Set<String>? pinned,
    Set<String>? hidden,
    Map<String, String>? renamed,
    List<String>? added,
    int? minFics,
    bool? showDropTags,
  }) =>
      HomeTagCuration(
        ignoredOverride: clearIgnoredOverride
            ? null
            : (ignoredOverride ?? this.ignoredOverride),
        pinned: pinned ?? this.pinned,
        hidden: hidden ?? this.hidden,
        renamed: renamed ?? this.renamed,
        added: added ?? this.added,
        minFics: minFics ?? this.minFics,
        showDropTags: showDropTags ?? this.showDropTags,
      );

  HomeTagCuration withPinned(String key, bool pin) {
    final Set<String> next = Set<String>.of(pinned);
    if (pin) {
      next.add(key);
    } else {
      next.remove(key);
    }
    return copyWith(pinned: next);
  }

  HomeTagCuration withHidden(String key, bool hide) {
    final Set<String> next = Set<String>.of(hidden);
    if (hide) {
      next.add(key);
    } else {
      next.remove(key);
    }
    return copyWith(hidden: next);
  }

  HomeTagCuration withRenamed(String key, String? name) {
    final Map<String, String> next = Map<String, String>.of(renamed);
    final String clean = (name ?? '').trim();
    if (clean.isEmpty) {
      next.remove(key);
    } else {
      next[key] = clean;
    }
    return copyWith(renamed: next);
  }

  HomeTagCuration withAdded(String name) {
    final String clean = name.trim();
    if (clean.isEmpty) {
      return this;
    }
    final String key = TagRules.comparisonKey(clean);
    if (added.any((String item) => TagRules.comparisonKey(item) == key)) {
      return this;
    }
    return copyWith(added: <String>[...added, clean]);
  }

  HomeTagCuration withoutAdded(String name) {
    final String key = TagRules.comparisonKey(name);
    return copyWith(
      added: added
          .where((String item) => TagRules.comparisonKey(item) != key)
          .toList(growable: false),
    );
  }

  HomeTagCuration withIgnored(List<String> names) {
    final List<String> clean = <String>[];
    final Set<String> seen = <String>{};
    for (final String name in names) {
      final String value = name.trim();
      final String key = TagRules.comparisonKey(value);
      if (key.isNotEmpty && seen.add(key)) {
        clean.add(value);
      }
    }
    return copyWith(ignoredOverride: clean);
  }

  HomeTagCuration useDefaultIgnored() => copyWith(clearIgnoredOverride: true);

  Map<String, Object?> toJson() => <String, Object?>{
        if (ignoredOverride != null) 'ignored': ignoredOverride,
        'pinned': pinned.toList()..sort(),
        'hidden': hidden.toList()..sort(),
        'renamed': renamed,
        'added': added,
        'minFics': minFics,
        'showDropTags': showDropTags,
      };

  String encode() => jsonEncode(toJson());

  static HomeTagCuration decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const HomeTagCuration();
    }
    try {
      final Object? parsed = jsonDecode(raw);
      if (parsed is! Map) {
        return const HomeTagCuration();
      }
      List<String>? ignored;
      if (parsed['ignored'] is List) {
        ignored = <String>[
          for (final Object? item in parsed['ignored']! as List)
            if (item is String && item.trim().isNotEmpty) item.trim(),
        ];
      }
      final Set<String> pinned = <String>{
        if (parsed['pinned'] is List)
          for (final Object? item in parsed['pinned']! as List)
            if (item is String && item.isNotEmpty) item,
      };
      final Set<String> hidden = <String>{
        if (parsed['hidden'] is List)
          for (final Object? item in parsed['hidden']! as List)
            if (item is String && item.isNotEmpty) item,
      };
      final Map<String, String> renamed = <String, String>{
        if (parsed['renamed'] is Map)
          for (final MapEntry<Object?, Object?> entry
              in (parsed['renamed']! as Map).entries)
            if (entry.value is String && '${entry.value}'.trim().isNotEmpty)
              '${entry.key}': '${entry.value}'.trim(),
      };
      final List<String> added = <String>[
        if (parsed['added'] is List)
          for (final Object? item in parsed['added']! as List)
            if (item is String && item.trim().isNotEmpty) item.trim(),
      ];
      final Object? min = parsed['minFics'];
      return HomeTagCuration(
        ignoredOverride: ignored,
        pinned: pinned,
        hidden: hidden,
        renamed: renamed,
        added: added,
        minFics: min is num ? min.toInt().clamp(1, 20) : 2,
        showDropTags: parsed['showDropTags'] == true,
      );
    } on Object {
      return const HomeTagCuration();
    }
  }
}

class HomeTagCurationStore {
  HomeTagCurationStore(this._settings);

  final SettingsDao _settings;

  static const String key = 'home.tagCuration';

  Future<HomeTagCuration> load() async =>
      HomeTagCuration.decode(await _settings.read(key));

  Future<void> save(HomeTagCuration curation) =>
      _settings.write(key, curation.encode());
}

/// One curated tag group: a tag, or several synonyms counted as one.
class CuratedTag {
  const CuratedTag({
    required this.key,
    required this.name,
    required this.originalName,
    required this.kind,
    required this.filterNames,
    required this.ficCount,
    required this.ratedCount,
    required this.averageRating,
    required this.favourites,
    required this.finished,
    required this.dropped,
    required this.recentCount,
    required this.score,
    required this.pinned,
    required this.hidden,
    required this.manual,
  });

  /// Stable curation key, for example `freeform|slow burn`.
  final String key;

  /// The name shown, after a display-only rename.
  final String name;

  /// The real tag name or group name, before a rename.
  final String originalName;

  final TagKind kind;

  /// Every AO3 spelling in this group, for a Library filter.
  final List<String> filterNames;

  final int ficCount;
  final int ratedCount;
  final double averageRating;
  final int favourites;
  final int finished;
  final int dropped;
  final int recentCount;

  /// 0 to 1. Higher means I tend to love fics with this tag.
  final double score;

  final bool pinned;
  final bool hidden;

  /// True when I added this tag by hand.
  final bool manual;

  bool get isRated => ratedCount > 0;

  double get dropRate {
    final int total = finished + dropped;
    return total == 0 ? 0 : dropped / total;
  }

  CuratedTag copyWith({
    String? name,
    bool? pinned,
    bool? hidden,
    bool? manual,
  }) =>
      CuratedTag(
        key: key,
        name: name ?? this.name,
        originalName: originalName,
        kind: kind,
        filterNames: filterNames,
        ficCount: ficCount,
        ratedCount: ratedCount,
        averageRating: averageRating,
        favourites: favourites,
        finished: finished,
        dropped: dropped,
        recentCount: recentCount,
        score: score,
        pinned: pinned ?? this.pinned,
        hidden: hidden ?? this.hidden,
        manual: manual ?? this.manual,
      );
}

/// A small union-find over tag name keys, so synonyms count as one.
class _Union {
  final Map<String, String> _parent = <String, String>{};

  String find(String key) {
    String root = _parent[key] ?? key;
    if (root == key) {
      _parent[key] = key;
      return key;
    }
    root = find(root);
    _parent[key] = root;
    return root;
  }

  void union(String a, String b) {
    final String left = find(a);
    final String right = find(b);
    if (left != right) {
      _parent[right] = left;
    }
  }
}

String _baseKey(TagKind kind, String name) => kind == TagKind.relationship
    ? TagRules.pairKey(name)
    : TagRules.comparisonKey(name);

bool _isFinished(Work work) =>
    work.readingStatus == ReadingStatus.read ||
    work.readingStatus == ReadingStatus.rereading;

bool _isDropped(Work work) => work.readingStatus == ReadingStatus.dropped;

bool _isRecent(Work work, int year) {
  if (work.dateFinished?.year == year || work.dateStarted?.year == year) {
    return true;
  }
  return _isFinished(work) && work.updatedAt?.year == year;
}

/// Counts and ranks tags of [kind] from [works].
///
/// [works] should already leave out hidden fics, fics AO3 removed and blocked
/// authors. Blocked tags are checked again here. With [spoilersOn], tags from
/// fics I have not started are left out, so Home never spoils them.
List<CuratedTag> buildCuratedTags({
  required List<Work> works,
  required TagKind kind,
  required HomeTagCuration curation,
  List<TagGroup> groups = const <TagGroup>[],
  Map<String, CanonicalTag> canonical = const <String, CanonicalTag>{},
  Map<String, String> characterMerges = const <String, String>{},
  Set<String> blockedTags = const <String>{},
  bool spoilersOn = false,
  int? year,
}) {
  final int thisYear = year ?? DateTime.now().year;
  final Set<String> blocked = <String>{
    for (final String name in blockedTags) ...<String>[
      TagRules.comparisonKey(name),
      TagRules.pairKey(name),
    ],
  };
  final Set<String> ignored =
      kind == TagKind.freeform ? curation.ignoredKeys : const <String>{};

  final _Union names = _Union();
  final Map<String, String> hintByBase = <String, String>{};

  String? usable(String raw) {
    final String name = raw.trim();
    if (name.isEmpty) {
      return null;
    }
    final String compare = TagRules.comparisonKey(name);
    if (compare.isEmpty || ignored.contains(compare)) {
      return null;
    }
    if (blocked.contains(compare)) {
      return null;
    }
    if (kind == TagKind.relationship &&
        blocked.contains(TagRules.pairKey(name))) {
      return null;
    }
    return name;
  }

  // Canonical synonyms count together and show AO3's main name.
  for (final CanonicalTag tag in canonical.values) {
    final String? main = usable(tag.mainTag);
    final String? asked = usable(tag.name);
    if (main == null && asked == null) {
      continue;
    }
    final String rootName = main ?? asked!;
    final String root = _baseKey(kind, rootName);
    names.find(root);
    hintByBase.putIfAbsent(root, () => rootName);
    for (final String synonym in tag.synonyms) {
      final String? other = usable(synonym);
      if (other != null) {
        names.union(root, _baseKey(kind, other));
      }
    }
    if (asked != null) {
      names.union(root, _baseKey(kind, asked));
    }
  }

  // My own tag groups count their tags together and show the group name.
  if (kind == TagKind.freeform) {
    for (final TagGroup group in groups) {
      final List<String> members = <String>[
        for (final String raw in <String>[group.name, ...group.tags])
          if (usable(raw) != null) raw.trim(),
      ];
      if (members.isEmpty) {
        continue;
      }
      final String root = _baseKey(kind, members.first);
      names.find(root);
      hintByBase.putIfAbsent(root, () => group.name.trim());
      for (final String member in members.skip(1)) {
        names.union(root, _baseKey(kind, member));
      }
    }
  }

  // Character names I merged count together.
  if (kind == TagKind.character) {
    for (final MapEntry<String, String> entry in characterMerges.entries) {
      final String from = entry.key;
      final String to = entry.value;
      if (from.isEmpty || to.isEmpty || from == to) {
        continue;
      }
      if (ignored.contains(from) || ignored.contains(to)) {
        continue;
      }
      names.union(_baseKey(kind, to), _baseKey(kind, from));
    }
  }

  final Map<String, _TagAccumulator> byRoot = <String, _TagAccumulator>{};

  for (final Work work in works) {
    if (work.isHidden || work.isDeletedOnAo3) {
      continue;
    }
    if (spoilersOn &&
        (work.readingStatus == ReadingStatus.unread ||
            work.readingStatus == ReadingStatus.toBeRead ||
            work.readingStatus == ReadingStatus.pending)) {
      continue;
    }
    final Set<String> seenOnWork = <String>{};
    for (final Tag tag in work.tags) {
      if (tag.kind != kind) {
        continue;
      }
      final String? name = usable(tag.name);
      if (name == null) {
        continue;
      }
      final String base = _baseKey(kind, name);
      final String root = names.find(base);
      if (!seenOnWork.add(root)) {
        continue;
      }
      final _TagAccumulator acc =
          byRoot.putIfAbsent(root, () => _TagAccumulator(kind: kind));
      acc.addWork(work, name, thisYear);
    }
  }

  // Keep the root key with each accumulation, so curation keys stay stable.
  final Map<String, _TagAccumulator> keyed = <String, _TagAccumulator>{};
  for (final MapEntry<String, _TagAccumulator> entry in byRoot.entries) {
    keyed['${kind.dbValue}|${entry.key}'] = entry.value;
  }

  List<CuratedTag> built = <CuratedTag>[];
  for (final MapEntry<String, _TagAccumulator> entry in keyed.entries) {
    final String key = entry.key;
    final _TagAccumulator acc = entry.value;
    final String hint = hintByBase[names.find(_rootOfKey(entry.key, kind))] ??
        _bestSpelling(acc.spellingCounts);
    final String original = hint.isEmpty ? acc.fallbackName : hint;
    final bool pinned = curation.isPinned(key);
    final bool hidden = curation.isHidden(key);
    if (!pinned && !hidden && acc.works < curation.minFics) {
      continue;
    }
    built.add(acc.toTag(
      key: key,
      name: curation.displayName(key, original),
      originalName: original,
      filterNames: acc.names.toList()..sort(),
      pinned: pinned,
      hidden: hidden,
      manual: false,
    ));
  }

  // Tags I added by hand. If one matches a tag already on my fics, it pins
  // that tag instead of making a second row. Nothing is written to a fic.
  for (final String addedName in curation.added) {
    final String compare = TagRules.comparisonKey(addedName);
    if (compare.isEmpty) {
      continue;
    }
    final String base = _baseKey(kind, addedName);
    final String root = names.find(base);
    final String existingKey = '${kind.dbValue}|$root';
    final int at = built.indexWhere((CuratedTag t) => t.key == existingKey);
    if (at >= 0) {
      final CuratedTag old = built[at];
      built[at] = old.copyWith(pinned: true);
      continue;
    }
    final String key = HomeTagCuration.manualKey(addedName);
    if (built.any((CuratedTag t) => t.key == key)) {
      continue;
    }
    built.add(CuratedTag(
      key: key,
      name: curation.displayName(key, addedName.trim()),
      originalName: addedName.trim(),
      kind: kind,
      filterNames: <String>[addedName.trim()],
      ficCount: 0,
      ratedCount: 0,
      averageRating: 0,
      favourites: 0,
      finished: 0,
      dropped: 0,
      recentCount: 0,
      score: 0,
      pinned: true,
      hidden: curation.isHidden(key),
      manual: true,
    ));
  }

  // Pinned tags first, then by the chosen view. Hidden tags stay in the list
  // so the manage sheet can show them, but [visibleTags] leaves them out.
  built.sort((CuratedTag a, CuratedTag b) {
    if (a.pinned != b.pinned) {
      return a.pinned ? -1 : 1;
    }
    return _compareFor(a, b, CuratedTagView.mostCommon);
  });
  return built;
}

String _rootOfKey(String key, TagKind kind) {
  final int at = key.indexOf('|');
  return at < 0 ? key : key.substring(at + 1);
}

String _bestSpelling(Map<String, int> counts) {
  String best = '';
  int most = -1;
  for (final MapEntry<String, int> entry in counts.entries) {
    if (entry.value > most) {
      best = entry.key;
      most = entry.value;
    }
  }
  return best;
}

int _compareFor(CuratedTag a, CuratedTag b, CuratedTagView view) {
  int by;
  switch (view) {
    case CuratedTagView.mostCommon:
      by = b.ficCount.compareTo(a.ficCount);
      if (by == 0) {
        by = b.score.compareTo(a.score);
      }
    case CuratedTagView.mostLoved:
      by = b.score.compareTo(a.score);
      if (by == 0) {
        by = b.ficCount.compareTo(a.ficCount);
      }
    case CuratedTagView.risingThisYear:
      by = b.recentCount.compareTo(a.recentCount);
      if (by == 0) {
        by = b.score.compareTo(a.score);
      }
      if (by == 0) {
        by = b.ficCount.compareTo(a.ficCount);
      }
    case CuratedTagView.mostDropped:
      by = b.dropRate.compareTo(a.dropRate);
      if (by == 0) {
        by = b.dropped.compareTo(a.dropped);
      }
      if (by == 0) {
        by = b.ficCount.compareTo(a.ficCount);
      }
  }
  if (by != 0) {
    return by;
  }
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// The tags to show for [view]. Pinned tags stay at the top and hidden tags
/// are left out.
List<CuratedTag> visibleTags(
  List<CuratedTag> all,
  CuratedTagView view, {
  bool includeDropped = false,
  int limit = 50,
}) {
  if (view == CuratedTagView.mostDropped && !includeDropped) {
    return const <CuratedTag>[];
  }
  final List<CuratedTag> shown = <CuratedTag>[
    for (final CuratedTag tag in all)
      if (!tag.hidden) tag,
  ];
  final List<CuratedTag> pinned = <CuratedTag>[
    for (final CuratedTag tag in shown)
      if (tag.pinned) tag,
  ]..sort((CuratedTag a, CuratedTag b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  final List<CuratedTag> rest = <CuratedTag>[
    for (final CuratedTag tag in shown)
      if (!tag.pinned) tag,
  ]..sort((CuratedTag a, CuratedTag b) => _compareFor(a, b, view));
  return <CuratedTag>[...pinned, ...rest].take(limit).toList(growable: false);
}

class _TagAccumulator {
  _TagAccumulator({required this.kind});

  final TagKind kind;
  final Set<String> names = <String>{};
  final Map<String, int> spellingCounts = <String, int>{};
  int works = 0;
  int rated = 0;
  int ratingTotal = 0;
  int favourites = 0;
  int finished = 0;
  int dropped = 0;
  int recent = 0;
  String fallbackName = '';

  void addWork(Work work, String spelling, int year) {
    works++;
    names.add(spelling);
    spellingCounts[spelling] = (spellingCounts[spelling] ?? 0) + 1;
    if (fallbackName.isEmpty) {
      fallbackName = spelling;
    }
    final int? rating = work.personalRating;
    if (rating != null) {
      rated++;
      ratingTotal += rating;
    }
    if (work.isFavorite) {
      favourites++;
    }
    if (_isFinished(work)) {
      finished++;
    } else if (_isDropped(work)) {
      dropped++;
    }
    if (_isRecent(work, year)) {
      recent++;
    }
  }

  CuratedTag toTag({
    required String key,
    required String name,
    required String originalName,
    required List<String> filterNames,
    required bool pinned,
    required bool hidden,
    required bool manual,
  }) {
    final double average = rated == 0 ? 0 : ratingTotal / rated;
    final double avgShare = rated == 0 ? 0.5 : (average / 5).clamp(0.0, 1.0);
    final double favShare = works == 0 ? 0 : favourites / works;
    final int decided = finished + dropped;
    final double finishShare = decided == 0 ? 0.5 : finished / decided;
    final double recentShare = works == 0 ? 0 : recent / works;
    final double score = (avgShare * 0.35) +
        (favShare * 0.25) +
        (finishShare * 0.20) +
        (recentShare * 0.20);
    return CuratedTag(
      key: key,
      name: name,
      originalName: originalName,
      kind: kind,
      filterNames: filterNames,
      ficCount: works,
      ratedCount: rated,
      averageRating: average,
      favourites: favourites,
      finished: finished,
      dropped: dropped,
      recentCount: recent,
      score: score,
      pinned: pinned,
      hidden: hidden,
      manual: manual,
    );
  }
}

/// My AO3 bookmark tags as a separate list, most used first. This is not the
/// curated Favorite tags list: it never mixes AO3 work tags with my own tags.
List<CuratedTag> buildBookmarkTags({
  required List<Work> works,
  Set<String> blockedBookmarkTags = const <String>{},
  bool spoilersOn = false,
}) {
  final Set<String> blocked =
      blockedBookmarkTags.map(TagRules.comparisonKey).toSet();
  final Map<String, _TagAccumulator> byKey = <String, _TagAccumulator>{};
  for (final Work work in works) {
    if (work.isHidden || work.isDeletedOnAo3) {
      continue;
    }
    if (spoilersOn &&
        (work.readingStatus == ReadingStatus.unread ||
            work.readingStatus == ReadingStatus.toBeRead ||
            work.readingStatus == ReadingStatus.pending)) {
      continue;
    }
    final Set<String> seen = <String>{};
    for (final Tag tag in work.bookmarkTags) {
      final String key = TagRules.comparisonKey(tag.name);
      if (key.isEmpty || blocked.contains(key) || !seen.add(key)) {
        continue;
      }
      byKey
          .putIfAbsent(key, () => _TagAccumulator(kind: TagKind.bookmark))
          .addWork(work, tag.name.trim(), DateTime.now().year);
    }
  }
  final List<CuratedTag> out = <CuratedTag>[];
  byKey.forEach((String key, _TagAccumulator acc) {
    out.add(acc.toTag(
      key: 'bookmark|$key',
      name: _bestSpelling(acc.spellingCounts),
      originalName: _bestSpelling(acc.spellingCounts),
      filterNames: acc.names.toList()..sort(),
      pinned: false,
      hidden: false,
      manual: false,
    ));
  });
  out.sort((CuratedTag a, CuratedTag b) {
    final int byCount = b.ficCount.compareTo(a.ficCount);
    if (byCount != 0) {
      return byCount;
    }
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

/// Tags from a curated group that match a Library filter. A canonical group
/// can cover several spellings; the library accepts any of them.
Set<String> libraryTagFilter(CuratedTag tag) => tag.filterNames.toSet();
