/// My taste: what I love and what I do not, read from my own ratings.
///
/// Nothing here leaves the device and nothing is downloaded. The profile uses
/// the library I already have: my personal rating, my favourites and the tags
/// on each work. It follows the tag rules, so "A/B" and "B/A" count as one
/// pairing, and a blocked tag never appears.
///
/// This file is pure: no database, no Flutter. That makes it easy to test.
library;

import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../tags/tag_rules.dart';

/// One taste line: a tag, how many works carry it, and how I rated them.
class TasteTag {
  const TasteTag({
    required this.name,
    required this.works,
    required this.ratedWorks,
    required this.average,
    required this.favourites,
  });

  /// The spelling shown, which is the one used by the most works.
  final String name;

  /// Works with this tag, hidden works left out.
  final int works;

  /// Of those, how many I gave a rating.
  final int ratedWorks;

  /// The average of my ratings from 1 to 5. Zero when I rated none.
  final double average;

  /// Of those, how many I marked as a favourite.
  final int favourites;

  /// True when I rated at least one work with this tag.
  bool get isRated => ratedWorks > 0;

  @override
  String toString() => '$name ($works works, ${average.toStringAsFixed(1)})';
}

/// One stretch of work length, and how I rate works of that length.
class LengthBand {
  const LengthBand({
    required this.label,
    required this.works,
    required this.ratedWorks,
    required this.average,
  });

  final String label;
  final int works;
  final int ratedWorks;
  final double average;

  @override
  String toString() => '$label: $works works, ${average.toStringAsFixed(1)}';
}

/// Everything the taste screen shows.
class TasteProfile {
  const TasteProfile({
    required this.works,
    required this.ratedWorks,
    required this.favourites,
    required this.finished,
    required this.dropped,
    required this.averageRating,
    required this.fandoms,
    required this.pairings,
    required this.tags,
    required this.loved,
    required this.notForMe,
    required this.lengths,
    required this.ratingCounts,
  });

  /// Works in the library with a hidden work left out.
  final int works;

  /// Works that have my own rating.
  final int ratedWorks;

  final int favourites;

  /// Works I finished: Read, Re-reading or Re-read.
  final int finished;

  final int dropped;

  /// My average rating from 1 to 5. Zero when I rated nothing.
  final double averageRating;

  final List<TasteTag> fandoms;
  final List<TasteTag> pairings;
  final List<TasteTag> tags;

  /// Tags I rate highest, at least [minRatedWorks] rated works each.
  final List<TasteTag> loved;

  /// Tags I rate lowest, at least [minRatedWorks] rated works each.
  final List<TasteTag> notForMe;

  final List<LengthBand> lengths;

  /// How many works got each rating, from 1 to 5.
  final Map<int, int> ratingCounts;

  /// True when I have rated so few works that the rest is guesswork.
  bool get isThin => ratedWorks < 3;

  /// The length I rate highest, when at least three works of that length are
  /// rated. Null when there is no clear favourite length.
  LengthBand? get bestLength {
    LengthBand? best;
    for (final LengthBand band in lengths) {
      if (band.ratedWorks < 3) {
        continue;
      }
      if (best == null || band.average > best.average) {
        best = band;
      }
    }
    return best;
  }
}

const List<String> kLengthLabels = <String>[
  'Under 5k',
  '5k to 20k',
  '20k to 60k',
  '60k to 100k',
  'Over 100k',
];

/// The tag kinds that say what a story is like, for taste.
const List<TagKind> kTasteKinds = <TagKind>[
  TagKind.fandom,
  TagKind.relationship,
  TagKind.freeform,
  TagKind.mood,
  TagKind.trope,
];

