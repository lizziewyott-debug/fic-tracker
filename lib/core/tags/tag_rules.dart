/// Tag rules: how tags with the same meaning are counted and shown.
///
/// The rules come from the master prompt:
/// - a tag is compared ignoring capital letters and extra spaces;
/// - "A/B" and "B/A" name the same relationship, so they are counted once;
/// - "A/B" (romantic) and "A&B" (platonic) are never merged with each other;
/// - each work counts once under a combined tag;
/// - the spelling used most often is the one shown;
/// - the first relationship tag is the main pairing, unless I picked another.
///
/// This file is pure: no database, no Flutter. That keeps the rules easy to
/// test and safe to use in a list or a filter.
library;

import '../models/enums.dart';

/// A tag name and how many works have it.
class TagCount {
  const TagCount(this.name, this.count);

  /// The name as AO3 spells it, or as I spelled my own tag.
  final String name;

  /// How many works have this tag. One work adds one, never more.
  final int count;

  @override
  String toString() => '$name ($count)';
}

/// A pairing that is written both with "/" and with "&" somewhere in my
/// library. The two stay separate; the screen only warns me about them.
class PairClash {
  const PairClash({required this.slashName, required this.andName});

  final String slashName;
  final String andName;

  @override
  String toString() => '$slashName / $andName';
}

class TagRules {
  const TagRules._();

