/// Which tags lead where: the most common tags inside each fandom.
///
/// A crossover belongs to every fandom it names, so it is counted under each of
/// them, as the master prompt asks.
library;

import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';

class TagCount {
  const TagCount(this.name, this.works);

  final String name;
  final int works;
}

class FandomStat {
  const FandomStat({
    required this.fandom,
    required this.works,
    required this.tags,
  });

  final String fandom;

  /// How many works in my library carry this fandom.
  final int works;

  /// The most common tags among those works, largest first.
  final List<TagCount> tags;
}

/// Fandoms with at least [minWorks] works, largest first. Tags need at least
/// [minTags] works before they are shown.
List<FandomStat> fandomStats(
  List<Work> works, {
  int minWorks = 1,
  int minTags = 2,
  int topTags = 8,
  Set<String> blockedTags = const <String>{},
}) {
  final Set<String> blocked = blockedTags.map(lowerTag).toSet();
  final Map<String, List<Work>> byFandom = <String, List<Work>>{};
  for (final Work work in works) {
    for (final Tag fandom in work.fandoms) {
      byFandom.putIfAbsent(fandom.name, () => <Work>[]).add(work);
    }
  }
  final List<FandomStat> stats = <FandomStat>[];
  byFandom.forEach((String fandom, List<Work> group) {
    if (group.length < minWorks) {
      return;
    }
    final Map<String, int> counts = <String, int>{};
    // The spelling AO3 used most often wins, so the list reads like the site.
    final Map<String, Map<String, int>> spellings =
        <String, Map<String, int>>{};
    for (final Work work in group) {
      final Set<String> seen = <String>{};
      for (final Tag tag in work.tags) {
        if (tag.kind == TagKind.relationship ||
            tag.kind == TagKind.character ||
            tag.kind == TagKind.freeform) {
          final String key = lowerTag(tag.name);
          if (blocked.contains(key) || !seen.add(key)) {
            continue;
          }
          counts.update(key, (int n) => n + 1, ifAbsent: () => 1);
          spellings
              .putIfAbsent(key, () => <String, int>{})
              .update(tag.name, (int n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    final List<TagCount> tags = <TagCount>[
      for (final MapEntry<String, int> entry in counts.entries)
        if (entry.value >= minTags)
          TagCount(_bestSpelling(spellings[entry.key]), entry.value),
    ]..sort((TagCount a, TagCount b) {
        final int byCount = b.works.compareTo(a.works);
        return byCount != 0 ? byCount : a.name.compareTo(b.name);
      });
    stats.add(FandomStat(
      fandom: fandom,
      works: group.length,
      tags: tags.take(topTags).toList(),
    ));
  });
  stats.sort((FandomStat a, FandomStat b) {
    final int byCount = b.works.compareTo(a.works);
    return byCount != 0 ? byCount : a.fandom.compareTo(b.fandom);
  });
  return stats;
}

String _bestSpelling(Map<String, int>? spellings) {
  if (spellings == null || spellings.isEmpty) {
    return '';
  }
  final List<MapEntry<String, int>> entries = spellings.entries.toList()
    ..sort((MapEntry<String, int> a, MapEntry<String, int> b) {
      final int byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  return entries.first.key;
}

/// Case and spacing do not matter when two tag names are compared.
String lowerTag(String name) {
  return name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}