/// Reads my taste out of [works].
///
/// [blockedTags] are the tags I hid. Hidden tags never appear, as everywhere
/// else in the app. [minRatedWorks] is the smallest number of rated works a tag
/// needs before it can count as one I love or one that is not for me.
TasteProfile buildTasteProfile(
  List<Work> works, {
  Set<String> blockedTags = const <String>{},
  int minRatedWorks = 3,
  int top = 8,
  double lovedFrom = 4.0,
  double notForMeAtOrBelow = 2.0,
}) {
  final Set<String> blocked = <String>{
    for (final String name in blockedTags) ...[
      TagRules.comparisonKey(name),
      TagRules.pairKey(name),
    ],
  };

  final List<Work> shown = <Work>[
    for (final Work work in works)
      if (!work.isHidden) work,
  ];

  int ratedWorks = 0;
  int favourites = 0;
  int finished = 0;
  int dropped = 0;
  int ratingTotal = 0;
  final Map<int, int> ratingCounts = <int, int>{1: 0, 2: 0, 3: 0, 4: 0, 5: 0};

  // key -> spelling -> times used. The key carries the tag kind, so a fandom
  // and a pairing with the same words stay apart.
  final Map<String, Map<String, int>> spellingsByKey =
      <String, Map<String, int>>{};
  final Map<String, Map<String, int>> fandomKeys = <String, Map<String, int>>{};
  final Map<String, Map<String, int>> pairingKeys =
      <String, Map<String, int>>{};
  final Map<String, Map<String, int>> tagKeys = <String, Map<String, int>>{};
  // key -> every work with that tag
  final Map<String, List<Work>> worksByTag = <String, List<Work>>{};

  final List<List<int?>> lengthRatings =
      List<List<int?>>.generate(kLengthLabels.length, (_) => <int?>[]);

  for (final Work work in shown) {
    final int? rating = work.personalRating;
    if (rating != null) {
      ratedWorks++;
      ratingTotal += rating;
      ratingCounts[rating] = (ratingCounts[rating] ?? 0) + 1;
    }
    if (work.isFavorite) {
      favourites++;
    }
    switch (work.readingStatus) {
      case ReadingStatus.read:
      case ReadingStatus.rereading:
        finished++;
      case ReadingStatus.dropped:
        dropped++;
      default:
        break;
    }

    final int band = _bandFor(work.wordCount);
    if (band >= 0) {
      lengthRatings[band].add(rating);
    }

    final Set<String> seen = <String>{};
    for (final Tag tag in work.tags) {
      if (!kTasteKinds.contains(tag.kind)) {
        continue;
      }
      final String core = TagRules.tagKey(tag.name, tag.kind);
      if (core.isEmpty || blocked.contains(core) || seen.contains(core)) {
        continue;
      }
      seen.add(core);
      final String key = '${tag.kind.dbValue}|$core';
      worksByTag.putIfAbsent(key, () => <Work>[]).add(work);
      final Map<String, int> spellings =
          spellingsByKey.putIfAbsent(key, () => <String, int>{});
      spellings[tag.name] = (spellings[tag.name] ?? 0) + 1;
      final Map<String, Map<String, int>> list;
      switch (tag.kind) {
        case TagKind.fandom:
          list = fandomKeys;
        case TagKind.relationship:
          list = pairingKeys;
        default:
          list = tagKeys;
      }
      list.putIfAbsent(key, () => <String, int>{})[key] = 0;
    }
  }

  final Map<String, TasteTag> byKey = <String, TasteTag>{};
  worksByTag.forEach((String key, List<Work> group) {
    final Map<String, int> spellings =
        spellingsByKey[key] ?? const <String, int>{};
    int rated = 0;
    int total = 0;
    int loves = 0;
    for (final Work work in group) {
      final int? rating = work.personalRating;
      if (rating != null) {
        rated++;
        total += rating;
      }
      if (work.isFavorite) {
        loves++;
      }
    }
    byKey[key] = TasteTag(
      name: _shownName(spellings, key),
      works: group.length,
      ratedWorks: rated,
      average: rated == 0 ? 0 : total / rated,
      favourites: loves,
    );
  });

  List<TasteTag> pick(Map<String, Map<String, int>> keys, int take) {
    final List<TasteTag> list = <TasteTag>[
      for (final String key in keys.keys)
        if (byKey[key] != null) byKey[key]!,
    ]..sort(_byWorks);
    return list.take(take).toList(growable: false);
  }

  final List<TasteTag> all = byKey.values.toList(growable: false);
  final List<TasteTag> loved = all
      .where((TasteTag t) =>
          t.ratedWorks >= minRatedWorks && t.average >= lovedFrom)
      .toList()
    ..sort((TasteTag a, TasteTag b) {
      final int byAverage = b.average.compareTo(a.average);
      if (byAverage != 0) {
        return byAverage;
      }
      return _byWorks(a, b);
    });
  final List<TasteTag> notForMe = all
      .where((TasteTag t) =>
          t.ratedWorks >= minRatedWorks && t.average <= notForMeAtOrBelow)
      .toList()
    ..sort((TasteTag a, TasteTag b) {
      final int byAverage = a.average.compareTo(b.average);
      if (byAverage != 0) {
        return byAverage;
      }
      return _byWorks(a, b);
    });

  final List<LengthBand> lengths = <LengthBand>[
    for (int i = 0; i < kLengthLabels.length; i++)
      LengthBand(
        label: kLengthLabels[i],
        works: lengthRatings[i].length,
        ratedWorks: lengthRatings[i].where((int? r) => r != null).length,
        average: _average(lengthRatings[i]),
      ),
  ];

  return TasteProfile(
    works: shown.length,
    ratedWorks: ratedWorks,
    favourites: favourites,
    finished: finished,
    dropped: dropped,
    averageRating: ratedWorks == 0 ? 0 : ratingTotal / ratedWorks,
    fandoms: pick(fandomKeys, top),
    pairings: pick(pairingKeys, top),
    tags: pick(tagKeys, top),
    loved: loved.take(10).toList(growable: false),
    notForMe: notForMe.take(10).toList(growable: false),
    lengths: lengths,
    ratingCounts: ratingCounts,
  );
}

/// The spelling used by most works, so the list reads like AO3.
String _shownName(
  Map<String, int> spellings,
  String key,
) {
  if (spellings.isNotEmpty) {
    return TagRules.shownName(spellings);
  }
  return key;
}

int _byWorks(TasteTag a, TasteTag b) {
  final int byWorks = b.works.compareTo(a.works);
  if (byWorks != 0) {
    return byWorks;
  }
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

int _bandFor(int? words) {
  if (words == null || words <= 0) {
    return -1;
  }
  if (words < 5000) {
    return 0;
  }
  if (words < 20000) {
    return 1;
  }
  if (words < 60000) {
    return 2;
  }
  if (words < 100000) {
    return 3;
  }
  return 4;
}

double _average(List<int?> ratings) {
  int total = 0;
  int count = 0;
  for (final int? rating in ratings) {
    if (rating != null) {
      total += rating;
      count++;
    }
  }
  return count == 0 ? 0 : total / count;
}
