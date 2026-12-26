/// The numbers behind Home's summary widgets, checked with made-up fics.
library;

import 'package:fic_tracker/core/home/home_insights.dart';
import 'package:fic_tracker/core/home/home_layout.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/core/tags/canonical_tag.dart';
import 'package:flutter_test/flutter_test.dart';

Tag _tag(String name, TagKind kind) => Tag(name: name, kind: kind);

Work _work({
  int id = 1,
  String title = 'A fic',
  ReadingStatus status = ReadingStatus.unread,
  WorkStatus workStatus = WorkStatus.unknown,
  int? rating,
  bool favorite = false,
  int? words,
  int? chapters,
  String? language,
  String? ratingText,
  List<Tag> tags = const <Tag>[],
  List<String> authors = const <String>['Tester'],
  DateTime? createdAt,
  DateTime? bookmarkedAt,
  DateTime? dateFinished,
  DateTime? lastUpdated,
  String? seriesName,
  int? seriesPosition,
  String? collections,
  bool hidden = false,
  bool deleted = false,
}) {
  return Work(
    id: id,
    title: title,
    readingStatus: status,
    workStatus: workStatus,
    personalRating: rating,
    isFavorite: favorite,
    wordCount: words,
    chaptersPosted: chapters,
    language: language,
    rating: ratingText,
    tags: tags,
    authors: <Author>[for (final String a in authors) Author(name: a)],
    createdAt: createdAt,
    bookmarkedAt: bookmarkedAt,
    dateFinished: dateFinished,
    updatedAt: dateFinished ?? lastUpdated,
    lastUpdated: lastUpdated,
    seriesName: seriesName,
    seriesPosition: seriesPosition,
    bookmarkCollections: collections,
    isHidden: hidden,
    isDeletedOnAo3: deleted,
  );
}

