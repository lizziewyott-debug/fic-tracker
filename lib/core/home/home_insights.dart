/// The figures behind Home's summary widgets, worked out from the library.
///
/// Everything here is pure: no database, no network, no Flutter. That keeps the
/// numbers quick for 10,000 fics and easy to check with made-up data.
library;

import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../org/org_store.dart';
import '../tags/canonical_tag.dart';
import '../tags/tag_group_store.dart';
import '../tags/tag_rules.dart';
import 'home_layout.dart';

/// One name and how many fics it covers.
class NameCount {
  const NameCount(this.name, this.count);

  final String name;
  final int count;
}

/// One fandom on the Fandoms widget.
class FandomStat {
  const FandomStat({
    required this.name,
    required this.tagNames,
    required this.fics,
    required this.read,
    required this.unread,
    required this.wordsRead,
    required this.ratedCount,
    required this.averageRating,
    required this.isNewThisYear,
  });

  final String name;

  /// Every AO3 spelling in this fandom group, for a filter or a page.
  final List<String> tagNames;

  final int fics;
  final int read;
  final int unread;
  final int wordsRead;
  final int ratedCount;
  final double averageRating;
  final bool isNewThisYear;

  double get readFraction => fics <= 0 ? 0 : (read / fics).clamp(0.0, 1.0);
}

/// One author on the Favorite authors widget.
class AuthorStat {
  const AuthorStat({
    required this.name,
    required this.ficCount,
    required this.ratedCount,
    required this.averageRating,
    required this.favourites,
    required this.newWorks,
  });

  final String name;
  final int ficCount;
  final int ratedCount;
  final double averageRating;
  final int favourites;

  /// Fics added or bookmarked this year that I have not finished.
  final int newWorks;
}

/// Ratings and categories at a glance.
class ContentMix {
  const ContentMix({
    required this.ratings,
    required this.categories,
    required this.withoutCategory,
  });

  final List<NameCount> ratings;
  final List<NameCount> categories;

  /// Fics saved before categories were read from AO3, or with no category.
  final int withoutCategory;

  bool get isEmpty => ratings.isEmpty && categories.isEmpty;
}

/// How long the fics are, and in what languages.
class LengthSummary {
  const LengthSummary({
    required this.short,
    required this.medium,
    required this.long,
    required this.epic,
    required this.over100k,
    required this.averageLength,
    required this.withWordCount,
    required this.longestRead,
    required this.languages,
  });

  final int short;
  final int medium;
  final int long;
  final int epic;
  final int over100k;
  final int averageLength;
  final int withWordCount;

  /// The longest finished fic, or null when none has a length.
  final Work? longestRead;

  final List<NameCount> languages;
}

/// A small taste snapshot for the year. Hidden when there is too little data.
class TasteSnapshot {
  const TasteSnapshot({
    required this.isEnough,
    required this.topFandoms,
    required this.topShips,
    required this.topAuthors,
    required this.averageRating,
    required this.ratedCount,
    required this.finishRate,
    required this.decidedCount,
  });

  final bool isEnough;
  final List<NameCount> topFandoms;
  final List<NameCount> topShips;
  final List<NameCount> topAuthors;
  final double averageRating;
  final int ratedCount;
  final double finishRate;
  final int decidedCount;
}

/// What happened this week, Monday to Sunday.
class WeekSummary {
  const WeekSummary({
    required this.weekStart,
    required this.wordsRead,
    required this.chaptersRead,
    required this.finished,
    required this.readingMinutes,
    required this.readingMinutesEstimated,
  });

  final DateTime weekStart;
  final int wordsRead;
  final int chaptersRead;
  final int finished;

  /// Estimated from the words read, at 200 words a minute. The app does not
  /// time how long a person reads.
  final int readingMinutes;
  final bool readingMinutesEstimated;
}

/// Progress in one collection or challenge I take part in.
class CollectionProgress {
  const CollectionProgress({
    required this.name,
    required this.total,
    required this.read,
    required this.isChallenge,
  });

  final String name;
  final int total;
  final int read;
  final bool isChallenge;

  double get fraction => total <= 0 ? 0 : (read / total).clamp(0.0, 1.0);
}

/// A series I have started, with the next fic to read.
class SeriesProgress {
  const SeriesProgress({
    required this.name,
    required this.total,
    required this.read,
    required this.next,
  });

  final String name;
  final int total;
  final int read;
  final Work? next;
}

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

bool _finished(Work work) =>
    work.readingStatus == ReadingStatus.read ||
    work.readingStatus == ReadingStatus.rereading;

bool _dropped(Work work) => work.readingStatus == ReadingStatus.dropped;

