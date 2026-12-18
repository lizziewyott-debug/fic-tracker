/// One page for a fandom or a ship: my fics, the authors I keep coming back to,
/// the numbers, my reading progress, my own notes, and a link to AO3.
///
/// A ship page uses the same rules as a filter: "A/B" and "B/A" are the same
/// pairing, and "/" and "&" never mix. A fandom page asks for one fandom tag.
/// Nothing here is sent anywhere, and no tag is changed.
library;

import '../models/author.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../tags/tag_rules.dart';

/// One author on a tag page, with how many fics of mine they wrote here.
class AuthorShare {
  const AuthorShare({
    required this.name,
    required this.fics,
    required this.favourites,
    this.ao3Url,
  });

  final String name;
  final int fics;

  /// How many of these fics I marked as a favourite.
  final int favourites;

  final String? ao3Url;
}

/// One of my own notes on a fic on this page.
class TagPageNote {
  const TagPageNote({
    required this.workId,
    required this.title,
    required this.text,
    required this.isReview,
  });

  final int workId;
  final String title;
  final String text;

  /// True for my review, false for my note on the fic.
  final bool isReview;
}

/// Everything a fandom or ship page shows, read from the library.
class TagPageData {
  const TagPageData({
    required this.name,
    required this.isShip,
    required this.works,
    required this.authors,
    required this.notes,
    required this.words,
    required this.favourites,
    required this.read,
    required this.reading,
    required this.unread,
    required this.topTags,
    required this.ao3Url,
  });

  final String name;

  /// True for a relationship tag, false for a fandom.
  final bool isShip;

  /// The fics here, in reading order: reading first, then the rest.
  final List<Work> works;

  /// Authors with the most favourite fics here, then the most fics.
  final List<AuthorShare> authors;

  /// My notes and reviews for these fics, newest first. Private, on device.
  final List<TagPageNote> notes;

  final int words;
  final int favourites;
  final int read;
  final int reading;
  final int unread;

  /// The other tags these fics share most often, without the page's own tag.
  final List<TagCount> topTags;

  /// AO3's own page for this tag.
  final String ao3Url;

  int get total => works.length;

  /// The share of this page's fics I have finished, from 0 to 1.
  double get readShare => total == 0 ? 0 : read / total;

  static const String ao3Base = 'https://archiveofourown.org';

  /// The AO3 address for a tag page. Spaces become %20, and a slash in a ship
  /// stays inside the name, as AO3 writes it.
  static String urlFor(String name) =>
      '$ao3Base/tags/${Uri.encodeComponent(name.trim())}/works';