void main() {
  test('fandoms group synonyms, count read and unread, and mark new ones', () {
    final DateTime now = DateTime(2026, 6, 1);
    final List<Work> works = <Work>[
      _work(
        id: 1,
        status: ReadingStatus.read,
        rating: 4,
        words: 10000,
        tags: <Tag>[_tag('Slow Fandom', TagKind.fandom)],
        createdAt: now,
      ),
      _work(
        id: 2,
        status: ReadingStatus.unread,
        rating: 2,
        words: 5000,
        tags: <Tag>[_tag('slow fandom', TagKind.fandom)],
        createdAt: null,
      ),
      _work(
        id: 3,
        tags: <Tag>[_tag('Old Fandom', TagKind.fandom)],
        createdAt: DateTime(2024, 1, 1),
      ),
      _work(
        id: 4,
        tags: <Tag>[_tag('Blocked Fandom', TagKind.fandom)],
        hidden: true,
      ),
      _work(
        id: 5,
        tags: <Tag>[_tag('Gone Fandom', TagKind.fandom)],
        deleted: true,
      ),
    ];
    final List<FandomStat> stats = buildFandoms(
      works: works,
      rank: FandomRank.count,
      year: 2026,
    );
    expect(stats.length, 2);
    final FandomStat slow = stats
        .firstWhere((FandomStat s) => s.name.toLowerCase() == 'slow fandom');
    expect(slow.fics, 2);
    expect(slow.read, 1);
    expect(slow.unread, 1);
    expect(slow.wordsRead, 10000);
    expect(slow.ratedCount, 2);
    expect(slow.averageRating, 3);
    expect(slow.isNewThisYear, isTrue);
    expect(slow.readFraction, 0.5);
    expect(slow.tagNames.length, 2);
    final FandomStat old =
        stats.firstWhere((FandomStat s) => s.name == 'Old Fandom');
    expect(old.isNewThisYear, isFalse);
  });

  test('fandoms rank by count, words read or average rating', () {
    final List<Work> works = <Work>[
      _work(
          id: 1,
          status: ReadingStatus.read,
          words: 90000,
          rating: 3,
          tags: <Tag>[_tag('Long Fandom', TagKind.fandom)]),
      _work(
          id: 2,
          status: ReadingStatus.read,
          words: 80000,
          rating: 3,
          tags: <Tag>[_tag('Long Fandom', TagKind.fandom)]),
      _work(
          id: 3, rating: 5, tags: <Tag>[_tag('Loved Fandom', TagKind.fandom)]),
      _work(
          id: 4, rating: 5, tags: <Tag>[_tag('Loved Fandom', TagKind.fandom)]),
      _work(id: 5, tags: <Tag>[_tag('Loved Fandom', TagKind.fandom)]),
      _work(id: 6, tags: <Tag>[_tag('Loved Fandom', TagKind.fandom)]),
    ];
    expect(buildFandoms(works: works, rank: FandomRank.count).first.name,
        'Loved Fandom');
    expect(buildFandoms(works: works, rank: FandomRank.wordsRead).first.name,
        'Long Fandom');
    expect(
        buildFandoms(works: works, rank: FandomRank.averageRating).first.name,
        'Loved Fandom');
  });

  test('fandoms use canonical names, tag groups and blocked tags', () {
    final DateTime readAt = DateTime(2026, 1, 1);
    final List<Work> works = <Work>[
      _work(id: 1, tags: <Tag>[_tag('Canon', TagKind.fandom)]),
      _work(id: 2, tags: <Tag>[_tag('Canonical Name', TagKind.fandom)]),
      _work(id: 3, tags: <Tag>[_tag('Blocked', TagKind.fandom)]),
    ];
    final List<FandomStat> stats = buildFandoms(
      works: works,
      rank: FandomRank.count,
      canonical: <String, CanonicalTag>{
        'canon': CanonicalTag(
          name: 'Canon',
          mainTag: 'Canonical Name',
          synonyms: <String>['Canon'],
          readAt: readAt,
        ),
      },
      blockedTags: const <String>{'Blocked'},
    );
    expect(stats.length, 1);
    expect(stats.single.name, 'Canonical Name');
    expect(stats.single.fics, 2);
  });

  test('spoiler control hides fandom tags on fics I have not started', () {
    final List<Work> works = <Work>[
      _work(
          id: 1,
          status: ReadingStatus.unread,
          tags: <Tag>[_tag('Secret Fandom', TagKind.fandom)]),
      _work(
          id: 2,
          status: ReadingStatus.read,
          tags: <Tag>[_tag('Open Fandom', TagKind.fandom)]),
    ];
    final List<FandomStat> hidden =
        buildFandoms(works: works, rank: FandomRank.count, spoilersOn: true);
    expect(hidden.map((FandomStat s) => s.name), <String>['Open Fandom']);
  });

  test('authors rank by fics, favorites, rating and mark new works', () {
    final DateTime now = DateTime(2026, 3, 1);
    final List<Work> works = <Work>[
      _work(
          id: 1,
          authors: <String>['Ann'],
          rating: 5,
          favorite: true,
          createdAt: now),
      _work(
          id: 2,
          authors: <String>['Ann'],
          status: ReadingStatus.read,
          createdAt: DateTime(2024, 1, 1)),
      _work(
          id: 3,
          authors: <String>['Bob'],
          rating: 2,
          createdAt: DateTime(2024, 1, 1)),
      _work(id: 4, authors: <String>['Ann'], hidden: true),
    ];
    final List<AuthorStat> authors = buildAuthors(works: works, year: 2026);
    expect(authors.first.name, 'Ann');
    expect(authors.first.ficCount, 2);
    expect(authors.first.favourites, 1);
    expect(authors.first.ratedCount, 1);
    expect(authors.first.averageRating, 5);
    expect(authors.first.newWorks, 1);
    expect(authors[1].name, 'Bob');
    expect(authors[1].newWorks, 0);
    final List<AuthorStat> blocked = buildAuthors(
      works: works,
      blockedAuthors: const <String>{'ann'},
      year: 2026,
    );
    expect(blocked.map((AuthorStat a) => a.name), <String>['Bob']);
  });

  test('content mix counts ratings and categories, and hides spoilers', () {
    final List<Work> works = <Work>[
      _work(id: 1, ratingText: 'Teen And Up Audiences', tags: <Tag>[
        _tag('F/M', TagKind.category),
      ]),
      _work(id: 2, ratingText: 'Teen And Up Audiences', tags: <Tag>[
        _tag('M/M', TagKind.category),
        _tag('F/M', TagKind.category),
      ]),
      _work(
          id: 3,
          status: ReadingStatus.read,
          ratingText: 'Explicit',
          tags: <Tag>[
            _tag('M/M', TagKind.category),
          ]),
      _work(id: 4, ratingText: 'General Audiences'),
      _work(
          id: 5,
          status: ReadingStatus.unread,
          ratingText: 'Explicit',
          tags: <Tag>[_tag('Gen', TagKind.category)]),
    ];
    final ContentMix mix = buildContentMix(works);
    expect(
        mix.ratings
            .firstWhere((NameCount c) => c.name == 'Teen And Up Audiences')
            .count,
        2);
    expect(mix.ratings.first.count, greaterThanOrEqualTo(2));
    expect(
        mix.categories.firstWhere((NameCount c) => c.name == 'M/M').count, 2);
    expect(
        mix.categories.firstWhere((NameCount c) => c.name == 'F/M').count, 2);
    expect(mix.withoutCategory, 1);
    final ContentMix noSpoilers = buildContentMix(works, spoilersOn: true);
    expect(
        noSpoilers.categories.any((NameCount c) => c.name == 'Gen'), isFalse);
    expect(
        noSpoilers.ratings
            .firstWhere((NameCount c) => c.name == 'Explicit')
            .count,
        1);
  });

  test('length bands, average, longest read, over 100k and languages', () {
    final List<Work> works = <Work>[
      _work(
          id: 1,
          words: 2000,
          status: ReadingStatus.read,
          language: 'English',
          title: 'Short one'),
      _work(
          id: 2, words: 12000, status: ReadingStatus.read, language: 'English'),
      _work(id: 3, words: 50000, language: 'Français'),
      _work(
          id: 4,
          words: 150000,
          status: ReadingStatus.read,
          language: 'English',
          title: 'Epic one'),
      _work(id: 5, words: null, language: 'Deutsch'),
    ];
    final LengthSummary summary = buildLengthSummary(works);
    expect(summary.short, 1);
    expect(summary.medium, 1);
    expect(summary.long, 1);
    expect(summary.epic, 1);
    expect(summary.over100k, 1);
    expect(summary.withWordCount, 4);
    expect(summary.averageLength, (214000 / 4).round());
    expect(summary.longestRead?.title, 'Epic one');
    expect(summary.languages.first.name, 'English');
    expect(summary.languages.first.count, 3);
  });

  test('taste snapshot hides itself with too little data', () {
    final List<Work> works = <Work>[
      _work(
          id: 1,
          rating: 5,
          status: ReadingStatus.read,
          dateFinished: DateTime(2026, 2, 1),
          tags: <Tag>[
            _tag('A/F', TagKind.fandom),
            _tag('Harry/Draco', TagKind.relationship),
          ],
          authors: <String>[
            'Ann'
          ]),
      _work(
          id: 2,
          rating: 3,
          status: ReadingStatus.dropped,
          tags: <Tag>[_tag('A/F', TagKind.fandom)]),
    ];
    final TasteSnapshot tiny = buildTasteSnapshot(works, year: 2026);
    expect(tiny.isEnough, isFalse);

    final List<Work> more = <Work>[
      ...works,
      _work(
          id: 3,
          rating: 4,
          status: ReadingStatus.read,
          dateFinished: DateTime(2026, 4, 1),
          tags: <Tag>[
            _tag('A/F', TagKind.fandom),
            _tag('Draco/Harry', TagKind.relationship),
          ],
          authors: <String>[
            'Ann'
          ]),
    ];
    final TasteSnapshot taste = buildTasteSnapshot(more, year: 2026);
    expect(taste.isEnough, isTrue);
    expect(taste.topFandoms.single.name, 'A/F');
    expect(taste.topFandoms.single.count, 2);
    expect(taste.topShips.single.count, 2);
    expect(taste.topAuthors.single.name, 'Ann');
    expect(taste.topAuthors.single.count, 2);
    expect(taste.averageRating, 4);
    expect(taste.ratedCount, 3);
    expect(taste.finishRate, closeTo(2 / 3, 0.001));
    expect(taste.decidedCount, 3);
  });

  test('this week counts Monday to Sunday, words, chapters and time', () {
    // Wednesday 17 June 2026.
    final DateTime now = DateTime(2026, 6, 17, 12);
    final List<Work> works = <Work>[
      _work(
          id: 1,
          status: ReadingStatus.read,
          words: 2000,
          chapters: 3,
          dateFinished: DateTime(2026, 6, 15)), // Monday
      _work(
          id: 2,
          status: ReadingStatus.read,
          words: 3000,
          chapters: 2,
          dateFinished: DateTime(2026, 6, 17)), // Wednesday
      _work(
          id: 3,
          status: ReadingStatus.read,
          words: 9000,
          chapters: 9,
          dateFinished: DateTime(2026, 6, 14)), // last Sunday
      _work(
          id: 4,
          status: ReadingStatus.read,
          words: 9000,
          chapters: 9,
          dateFinished: DateTime(2026, 6, 22)), // next Monday
    ];
    final WeekSummary week = buildWeekSummary(works, now: now);
    expect(week.weekStart, DateTime(2026, 6, 15));
    expect(week.wordsRead, 5000);
    expect(week.chaptersRead, 5);
    expect(week.finished, 2);
    expect(week.readingMinutes, 25);
    expect(week.readingMinutesEstimated, isTrue);
    final WeekSummary empty = buildWeekSummary(const <Work>[], now: now);
    expect(empty.wordsRead, 0);
    expect(empty.readingMinutesEstimated, isFalse);
  });

  test('collections and challenges show read progress, once per fic', () {
    final List<Work> works = <Work>[
      _work(
          id: 1,
          status: ReadingStatus.read,
          collections: 'Slowtober 2026, Big Bang Challenge'),
      _work(
          id: 2,
          status: ReadingStatus.unread,
          collections: 'slowtober 2026, Big Bang Challenge'),
      _work(
          id: 3,
          status: ReadingStatus.read,
          hidden: true,
          collections: 'Hidden Collection'),
    ];
    final List<CollectionProgress> list = buildCollections(works);
    expect(list.length, 2);
    final CollectionProgress bang =
        list.firstWhere((CollectionProgress c) => c.isChallenge);
    expect(bang.name, 'Big Bang Challenge');
    expect(bang.total, 2);
    expect(bang.read, 1);
    expect(bang.fraction, 0.5);
    final CollectionProgress slow =
        list.firstWhere((CollectionProgress c) => !c.isChallenge);
    expect(slow.total, 2);
  });

  test('series in progress shows the next fic to read', () {
    final Work read = _work(
        id: 1,
        title: 'One',
        status: ReadingStatus.read,
        seriesName: 'My Series',
        seriesPosition: 1);
    final Work next = _work(
        id: 2,
        title: 'Two',
        status: ReadingStatus.unread,
        seriesName: 'My Series',
        seriesPosition: 2);
    final Work untried = _work(
        id: 3,
        title: 'Zero',
        status: ReadingStatus.unread,
        seriesName: 'Untouched',
        seriesPosition: 1);
    final List<SeriesProgress> progress = buildSeriesProgress(<SeriesGroup>[
      SeriesGroup(
          name: 'My Series', works: <Work>[read, next], missing: const <int>[]),
      SeriesGroup(
          name: 'Untouched', works: <Work>[untried], missing: const <int>[]),
    ]);
    expect(progress.length, 1);
    expect(progress.single.name, 'My Series');
    expect(progress.single.read, 1);
    expect(progress.single.total, 2);
    expect(progress.single.next?.title, 'Two');
  });
}