bool _spoilerBlocked(Work work, bool spoilersOn) =>
    spoilersOn &&
    (work.readingStatus == ReadingStatus.unread ||
        work.readingStatus == ReadingStatus.toBeRead ||
        work.readingStatus == ReadingStatus.pending);

DateTime? _addedAt(Work work) =>
    work.bookmarkedAt ?? work.createdAt ?? work.dateStarted;

String _lower(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

String _bestSpelling(Map<String, int> counts, String fallback) {
  String best = fallback;
  int most = -1;
  for (final MapEntry<String, int> entry in counts.entries) {
    if (entry.value > most) {
      best = entry.key;
      most = entry.value;
    }
  }
  return best;
}

/// Top fandoms by fics, words read or my average rating.
List<FandomStat> buildFandoms({
  required List<Work> works,
  required FandomRank rank,
  Map<String, CanonicalTag> canonical = const <String, CanonicalTag>{},
  List<TagGroup> groups = const <TagGroup>[],
  Set<String> blockedTags = const <String>{},
  bool spoilersOn = false,
  int? year,
}) {
  final int thisYear = year ?? DateTime.now().year;
  final Set<String> blocked = blockedTags.map(_lower).toSet();
  final _Union names = _Union();
  final Map<String, String> hints = <String, String>{};
  final Map<String, Map<String, int>> spellings = <String, Map<String, int>>{};
  final Map<String, int> fics = <String, int>{};
  final Map<String, int> read = <String, int>{};
  final Map<String, int> wordsRead = <String, int>{};
  final Map<String, int> rated = <String, int>{};
  final Map<String, int> ratingTotal = <String, int>{};
  final Map<String, DateTime> firstSeen = <String, DateTime>{};

  String? usable(String name) {
    final String clean = name.trim();
    if (clean.isEmpty || blocked.contains(_lower(clean))) {
      return null;
    }
    return clean;
  }

  for (final CanonicalTag tag in canonical.values) {
    final String? main = usable(tag.mainTag);
    final String? asked = usable(tag.name);
    if (main == null && asked == null) {
      continue;
    }
    final String rootName = main ?? asked!;
    final String root = _lower(rootName);
    names.find(root);
    hints.putIfAbsent(root, () => rootName);
    for (final String synonym in <String>[tag.name, ...tag.synonyms]) {
      final String? other = usable(synonym);
      if (other != null) {
        names.union(root, _lower(other));
      }
    }
  }
  for (final TagGroup group in groups) {
    final List<String> members = <String>[
      for (final String raw in <String>[group.name, ...group.tags])
        if (usable(raw) != null) raw.trim(),
    ];
    if (members.isEmpty) {
      continue;
    }
    final String root = _lower(members.first);
    names.find(root);
    hints.putIfAbsent(root, () => group.name.trim());
    for (final String member in members.skip(1)) {
      names.union(root, _lower(member));
    }
  }

  for (final Work work in works) {
    if (work.isHidden ||
        work.isDeletedOnAo3 ||
        _spoilerBlocked(work, spoilersOn)) {
      continue;
    }
    final Set<String> seen = <String>{};
    for (final Tag tag in work.tags) {
      if (tag.kind != TagKind.fandom) {
        continue;
      }
      final String? name = usable(tag.name);
      if (name == null) {
        continue;
      }
      final String root = names.find(_lower(name));
      if (!seen.add(root)) {
        continue;
      }
      fics[root] = (fics[root] ?? 0) + 1;
      final Map<String, int> counts =
          spellings.putIfAbsent(root, () => <String, int>{});
      counts[name] = (counts[name] ?? 0) + 1;
      if (_finished(work)) {
        read[root] = (read[root] ?? 0) + 1;
        wordsRead[root] = (wordsRead[root] ?? 0) + (work.wordCount ?? 0);
      }
      final int? rating = work.personalRating;
      if (rating != null) {
        rated[root] = (rated[root] ?? 0) + 1;
        ratingTotal[root] = (ratingTotal[root] ?? 0) + rating;
      }
      final DateTime? when =
          _addedAt(work) ?? work.dateStarted ?? work.dateFinished;
      if (when != null) {
        final DateTime? old = firstSeen[root];
        if (old == null || when.isBefore(old)) {
          firstSeen[root] = when;
        }
      }
    }
  }

  final List<FandomStat> out = <FandomStat>[];
  fics.forEach((String root, int count) {
    final Map<String, int> counts = spellings[root] ?? <String, int>{};
    final String name = hints[root] ?? _bestSpelling(counts, root);
    final int readCount = read[root] ?? 0;
    final DateTime? first = firstSeen[root];
    out.add(FandomStat(
      name: name,
      tagNames: counts.keys.toList()..sort(),
      fics: count,
      read: readCount,
      unread: count - readCount,
      wordsRead: wordsRead[root] ?? 0,
      ratedCount: rated[root] ?? 0,
      averageRating:
          (rated[root] ?? 0) == 0 ? 0 : (ratingTotal[root] ?? 0) / rated[root]!,
      isNewThisYear: first != null && first.year == thisYear,
    ));
  });

  out.sort((FandomStat a, FandomStat b) {
    int by;
    switch (rank) {
      case FandomRank.count:
        by = b.fics.compareTo(a.fics);
      case FandomRank.wordsRead:
        by = b.wordsRead.compareTo(a.wordsRead);
        if (by == 0) {
          by = b.fics.compareTo(a.fics);
        }
      case FandomRank.averageRating:
        by = b.averageRating.compareTo(a.averageRating);
        if (by == 0) {
          by = b.ratedCount.compareTo(a.ratedCount);
        }
        if (by == 0) {
          by = b.fics.compareTo(a.fics);
        }
    }
    if (by != 0) {
      return by;
    }
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

/// Authors ranked by fic count, my ratings and my favourites. A marker shows
/// authors with new works this year.
List<AuthorStat> buildAuthors({
  required List<Work> works,
  Set<String> blockedAuthors = const <String>{},
  int? year,
}) {
  final int thisYear = year ?? DateTime.now().year;
  final Set<String> blocked = blockedAuthors.map(_lower).toSet();
  final Map<String, List<Work>> byAuthor = <String, List<Work>>{};
  final Map<String, String> spelling = <String, String>{};
  for (final Work work in works) {
    if (work.isHidden || work.isDeletedOnAo3) {
      continue;
    }
    final Set<String> seen = <String>{};
    for (final dynamic author in work.authors) {
      final String name = '${author.name}'.trim();
      final String key = _lower(name);
      if (key.isEmpty || blocked.contains(key) || !seen.add(key)) {
        continue;
      }
      byAuthor.putIfAbsent(key, () => <Work>[]).add(work);
      spelling.putIfAbsent(key, () => name);
    }
  }
  final List<AuthorStat> out = <AuthorStat>[];
  byAuthor.forEach((String key, List<Work> list) {
    int rated = 0;
    int total = 0;
    int favourites = 0;
    int newWorks = 0;
    for (final Work work in list) {
      final int? rating = work.personalRating;
      if (rating != null) {
        rated++;
        total += rating;
      }
      if (work.isFavorite) {
        favourites++;
      }
      final DateTime? added = _addedAt(work);
      if (added?.year == thisYear && !_finished(work)) {
        newWorks++;
      }
    }
    out.add(AuthorStat(
      name: spelling[key] ?? key,
      ficCount: list.length,
      ratedCount: rated,
      averageRating: rated == 0 ? 0 : total / rated,
      favourites: favourites,
      newWorks: newWorks,
    ));
  });
  out.sort((AuthorStat a, AuthorStat b) {
    int by = b.ficCount.compareTo(a.ficCount);
    if (by == 0) {
      by = b.favourites.compareTo(a.favourites);
    }
    if (by == 0) {
      by = b.averageRating.compareTo(a.averageRating);
    }
    if (by == 0) {
      by = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }
    return by;
  });
  return out;
}

/// Ratings and categories, counts only.
ContentMix buildContentMix(
  List<Work> works, {
  bool spoilersOn = false,
}) {
  final Map<String, int> ratings = <String, int>{};
  final Map<String, int> categories = <String, int>{};
  int withoutCategory = 0;
  for (final Work work in works) {
    if (work.isHidden ||
        work.isDeletedOnAo3 ||
        _spoilerBlocked(work, spoilersOn)) {
      continue;
    }
    final String rating = (work.rating ?? '').trim();
    if (rating.isNotEmpty) {
      ratings[rating] = (ratings[rating] ?? 0) + 1;
    }
    final Set<String> seen = <String>{};
    for (final Tag tag in work.tags) {
      if (tag.kind == TagKind.category) {
        final String name = tag.name.trim();
        final String key = _lower(name);
        if (key.isNotEmpty && seen.add(key)) {
          categories[name] = (categories[name] ?? 0) + 1;
        }
      }
    }
    if (seen.isEmpty) {
      withoutCategory++;
    }
  }
  List<NameCount> sorted(Map<String, int> map) {
    final List<NameCount> list = <NameCount>[
      for (final MapEntry<String, int> entry in map.entries)
        NameCount(entry.key, entry.value),
    ]..sort((NameCount a, NameCount b) {
        final int by = b.count.compareTo(a.count);
        if (by != 0) {
          return by;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list;
  }

  return ContentMix(
    ratings: sorted(ratings),
    categories: sorted(categories),
    withoutCategory: withoutCategory,
  );
}

/// Length bands and languages. Short is under 5k, medium under 25k, long under
/// 100k, and epic is 100k or more.
LengthSummary buildLengthSummary(List<Work> works, {bool spoilersOn = false}) {
  int short = 0;
  int medium = 0;
  int long = 0;
  int epic = 0;
  int totalWords = 0;
  int known = 0;
  Work? longestRead;
  final Map<String, int> languages = <String, int>{};

  for (final Work work in works) {
    if (work.isHidden || work.isDeletedOnAo3) {
      continue;
    }
    final int? words = work.wordCount;
    if (words != null && words > 0) {
      known++;
      totalWords += words;
      if (words < 5000) {
        short++;
      } else if (words < 25000) {
        medium++;
      } else if (words < 100000) {
        long++;
      } else {
        epic++;
      }
      if (_finished(work) &&
          (longestRead == null || words > (longestRead.wordCount ?? 0))) {
        longestRead = work;
      }
    }
    if (!_spoilerBlocked(work, spoilersOn)) {
      final String language = (work.language ?? '').trim();
      if (language.isNotEmpty) {
        languages[language] = (languages[language] ?? 0) + 1;
      }
    }
  }

  final List<NameCount> languageList = <NameCount>[
    for (final MapEntry<String, int> e in languages.entries)
      NameCount(e.key, e.value),
  ]..sort((NameCount a, NameCount b) {
      final int by = b.count.compareTo(a.count);
      if (by != 0) {
        return by;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

  return LengthSummary(
    short: short,
    medium: medium,
    long: long,
    epic: epic,
    over100k: epic,
    averageLength: known == 0 ? 0 : (totalWords / known).round(),
    withWordCount: known,
    longestRead: longestRead,
    languages: languageList,
  );
}

/// The year in a few lines: top fandoms, ships and authors, average rating and
/// finish rate. [isEnough] is false when the numbers would be guesswork.
TasteSnapshot buildTasteSnapshot(
  List<Work> works, {
  int? year,
  bool spoilersOn = false,
}) {
  final int thisYear = year ?? DateTime.now().year;
  final Map<String, int> fandoms = <String, int>{};
  final Map<String, Map<String, int>> fandomSpell =
      <String, Map<String, int>>{};
  final Map<String, int> ships = <String, int>{};
  final Map<String, Map<String, int>> shipSpell = <String, Map<String, int>>{};
  final Map<String, int> authors = <String, int>{};
  final Map<String, String> authorSpell = <String, String>{};

  int rated = 0;
  int ratingTotal = 0;
  int finished = 0;
  int dropped = 0;
  int visible = 0;

  for (final Work work in works) {
    if (work.isHidden || work.isDeletedOnAo3) {
      continue;
    }
    visible++;
    final int? rating = work.personalRating;
    if (rating != null) {
      rated++;
      ratingTotal += rating;
    }
    if (_finished(work)) {
      finished++;
    } else if (_dropped(work)) {
      dropped++;
    }
    final DateTime? when =
        work.dateFinished ?? (_finished(work) ? work.updatedAt : null);
    if (when?.year != thisYear || _spoilerBlocked(work, spoilersOn)) {
      continue;
    }
    final Set<String> seenF = <String>{};
    for (final Tag tag in work.tags) {
      if (tag.kind == TagKind.fandom) {
        final String key = _lower(tag.name);
        if (key.isNotEmpty && seenF.add(key)) {
          fandoms[key] = (fandoms[key] ?? 0) + 1;
          fandomSpell.putIfAbsent(key, () => <String, int>{})[tag.name] =
              (fandomSpell[key]?[tag.name] ?? 0) + 1;
        }
      }
    }
    final Set<String> seenS = <String>{};
    for (final Tag tag in work.tags) {
      if (tag.kind == TagKind.relationship) {
        final String key = TagRules.pairKey(tag.name);
        if (key.isNotEmpty && seenS.add(key)) {
          ships[key] = (ships[key] ?? 0) + 1;
          shipSpell.putIfAbsent(key, () => <String, int>{})[tag.name] =
              (shipSpell[key]?[tag.name] ?? 0) + 1;
        }
      }
    }
    final Set<String> seenA = <String>{};
    for (final dynamic author in work.authors) {
      final String name = '${author.name}'.trim();
      final String key = _lower(name);
      if (key.isNotEmpty && seenA.add(key)) {
        authors[key] = (authors[key] ?? 0) + 1;
        authorSpell.putIfAbsent(key, () => name);
      }
    }
  }

  List<NameCount> top(Map<String, int> counts, String Function(String) name) {
    final List<NameCount> list = <NameCount>[
      for (final MapEntry<String, int> e in counts.entries)
        NameCount(name(e.key), e.value),
    ]..sort((NameCount a, NameCount b) {
        final int by = b.count.compareTo(a.count);
        if (by != 0) {
          return by;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list.take(3).toList(growable: false);
  }

  final int decided = finished + dropped;
  return TasteSnapshot(
    isEnough: visible >= 3 && (rated >= 1 || finished >= 2),
    topFandoms: top(
        fandoms,
        (String key) =>
            _bestSpelling(fandomSpell[key] ?? <String, int>{}, key)),
    topShips: top(ships,
        (String key) => _bestSpelling(shipSpell[key] ?? <String, int>{}, key)),
    topAuthors: top(authors, (String key) => authorSpell[key] ?? key),
    averageRating: rated == 0 ? 0 : ratingTotal / rated,
    ratedCount: rated,
    finishRate: decided == 0 ? 0 : finished / decided,
    decidedCount: decided,
  );
}

/// What I finished this week, Monday to Sunday. [now] is for tests.
WeekSummary buildWeekSummary(
  List<Work> works, {
  DateTime? now,
}) {
  final DateTime today = now ?? DateTime.now();
  final DateTime day = DateTime(today.year, today.month, today.day);
  final DateTime start = day.subtract(Duration(days: day.weekday - 1));
  final DateTime end = start.add(const Duration(days: 7));
  int words = 0;
  int chapters = 0;
  int count = 0;
  for (final Work work in works) {
    if (work.isHidden || work.isDeletedOnAo3) {
      continue;
    }
    final DateTime? when = work.dateFinished;
    if (when == null || when.isBefore(start) || !when.isBefore(end)) {
      continue;
    }
    count++;
    words += work.wordCount ?? 0;
    chapters += work.chaptersPosted ?? 0;
  }
  final int minutes = (words / 200).round();
  return WeekSummary(
    weekStart: start,
    wordsRead: words,
    chaptersRead: chapters,
    finished: count,
    readingMinutes: minutes,
    readingMinutesEstimated: words > 0,
  );
}

/// Progress in each AO3 collection my bookmarks are in. The collection names
/// are the ones AO3 shows on my bookmarks. Nothing is sent to AO3.
List<CollectionProgress> buildCollections(List<Work> works) {
  final Map<String, String> names = <String, String>{};
  final Map<String, int> total = <String, int>{};
  final Map<String, int> read = <String, int>{};
  for (final Work work in works) {
    if (work.isHidden || work.isDeletedOnAo3) {
      continue;
    }
    final String raw = work.bookmarkCollections ?? '';
    final Set<String> seen = <String>{};
    for (final String part in raw.split(',')) {
      final String name = part.trim();
      final String key = _lower(name);
      if (key.isEmpty || !seen.add(key)) {
        continue;
      }
      names.putIfAbsent(key, () => name);
      total[key] = (total[key] ?? 0) + 1;
      if (_finished(work)) {
        read[key] = (read[key] ?? 0) + 1;
      }
    }
  }
  final List<CollectionProgress> out = <CollectionProgress>[
    for (final MapEntry<String, int> entry in total.entries)
      CollectionProgress(
        name: names[entry.key] ?? entry.key,
        total: entry.value,
        read: read[entry.key] ?? 0,
        isChallenge: entry.key.contains('challenge'),
      ),
  ]..sort((CollectionProgress a, CollectionProgress b) {
      final int by = b.total.compareTo(a.total);
      if (by != 0) {
        return by;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return out;
}

/// Series I have started that still have a next fic to read.
List<SeriesProgress> buildSeriesProgress(List<SeriesGroup> series) {
  final List<SeriesProgress> out = <SeriesProgress>[];
  for (final SeriesGroup group in series) {
    final int read = group.works.where(_finished).length;
    final bool started = group.works.any((Work work) =>
        _finished(work) ||
        work.readingStatus == ReadingStatus.reading ||
        work.readingStatus == ReadingStatus.rereading);
    if (!started || group.nextToRead == null) {
      continue;
    }
    out.add(SeriesProgress(
      name: group.name,
      total: group.works.length,
      read: read,
      next: group.nextToRead,
    ));
  }
  return out;
}
