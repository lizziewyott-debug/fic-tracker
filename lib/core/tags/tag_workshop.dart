/// Stage 3 tag tools: rename and merge plans, cleanup suggestions, tag use
/// counts, and saved tag presets.
///
/// Everything in this file is pure: no database, no network, no Flutter. It
/// only works out what would change, so a preview and a real change always use
/// the same rules. Nothing here ever deletes a bookmark.
library;

import '../models/tag.dart';
import '../models/work.dart';

/// The key used to compare two bookmark tag names. Capital letters and extra
/// spaces do not matter.
String tagWorkshopKey(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Cleans a tag name typed by me: no extra spaces at the ends or in the middle.
String cleanTagName(String name) => name.trim().replaceAll(RegExp(r'\s+'), ' ');

/// The names of a work's bookmark tags.
List<String> bookmarkTagNames(Work work) => <String>[
      for (final Tag tag in work.bookmarkTags) tag.name,
    ];

/// One fic that a tag change will touch, with its tags before and after.
class TagChangeRow {
  const TagChangeRow({
    required this.work,
    required this.before,
    required this.after,
  });

  final Work work;
  final List<String> before;
  final List<String> after;

  String get title => work.title;
  String get beforeText => before.isEmpty ? '' : before.join(', ');
  String get afterText => after.isEmpty ? '' : after.join(', ');
}

/// True when two tag lists hold exactly the same names, after trimming and
/// collapsing extra spaces. Capital letters and punctuation count, because a
/// cleanup merge may change only the spelling of a tag.
bool sameTagWorkshopList(List<String> a, List<String> b) {
  if (a.length != b.length) {
    return false;
  }
  for (int i = 0; i < a.length; i++) {
    if (cleanTagName(a[i]) != cleanTagName(b[i])) {
      return false;
    }
  }
  return true;
}

/// Replaces every name in [sources] with [target] on one tag list.
///
/// Other tags keep their order. A duplicate is dropped, so a fic never gets
/// the same tag twice. Nothing else on the work changes.
List<String> replaceTagsInList(
  List<String> before,
  Set<String> sources,
  String target,
) {
  final String cleanTarget = cleanTagName(target);
  if (cleanTarget.isEmpty) {
    return List<String>.of(before);
  }
  final Set<String> sourceKeys = <String>{
    for (final String name in sources) tagWorkshopKey(name),
  };
  final String targetKey = tagWorkshopKey(cleanTarget);
  if (sourceKeys.isEmpty) {
    return List<String>.of(before);
  }
  final List<String> after = <String>[];
  final Set<String> seen = <String>{};
  bool putTarget = false;
  for (final String raw in before) {
    final String name = cleanTagName(raw);
    if (name.isEmpty) {
      continue;
    }
    final String key = tagWorkshopKey(name);
    if (sourceKeys.contains(key)) {
      if (!putTarget) {
        if (!seen.contains(targetKey)) {
          after.add(cleanTarget);
          seen.add(targetKey);
        }
        putTarget = true;
      }
      continue;
    }
    if (key == targetKey) {
      if (seen.add(targetKey)) {
        after.add(name);
        putTarget = true;
      }
      continue;
    }
    if (seen.add(key)) {
      after.add(name);
    }
  }
  return after;
}

/// Adds [tags] to one tag list, keeping the existing order and skipping names
/// that are already there.
List<String> addTagsToList(List<String> before, List<String> tags) {
  final List<String> after = <String>[];
  final Set<String> seen = <String>{};
  for (final String raw in before) {
    final String name = cleanTagName(raw);
    if (name.isNotEmpty && seen.add(tagWorkshopKey(name))) {
      after.add(name);
    }
  }
  for (final String raw in tags) {
    final String name = cleanTagName(raw);
    if (name.isNotEmpty && seen.add(tagWorkshopKey(name))) {
      after.add(name);
    }
  }
  return after;
}

/// Every fic with a bookmark tag in [sources], and how its tags will look
/// after the change. Fics that do not have any of the tags are left out.
List<TagChangeRow> buildTagReplacePlan(
  List<Work> works,
  Set<String> sources,
  String target,
) {
  final String cleanTarget = cleanTagName(target);
  final Set<String> sourceKeys = <String>{
    for (final String name in sources) tagWorkshopKey(name),
  };
  if (cleanTarget.isEmpty || sourceKeys.isEmpty) {
    return <TagChangeRow>[];
  }
  final List<TagChangeRow> rows = <TagChangeRow>[];
  final List<Work> sorted = List<Work>.of(works)
    ..sort((Work a, Work b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  for (final Work work in sorted) {
    final List<String> before = bookmarkTagNames(work);
    if (!before
        .any((String name) => sourceKeys.contains(tagWorkshopKey(name)))) {
      continue;
    }
    final List<String> after =
        replaceTagsInList(before, sourceKeys, cleanTarget);
    if (sameTagWorkshopList(before, after)) {
      continue;
    }
    rows.add(TagChangeRow(
      work: work,
      before: List<String>.unmodifiable(before),
      after: List<String>.unmodifiable(after),
    ));
  }
  return rows;
}

/// Every fic that will get one or more new tags from a preset.
List<TagChangeRow> buildTagAddPlan(
  List<Work> works,
  List<String> tags,
) {
  final List<String> clean = <String>[];
  final Set<String> seen = <String>{};
  for (final String raw in tags) {
    final String name = cleanTagName(raw);
    if (name.isNotEmpty && seen.add(tagWorkshopKey(name))) {
      clean.add(name);
    }
  }
  if (clean.isEmpty) {
    return <TagChangeRow>[];
  }
  final List<TagChangeRow> rows = <TagChangeRow>[];
  final List<Work> sorted = List<Work>.of(works)
    ..sort((Work a, Work b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  for (final Work work in sorted) {
    final List<String> before = bookmarkTagNames(work);
    final List<String> after = addTagsToList(before, clean);
    if (sameTagWorkshopList(before, after)) {
      continue;
    }
    rows.add(TagChangeRow(
      work: work,
      before: List<String>.unmodifiable(before),
      after: List<String>.unmodifiable(after),
    ));
  }
  return rows;
}

/// How often one bookmark tag is used.
class TagUsage {
  const TagUsage(this.name, this.count);

  final String name;
  final int count;
}

/// Counts every bookmark tag across [works]. A fic counts at most once for a
/// tag, even if its list has the same name twice with different capital
/// letters. Names in [extraNames] that no fic uses are kept with a count of 0,
/// so they show under "Never used".
List<TagUsage> collectTagUsage(
  List<Work> works, {
  Iterable<String> extraNames = const <String>[],
}) {
  final Map<String, Map<String, int>> spellings = <String, Map<String, int>>{};
  final Map<String, String> extraShown = <String, String>{};
  for (final Work work in works) {
    final Set<String> seen = <String>{};
    for (final Tag tag in work.bookmarkTags) {
      final String name = cleanTagName(tag.name);
      if (name.isEmpty) {
        continue;
      }
      final String key = tagWorkshopKey(name);
      if (!seen.add(key)) {
        continue;
      }
      final Map<String, int> names =
          spellings.putIfAbsent(key, () => <String, int>{});
      names[name] = (names[name] ?? 0) + 1;
    }
  }
  for (final String raw in extraNames) {
    final String name = cleanTagName(raw);
    if (name.isEmpty) {
      continue;
    }
    final String key = tagWorkshopKey(name);
    extraShown.putIfAbsent(key, () => name);
    spellings.putIfAbsent(key, () => <String, int>{});
  }
  final List<TagUsage> usage = <TagUsage>[];
  for (final MapEntry<String, Map<String, int>> entry in spellings.entries) {
    if (entry.value.isEmpty) {
      final String name = extraShown[entry.key] ?? cleanTagName(entry.key);
      usage.add(TagUsage(name, 0));
      continue;
    }
    String shown = '';
    int best = -1;
    int total = 0;
    for (final MapEntry<String, int> spelling in entry.value.entries) {
      total += spelling.value;
    }
    for (final MapEntry<String, int> spelling in entry.value.entries) {
      if (spelling.value > best ||
          (spelling.value == best && spelling.key.compareTo(shown) < 0)) {
        best = spelling.value;
        shown = spelling.key;
      }
    }
    usage.add(TagUsage(shown, total));
  }
  usage.sort((TagUsage a, TagUsage b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return usage;
}

/// Counts every exact spelling of a bookmark tag separately. This is used by
/// tag cleanup, so "Comfort Read" and "comfort read" show as two names that
/// may be merged. Names in [extraNames] are kept with a count of 0.
List<TagUsage> collectTagUsageSpellings(
  List<Work> works, {
  Iterable<String> extraNames = const <String>[],
}) {
  final Map<String, int> counts = <String, int>{};
  for (final Work work in works) {
    final Set<String> seen = <String>{};
    for (final Tag tag in work.bookmarkTags) {
      final String name = cleanTagName(tag.name);
      if (name.isNotEmpty && seen.add(name)) {
        counts[name] = (counts[name] ?? 0) + 1;
      }
    }
  }
  for (final String raw in extraNames) {
    final String name = cleanTagName(raw);
    if (name.isNotEmpty) {
      counts.putIfAbsent(name, () => 0);
    }
  }
  final List<TagUsage> usage = <TagUsage>[
    for (final MapEntry<String, int> entry in counts.entries)
      TagUsage(entry.key, entry.value),
  ];
  usage.sort((TagUsage a, TagUsage b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return usage;
}

/// The order of a tag usage list.
enum TagUsageSort {
  countHigh('Most used first'),
  countLow('Least used first'),
  nameAZ('Name A to Z'),
  nameZA('Name Z to A');

  const TagUsageSort(this.labelKey);

  /// The English key is added by the screen; this holds a readable fallback.
  final String labelKey;
}

/// Returns a sorted copy of [usage].
List<TagUsage> sortTagUsage(List<TagUsage> usage, TagUsageSort sort) {
  final List<TagUsage> result = List<TagUsage>.of(usage);
  int byName(TagUsage a, TagUsage b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  switch (sort) {
    case TagUsageSort.countHigh:
      result.sort((TagUsage a, TagUsage b) {
        final int byCount = b.count.compareTo(a.count);
        return byCount != 0 ? byCount : byName(a, b);
      });
    case TagUsageSort.countLow:
      result.sort((TagUsage a, TagUsage b) {
        final int byCount = a.count.compareTo(b.count);
        return byCount != 0 ? byCount : byName(a, b);
      });
    case TagUsageSort.nameAZ:
      result.sort(byName);
    case TagUsageSort.nameZA:
      result.sort((TagUsage a, TagUsage b) => byName(b, a));
  }
  return result;
}

/// The form of a tag name used to spot cleanup candidates: small letters, no
/// punctuation, single spaces.
String tagCleanupKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Levenshtein distance between two short strings: the fewest single-letter
/// changes, additions or removals that turn one into the other.
int tagTypoDistance(String a, String b) {
  if (a == b) {
    return 0;
  }
  if (a.isEmpty) {
    return b.length;
  }
  if (b.isEmpty) {
    return a.length;
  }
  List<int> previous = List<int>.generate(b.length + 1, (int i) => i);
  List<int> current = List<int>.filled(b.length + 1, 0);
  for (int i = 1; i <= a.length; i++) {
    current[0] = i;
    for (int j = 1; j <= b.length; j++) {
      final int cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final int delete = previous[j] + 1;
      final int insert = current[j - 1] + 1;
      final int change = previous[j - 1] + cost;
      int best = delete < insert ? delete : insert;
      if (change < best) {
        best = change;
      }
      current[j] = best;
    }
    final List<int> swap = previous;
    previous = current;
    current = swap;
  }
  return previous[b.length];
}

/// One group of bookmark tags that look like the same tag written in different
/// ways.
class TagCleanupSuggestion {
  const TagCleanupSuggestion({
    required this.names,
    required this.counts,
    required this.suggestedTarget,
    required this.isTypo,
  });

  final List<String> names;
  final Map<String, int> counts;

  /// The spelling used by the most fics. I can pick another one before merging.
  final String suggestedTarget;

  /// True when the names differ by a small typo; false when they only differ by
  /// capital letters, spacing or punctuation.
  final bool isTypo;

  int get totalUses =>
      counts.values.fold<int>(0, (int sum, int value) => sum + value);
}

/// Finds groups of used tags that are probably the same tag.
///
/// Never changes anything. A group is only a suggestion; I choose the spelling
/// to keep and merge it myself.
List<TagCleanupSuggestion> findTagCleanupSuggestions(
  List<TagUsage> usage, {
  int limit = 50,
}) {
  final List<TagUsage> used =
      usage.where((TagUsage tag) => tag.count > 0).toList();
  final Map<String, int> counts = <String, int>{
    for (final TagUsage tag in used) tag.name: tag.count,
  };

  final Map<String, String> parent = <String, String>{};
  for (final TagUsage tag in used) {
    parent[tag.name] = tag.name;
  }
  String find(String name) {
    String root = name;
    while (parent[root] != root) {
      root = parent[root]!;
    }
    String current = name;
    while (parent[current] != root) {
      final String next = parent[current]!;
      parent[current] = root;
      current = next;
    }
    return root;
  }

  void join(String a, String b) {
    final String rootA = find(a);
    final String rootB = find(b);
    if (rootA != rootB) {
      parent[rootB] = rootA;
    }
  }

  final List<String> names = used.map((TagUsage tag) => tag.name).toList();
  final List<String> keys = <String>[
    for (final String name in names) tagCleanupKey(name),
  ];
  for (int i = 0; i < names.length; i++) {
    for (int j = i + 1; j < names.length; j++) {
      final String keyA = keys[i];
      final String keyB = keys[j];
      if (keyA.isEmpty || keyB.isEmpty) {
        continue;
      }
      if (keyA == keyB) {
        join(names[i], names[j]);
        continue;
      }
      final int lengthGap = (keyA.length - keyB.length).abs();
      if (lengthGap > 2) {
        continue;
      }
      final int shortest =
          keyA.length < keyB.length ? keyA.length : keyB.length;
      final int longest = keyA.length > keyB.length ? keyA.length : keyB.length;
      final int distance = tagTypoDistance(keyA, keyB);
      final bool smallTypo = (shortest >= 4 && distance <= 1) ||
          (shortest >= 8 && longest >= 8 && distance <= 2);
      if (smallTypo) {
        join(names[i], names[j]);
      }
    }
  }

  final Map<String, List<String>> groups = <String, List<String>>{};
  for (final String name in names) {
    groups.putIfAbsent(find(name), () => <String>[]).add(name);
  }
  final List<TagCleanupSuggestion> suggestions = <TagCleanupSuggestion>[];
  for (final List<String> group in groups.values) {
    if (group.length < 2) {
      continue;
    }
    final Set<String> cleaned = <String>{
      for (final String name in group) tagCleanupKey(name),
    };
    final bool typo = cleaned.length > 1;
    String target = group.first;
    for (final String name in group) {
      final int count = counts[name] ?? 0;
      final int targetCount = counts[target] ?? 0;
      if (count > targetCount ||
          (count == targetCount && name.length > target.length)) {
        target = name;
      }
    }
    group.sort((String a, String b) {
      final int byCount = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      return byCount != 0
          ? byCount
          : a.toLowerCase().compareTo(b.toLowerCase());
    });
    suggestions.add(TagCleanupSuggestion(
      names: List<String>.unmodifiable(group),
      counts: <String, int>{
        for (final String name in group) name: counts[name] ?? 0,
      },
      suggestedTarget: target,
      isTypo: typo,
    ));
  }
  suggestions.sort((TagCleanupSuggestion a, TagCleanupSuggestion b) {
    final int byUses = b.totalUses.compareTo(a.totalUses);
    if (byUses != 0) {
      return byUses;
    }
    return (a.names.isEmpty ? '' : a.names.first)
        .toLowerCase()
        .compareTo(b.names.isEmpty ? '' : b.names.first.toLowerCase());
  });
  if (suggestions.length > limit) {
    return suggestions.sublist(0, limit);
  }
  return suggestions;
}

/// A saved set of bookmark tags that can be applied together.
class TagPreset {
  const TagPreset({
    required this.id,
    required this.name,
    required this.tags,
  });

  final String id;
  final String name;
  final List<String> tags;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'tags': tags,
      };

  static TagPreset? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = '${value['id'] ?? ''}'.trim();
    final String name = cleanTagName('${value['name'] ?? ''}');
    if (id.isEmpty || name.isEmpty) {
      return null;
    }
    final Object? rawTags = value['tags'];
    final List<String> tags = <String>[];
    final Set<String> seen = <String>{};
    if (rawTags is List) {
      for (final Object? item in rawTags) {
        if (item is! String) {
          continue;
        }
        final String tag = cleanTagName(item);
        if (tag.isNotEmpty && seen.add(tagWorkshopKey(tag))) {
          tags.add(tag);
        }
      }
    }
    return TagPreset(
      id: id,
      name: name,
      tags: List<String>.unmodifiable(tags),
    );
  }
}