  /// Reads one page from my library.
  ///
  /// [reviews] is my review text by work id, so a page can show my own words.
  static TagPageData of(
    List<Work> all, {
    required String name,
    required bool isShip,
    Map<int, String> reviews = const <int, String>{},
    Map<String, String> tagMerges = const <String, String>{},
  }) {
    final String clean = name.trim();
    final List<Work> works = <Work>[
      for (final Work work in all)
        if (_hasTag(work, clean, isShip, tagMerges)) work,
    ];
    works.sort(_readingOrder);

    int words = 0;
    int favourites = 0;
    int read = 0;
    int reading = 0;
    int unread = 0;
    for (final Work work in works) {
      words += work.wordCount ?? 0;
      if (work.isFavorite) {
        favourites++;
      }
      switch (work.readingStatus) {
        case ReadingStatus.read:
        case ReadingStatus.rereading:
          read++;
        case ReadingStatus.reading:
          reading++;
        case ReadingStatus.unread:
        case ReadingStatus.toBeRead:
        case ReadingStatus.onHold:
        case ReadingStatus.dropped:
        case ReadingStatus.pending:
          unread++;
      }
    }

    // Authors: the ones I favourited most, then the ones with most fics here.
    final Map<String, AuthorShare> byAuthor = <String, AuthorShare>{};
    for (final Work work in works) {
      for (final Author author in work.authors) {
        final String authorName = author.name.trim();
        if (authorName.isEmpty) {
          continue;
        }
        final String key = authorName.toLowerCase();
        final AuthorShare? old = byAuthor[key];
        byAuthor[key] = AuthorShare(
          name: old?.name ?? authorName,
          fics: (old?.fics ?? 0) + 1,
          favourites: (old?.favourites ?? 0) + (work.isFavorite ? 1 : 0),
          ao3Url: old?.ao3Url ?? author.ao3Url,
        );
      }
    }
    final List<AuthorShare> authors = byAuthor.values.toList()
      ..sort((AuthorShare a, AuthorShare b) {
        final int byFavourites = b.favourites.compareTo(a.favourites);
        if (byFavourites != 0) {
          return byFavourites;
        }
        final int byFics = b.fics.compareTo(a.fics);
        if (byFics != 0) {
          return byFics;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    // My notes and reviews on these fics, newest first.
    final List<TagPageNote> notes = <TagPageNote>[];
    for (final Work work in works) {
      final int? id = work.id;
      if (id == null) {
        continue;
      }
      final String note = (work.notes ?? '').trim();
      if (note.isNotEmpty) {
        notes.add(TagPageNote(
          workId: id,
          title: work.title,
          text: note,
          isReview: false,
        ));
      }
      final String review = (reviews[id] ?? '').trim();
      if (review.isNotEmpty) {
        notes.add(TagPageNote(
          workId: id,
          title: work.title,
          text: review,
          isReview: true,
        ));
      }
    }

    // The tags these fics share most, without this page's own tag.
    final Map<String, int> tagCounts = <String, int>{};
    final Map<String, String> spellings = <String, String>{};
    for (final Work work in works) {
      final Set<String> seen = <String>{};
      for (final Tag tag in work.tags) {
        final String tagName = tag.name.trim();
        if (tagName.isEmpty || _isSameTag(tagName, clean, isShip)) {
          continue;
        }
        final String key = TagRules.comparisonKey(tagName);
        if (!seen.add(key)) {
          continue;
        }
        tagCounts[key] = (tagCounts[key] ?? 0) + 1;
        spellings.putIfAbsent(key, () => tagName);
      }
    }
    final List<TagCount> topTags = <TagCount>[
      for (final MapEntry<String, int> entry in tagCounts.entries)
        TagCount(spellings[entry.key] ?? entry.key, entry.value),
    ]..sort((TagCount a, TagCount b) {
        final int byCount = b.count.compareTo(a.count);
        if (byCount != 0) {
          return byCount;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    return TagPageData(
      name: clean,
      isShip: isShip,
      works: works,
      authors: authors.take(12).toList(),
      notes: notes,
      words: words,
      favourites: favourites,
      read: read,
      reading: reading,
      unread: unread,
      topTags: topTags.take(10).toList(),
      ao3Url: urlFor(clean),
    );
  }

  /// True when [work] carries the tag this page is about.
  static bool _hasTag(
    Work work,
    String name,
    bool isShip,
    Map<String, String> merges,
  ) {
    // A name I merged into another in a tag group counts as the page's tag.
    final String root = _rootOf(TagRules.comparisonKey(name), merges);
    for (final Tag tag in work.tags) {
      final String tagName = tag.name;
      if (isShip) {
        if (TagRules.hasSlash(tagName) || TagRules.hasAmpersand(tagName)) {
          if (TagRules.pairKey(tagName) == TagRules.pairKey(name) &&
              TagRules.hasAmpersand(tagName) == TagRules.hasAmpersand(name)) {
            return true;
          }
        }
      } else if (TagRules.comparisonKey(tagName) ==
          TagRules.comparisonKey(name)) {
        return true;
      }
      if (merges.isNotEmpty &&
          _rootOf(TagRules.comparisonKey(tagName), merges) == root) {
        return true;
      }
    }
    return false;
  }

  static bool _isSameTag(String tagName, String pageName, bool isShip) {
    if (isShip) {
      return (TagRules.hasSlash(tagName) || TagRules.hasAmpersand(tagName)) &&
          TagRules.pairKey(tagName) == TagRules.pairKey(pageName);
    }
    return TagRules.comparisonKey(tagName) == TagRules.comparisonKey(pageName);
  }

  static String _rootOf(String key, Map<String, String> merges) {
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

  /// Reading first, then what waits, then titles.
  static int _readingOrder(Work a, Work b) {
    final int byStatus =
        _rank(a.readingStatus).compareTo(_rank(b.readingStatus));
    if (byStatus != 0) {
      return byStatus;
    }
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  static int _rank(ReadingStatus status) {
    switch (status) {
      case ReadingStatus.reading:
        return 0;
      case ReadingStatus.rereading:
        return 1;
      case ReadingStatus.toBeRead:
        return 2;
      case ReadingStatus.onHold:
        return 3;
      case ReadingStatus.unread:
        return 4;
      case ReadingStatus.dropped:
        return 5;
      case ReadingStatus.read:
        return 6;
      case ReadingStatus.pending:
        return 7;
    }
  }
}