  /// The form used to decide that two tags are the same.
  ///
  /// Lower case, single spaces, no leading or trailing space.
  static String comparisonKey(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  /// True when the tag joins two people with "&" (platonic).
  static bool hasAmpersand(String name) => name.contains('&');

  /// True when the tag joins two people with "/" (romantic or sexual).
  static bool hasSlash(String name) => name.contains('/');

  /// The names inside a pairing, trimmed and without empty parts.
  static List<String> pairParts(String name) {
    return name
        .replaceAll('&', '/')
        .split('/')
        .map((String part) => part.trim())
        .where((String part) => part.isNotEmpty)
        .toList(growable: false);
  }

  /// A key for a pairing that ignores the order of the two people.
  ///
  /// "Kirk/Spock" and "Spock/Kirk" give the same key. "Kirk & Spock" gives a
  /// different key, because "/" and "&" mean different things.
  static String pairKey(String name) {
    final String joiner = hasAmpersand(name) ? '&' : '/';
    final List<String> parts = pairParts(name);
    final List<String> keys = parts.map(comparisonKey).toList(growable: true)
      ..sort();
    return keys.isEmpty ? comparisonKey(name) : keys.join(joiner);
  }

  /// The key for any tag, which also respects the kind of tag.
  static String tagKey(String name, TagKind kind) {
    return kind == TagKind.relationship ? pairKey(name) : comparisonKey(name);
  }

  /// Counts the tags of many works, one count per work per tag.
  ///
  /// Each inner list is one work's tags. A tag written twice on the same work
  /// still counts once.
  static List<TagCount> countPerWork(Iterable<List<String>> tagsPerWork) {
    final Map<String, Map<String, int>> spellings =
        <String, Map<String, int>>{};
    for (final List<String> tags in tagsPerWork) {
      final Set<String> seen = <String>{};
      for (final String name in tags) {
        final String key = comparisonKey(name);
        if (key.isEmpty || !seen.add(key)) {
          continue;
        }
        final Map<String, int> counts =
            spellings.putIfAbsent(key, () => <String, int>{});
        counts[name] = (counts[name] ?? 0) + 1;
      }
    }
    return _toCounts(spellings);
  }

  /// Combines relationship tags that name the same pair in another order.
  ///
  /// The counts are added, and the spelling used by the most works is shown.
  static List<TagCount> combineRelationships(List<TagCount> tags) {
    final Map<String, Map<String, int>> spellings =
        <String, Map<String, int>>{};
    final List<TagCount> others = <TagCount>[];
    for (final TagCount tag in tags) {
      if (tag.count <= 0) {
        continue;
      }
      final List<String> parts = pairParts(tag.name);
      if (parts.length != 2) {
        // A single-name relationship, or something very unusual. Leave it be.
        others.add(tag);
        continue;
      }
      final String key = pairKey(tag.name);
      final Map<String, int> counts =
          spellings.putIfAbsent(key, () => <String, int>{});
      counts[tag.name] = (counts[tag.name] ?? 0) + tag.count;
    }
    return _sorted(<TagCount>[..._toCounts(spellings), ...others]);
  }

  /// Combines character names I marked as the same person.
  ///
  /// [merges] maps a comparison key to the comparison key it becomes, for
  /// example `{"james t. kirk": "jim kirk"}`. Names that point to each other
  /// are followed to the end, so a chain of merges still works.
  static List<TagCount> combineCharacters(
    List<TagCount> tags,
    Map<String, String> merges,
  ) {
    final Map<String, Map<String, int>> spellings =
        <String, Map<String, int>>{};
    for (final TagCount tag in tags) {
      if (tag.count <= 0) {
        continue;
      }
      final String key = _root(comparisonKey(tag.name), merges);
      final Map<String, int> counts =
          spellings.putIfAbsent(key, () => <String, int>{});
      counts[tag.name] = (counts[tag.name] ?? 0) + tag.count;
    }
    return _toCounts(spellings);
  }

  /// The name to show for one group of spellings: the most used one.
  static String shownName(Map<String, int> spellings) {
    String best = '';
    int bestCount = -1;
    for (final MapEntry<String, int> entry in spellings.entries) {
      if (entry.value > bestCount) {
        best = entry.key;
        bestCount = entry.value;
      }
    }
    return best;
  }

  /// The main pairing: the first relationship tag, unless I picked another.
  static String? mainPairingName(
    List<String> relationshipNames, {
    String? override,
  }) {
    final String picked = (override ?? '').trim();
    if (picked.isNotEmpty) {
      return picked;
    }
    return relationshipNames.isEmpty ? null : relationshipNames.first;
  }

  /// True when [name] is the main pairing under the same rules as
  /// [mainPairingName]. A "/" pairing matches only another "/" pairing.
  static bool isMainPairing(
    String name,
    List<String> relationshipNames, {
    String? override,
  }) {
    final String? main = mainPairingName(relationshipNames, override: override);
    if (main == null) {
      return false;
    }
    return pairKey(main) == pairKey(name) &&
        hasAmpersand(main) == hasAmpersand(name);
  }

  /// Pairs that I wrote once with "/" and once with "&".
  ///
  /// These are never merged. The list is only there so I can see them.
  static List<PairClash> slashAndAmpersandClashes(List<TagCount> tags) {
    final Map<String, String> slash = <String, String>{};
    final Map<String, String> and = <String, String>{};
    for (final TagCount tag in tags) {
      final List<String> parts = pairParts(tag.name);
      if (parts.length != 2) {
        continue;
      }
      // A key without the joiner, so the two kinds can be compared.
      final List<String> keys = parts.map(comparisonKey).toList(growable: true)
        ..sort();
      final String people = keys.join(' & ');
      if (hasAmpersand(tag.name)) {
        and.putIfAbsent(people, () => tag.name);
      } else if (hasSlash(tag.name)) {
        slash.putIfAbsent(people, () => tag.name);
      }
    }
    return <PairClash>[
      for (final String people in slash.keys)
        if (and.containsKey(people))
          PairClash(slashName: slash[people]!, andName: and[people]!),
    ];
  }

  /// Follows a chain of merges to its end. A loop stops at its first step.
  static String _root(String key, Map<String, String> merges) {
    String current = key;
    final Set<String> seen = <String>{current};
    while (true) {
      final String? next = merges[current];
      if (next == null || next == current || !seen.add(next)) {
        return current;
      }
      current = next;
    }
  }

  /// Turns "key -> (spelling -> count)" into a sorted list of counts.
  static List<TagCount> _toCounts(Map<String, Map<String, int>> spellings) {
    final List<TagCount> result = <TagCount>[];
    for (final Map<String, int> group in spellings.values) {
      int total = 0;
      for (final int count in group.values) {
        total += count;
      }
      result.add(TagCount(shownName(group), total));
    }
    return _sorted(result);
  }

  /// Most used first, then by name so the order never jumps about.
  static List<TagCount> _sorted(List<TagCount> tags) {
    final List<TagCount> result = List<TagCount>.of(tags);
    result.sort((TagCount a, TagCount b) {
      final int byCount = b.count.compareTo(a.count);
      if (byCount != 0) {
        return byCount;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return result;
  }
}
