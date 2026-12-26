/// Curated tags: ignore list, synonyms, groups, blocking, ranking and choices.
library;

import 'package:fic_tracker/core/home/tag_curation.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/tags/canonical_tag.dart';
import 'package:fic_tracker/core/tags/tag_group_store.dart';
import 'package:flutter_test/flutter_test.dart';

Work _work({
  int id = 1,
  String title = 'A fic',
  ReadingStatus status = ReadingStatus.unread,
  int? rating,
  bool favorite = false,
  int? words,
  List<Tag> tags = const <Tag>[],
  DateTime? dateStarted,
  DateTime? dateFinished,
  DateTime? updatedAt,
  bool hidden = false,
  bool deleted = false,
}) {
  return Work(
    id: id,
    title: title,
    readingStatus: status,
    personalRating: rating,
    isFavorite: favorite,
    wordCount: words,
    tags: tags,
    dateStarted: dateStarted,
    dateFinished: dateFinished,
    updatedAt: updatedAt,
    createdAt: updatedAt,
    isHidden: hidden,
    isDeletedOnAo3: deleted,
    authors: const <Author>[Author(name: 'Tester')],
  );
}

Tag _tag(String name, [TagKind kind = TagKind.freeform]) =>
    Tag(name: name, kind: kind);

void main() {
  final DateTime thisYear = DateTime(2026, 6, 1);
  final DateTime lastYear = DateTime(2025, 2, 1);

  test('noisy and administrative tags are ignored by default', () {
    final List<Work> works = <Work>[
      _work(
        id: 1,
        status: ReadingStatus.read,
        rating: 5,
        tags: <Tag>[
          _tag('Slow Burn'),
          _tag('Additional Tags to Be Added'),
          _tag('Explicit', TagKind.rating),
          _tag('No Archive Warnings Apply', TagKind.warning),
          _tag('F/M', TagKind.category),
          _tag('Harry/Draco', TagKind.relationship),
          _tag('Hermione', TagKind.character),
          _tag('Some Fandom', TagKind.fandom),
          _tag('My Tag', TagKind.bookmark),
        ],
      ),
      _work(id: 2, status: ReadingStatus.read, tags: <Tag>[_tag('Slow Burn')]),
    ];
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(minFics: 1),
    );
    expect(tags.map((CuratedTag t) => t.name), <String>['Slow Burn']);
    expect(const HomeTagCuration().ignored, kDefaultIgnoredTags);
    expect(const HomeTagCuration().usesDefaultIgnoreList, isTrue);
    // Fandoms, ships and characters have their own widgets.
    final List<CuratedTag> ships = buildCuratedTags(
      works: works,
      kind: TagKind.relationship,
      curation: const HomeTagCuration(minFics: 1),
    );
    expect(ships.single.name, 'Harry/Draco');
    final List<CuratedTag> chars = buildCuratedTags(
      works: works,
      kind: TagKind.character,
      curation: const HomeTagCuration(minFics: 1),
    );
    expect(chars.single.name, 'Hermione');
  });

  test('the ignore list can be changed and reset', () {
    final List<Work> works = <Work>[
      _work(id: 1, tags: <Tag>[_tag('Slow Burn'), _tag('Noisy Tag')]),
      _work(id: 2, tags: <Tag>[_tag('Slow Burn'), _tag('Noisy Tag')]),
    ];
    HomeTagCuration curation = const HomeTagCuration()
        .withIgnored(<String>['noisy tag', '  Noisy Tag ']);
    expect(curation.ignored, <String>['noisy tag']);
    List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: curation,
    );
    expect(tags.map((CuratedTag t) => t.name), <String>['Slow Burn']);

    // An empty list means I removed them all on purpose.
    curation = curation.withIgnored(const <String>[]);
    expect(curation.ignored, isEmpty);
    expect(curation.usesDefaultIgnoreList, isFalse);
    tags = buildCuratedTags(
        works: works, kind: TagKind.freeform, curation: curation);
    expect(tags.map((CuratedTag t) => t.name).toSet(),
        <String>{'Slow Burn', 'Noisy Tag'});

    expect(curation.useDefaultIgnored().ignored, kDefaultIgnoredTags);
    expect(curation.useDefaultIgnored().usesDefaultIgnoreList, isTrue);
  });

  test('canonical synonyms count together and show AO3 main name', () {
    final DateTime readAt = DateTime(2026, 1, 1);
    final Map<String, CanonicalTag> canonical = <String, CanonicalTag>{
      'slow burn': CanonicalTag(
        name: 'Slow Burn',
        mainTag: 'Slow Burn',
        synonyms: <String>['Slowburn'],
        readAt: readAt,
      ),
    };
    final List<Work> works = <Work>[
      _work(
          id: 1,
          status: ReadingStatus.read,
          rating: 5,
          tags: <Tag>[_tag('Slow Burn')]),
      _work(
          id: 2,
          status: ReadingStatus.read,
          rating: 4,
          tags: <Tag>[_tag('Slowburn')]),
      _work(id: 3, status: ReadingStatus.read, tags: <Tag>[_tag('slow burn')]),
    ];
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(),
      canonical: canonical,
    );
    expect(tags.length, 1);
    expect(tags.single.name, 'Slow Burn');
    expect(tags.single.ficCount, 3);
    expect(tags.single.ratedCount, 2);
    expect(tags.single.averageRating, closeTo(4.5, 0.001));
    expect(tags.single.filterNames,
        containsAll(<String>['Slow Burn', 'Slowburn', 'slow burn']));
  });

  test('my tag groups count their tags together under the group name', () {
    final List<Work> works = <Work>[
      _work(id: 1, tags: <Tag>[_tag('Angst')]),
      _work(id: 2, tags: <Tag>[_tag('Angsty')]),
    ];
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(),
      groups: const <TagGroup>[
        TagGroup(name: 'Angst', tags: <String>['Angst', 'Angsty']),
      ],
    );
    expect(tags.single.name, 'Angst');
    expect(tags.single.ficCount, 2);
    expect(libraryTagFilter(tags.single), <String>{'Angst', 'Angsty'});
  });

  test('character merges count merged names together', () {
    final List<Work> works = <Work>[
      _work(id: 1, tags: <Tag>[_tag('Bucky Barnes', TagKind.character)]),
      _work(
          id: 2, tags: <Tag>[_tag('James Buchanan Barnes', TagKind.character)]),
    ];
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.character,
      curation: const HomeTagCuration(),
      characterMerges: <String, String>{
        'james buchanan barnes': 'bucky barnes',
      },
    );
    expect(tags.single.ficCount, 2);
    expect(tags.single.name, 'Bucky Barnes');
  });

  test('blocked tags never appear', () {
    final List<Work> works = <Work>[
      _work(id: 1, tags: <Tag>[_tag('Slow Burn'), _tag('Blocked Tag')]),
      _work(id: 2, tags: <Tag>[_tag('Slow Burn'), _tag('blocked   tag')]),
    ];
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(),
      blockedTags: const <String>{'Blocked Tag'},
    );
    expect(tags.map((CuratedTag t) => t.name), <String>['Slow Burn']);
  });

  test('spoilers hide tags from fics I have not started', () {
    final List<Work> works = <Work>[
      _work(id: 1, status: ReadingStatus.unread, tags: <Tag>[_tag('Secret')]),
      _work(id: 2, status: ReadingStatus.toBeRead, tags: <Tag>[_tag('Secret')]),
      _work(id: 3, status: ReadingStatus.read, tags: <Tag>[_tag('Secret')]),
    ];
    final List<CuratedTag> off = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(),
    );
    expect(off.single.ficCount, 3);
    final List<CuratedTag> on = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(minFics: 1),
      spoilersOn: true,
    );
    expect(on.single.ficCount, 1);
  });

  test('minimum fics hides small tags, and hidden or deleted fics are left out',
      () {
    final List<Work> works = <Work>[
      _work(id: 1, tags: <Tag>[_tag('Rare')]),
      _work(id: 2, tags: <Tag>[_tag('Common')]),
      _work(id: 3, tags: <Tag>[_tag('Common')]),
      _work(id: 4, tags: <Tag>[_tag('Common')], hidden: true),
      _work(id: 5, tags: <Tag>[_tag('Common')], deleted: true),
      _work(id: 6, tags: <Tag>[_tag('Common')]),
    ];
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(minFics: 2),
    );
    expect(tags.map((CuratedTag t) => t.name), <String>['Common']);
    expect(tags.single.ficCount, 3);
  });

  test('ranking uses my enjoyment, common count and rising this year', () {
    final List<Work> works = <Work>[
      for (int i = 0; i < 3; i++)
        _work(
          id: i + 1,
          status: ReadingStatus.read,
          rating: 5,
          favorite: true,
          tags: <Tag>[_tag('Slow Burn')],
          dateFinished: lastYear,
          updatedAt: lastYear,
        ),
      for (int i = 0; i < 4; i++)
        _work(
          id: 100 + i,
          status: i == 0 ? ReadingStatus.read : ReadingStatus.dropped,
          rating: i == 1 ? 1 : null,
          tags: <Tag>[_tag('Fluff')],
          dateStarted: thisYear,
          dateFinished: i == 0 ? lastYear : null,
          updatedAt: thisYear,
        ),
    ];
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(),
      year: 2026,
    );
    expect(visibleTags(tags, CuratedTagView.mostCommon, limit: 5).first.name,
        'Fluff');
    expect(visibleTags(tags, CuratedTagView.mostLoved, limit: 5).first.name,
        'Slow Burn');
    expect(
        visibleTags(tags, CuratedTagView.risingThisYear, limit: 5).first.name,
        'Fluff');
    final CuratedTag slow =
        tags.firstWhere((CuratedTag t) => t.originalName == 'Slow Burn');
    expect(slow.finished, 3);
    expect(slow.favourites, 3);
    expect(slow.averageRating, 5);
    expect(slow.score, closeTo(0.8, 0.001));
    final CuratedTag fluff =
        tags.firstWhere((CuratedTag t) => t.originalName == 'Fluff');
    expect(fluff.dropped, 3);
    expect(fluff.dropRate, closeTo(0.75, 0.001));
    expect(fluff.recentCount, 4);
  });

  test('Tags I drop most is hidden unless I turn it on', () {
    final List<Work> works = <Work>[
      for (int i = 0; i < 3; i++)
        _work(
          id: i + 1,
          status: ReadingStatus.dropped,
          tags: <Tag>[_tag('Dropped Tag')],
        ),
      for (int i = 0; i < 3; i++)
        _work(
          id: i + 20,
          status: ReadingStatus.read,
          tags: <Tag>[_tag('Loved Tag')],
        ),
    ];
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(),
    );
    expect(visibleTags(tags, CuratedTagView.mostDropped), isEmpty);
    expect(
        visibleTags(tags, CuratedTagView.mostDropped, includeDropped: true)
            .first
            .name,
        'Dropped Tag');
  });

  test('pin, hide, rename for display and add by hand are saved choices', () {
    final List<Work> works = <Work>[
      _work(id: 1, tags: <Tag>[_tag('Slow Burn')]),
      _work(id: 2, tags: <Tag>[_tag('Slow Burn')]),
      _work(id: 3, tags: <Tag>[_tag('Fluff')]),
      _work(id: 4, tags: <Tag>[_tag('Fluff')]),
      _work(id: 5, tags: <Tag>[_tag('Angst')]),
      _work(id: 6, tags: <Tag>[_tag('Angst')]),
    ];
    final List<CuratedTag> base = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: const HomeTagCuration(minFics: 1),
    );
    final CuratedTag fluff =
        base.firstWhere((CuratedTag t) => t.originalName == 'Fluff');
    final CuratedTag angst =
        base.firstWhere((CuratedTag t) => t.originalName == 'Angst');
    final String slowKey =
        base.firstWhere((CuratedTag t) => t.originalName == 'Slow Burn').key;

    HomeTagCuration curation = const HomeTagCuration(minFics: 1)
        .withPinned(slowKey, true)
        .withHidden(angst.key, true)
        .withRenamed(fluff.key, 'Comfort reads')
        .withAdded('Hand Picked');
    final List<CuratedTag> tags = buildCuratedTags(
      works: works,
      kind: TagKind.freeform,
      curation: curation,
    );
    final List<CuratedTag> shown =
        visibleTags(tags, CuratedTagView.mostCommon, limit: 10);
    expect(shown.first.pinned, isTrue);
    expect(
        shown
            .where((CuratedTag t) => t.pinned)
            .map((CuratedTag t) => t.originalName)
            .toSet(),
        <String>{'Slow Burn', 'Hand Picked'});
    expect(shown.any((CuratedTag t) => t.originalName == 'Angst'), isFalse);
    final CuratedTag renamed =
        shown.firstWhere((CuratedTag t) => t.originalName == 'Fluff');
    expect(renamed.name, 'Comfort reads');
    final CuratedTag manual =
        shown.firstWhere((CuratedTag t) => t.originalName == 'Hand Picked');
    expect(manual.manual, isTrue);
    expect(manual.pinned, isTrue);
    expect(manual.ficCount, 0);
    expect(manual.filterNames, <String>['Hand Picked']);

    // The real tags on the works never changed.
    expect(works[2].tags.single.name, 'Fluff');
    expect(works[4].tags.single.name, 'Angst');

    // Removing a manual tag and undoing a rename work too.
    curation = curation.withAdded('Hand Picked').withoutAdded('hand picked');
    expect(curation.added, isEmpty);
    curation = curation.withRenamed(fluff.key, null);
    expect(curation.renamed.containsKey(fluff.key), isFalse);
    expect(curation.withHidden(angst.key, false).hidden, isEmpty);
    expect(curation.withPinned(slowKey, false).pinned, isEmpty);
  });

  test('curation choices round trip and damaged data is safe', () {
    final HomeTagCuration curation = const HomeTagCuration(minFics: 3)
        .withIgnored(<String>['Bad Tag'])
        .withPinned('freeform|slow burn', true)
        .withHidden('freeform|angst', true)
        .withRenamed('freeform|fluff', 'Cozy')
        .withAdded('By Hand')
        .copyWith(showDropTags: true);
    final HomeTagCuration back = HomeTagCuration.decode(curation.encode());
    expect(back.ignored, <String>['Bad Tag']);
    expect(back.pinned, <String>{'freeform|slow burn'});
    expect(back.hidden, <String>{'freeform|angst'});
    expect(back.renamed['freeform|fluff'], 'Cozy');
    expect(back.added, <String>['By Hand']);
    expect(back.minFics, 3);
    expect(back.showDropTags, isTrue);
    expect(HomeTagCuration.decode('bad').ignored, kDefaultIgnoredTags);
    expect(HomeTagCuration.decode('{"minFics":99}').minFics, 20);
    expect(HomeTagCuration.decode('{"ignored":[]}').usesDefaultIgnoreList,
        isFalse);
  });

  test('my bookmark tags are a separate list with their own blocking', () {
    final List<Work> works = <Work>[
      _work(id: 1, status: ReadingStatus.read, tags: <Tag>[
        _tag('Slow Burn'),
        _tag('Read', TagKind.bookmark),
      ]),
      _work(id: 2, tags: <Tag>[
        _tag('Read', TagKind.bookmark),
        _tag('Secret', TagKind.bookmark),
      ]),
      _work(id: 3, status: ReadingStatus.unread, tags: <Tag>[
        _tag('Read', TagKind.bookmark),
      ]),
    ];
    final List<CuratedTag> tags = buildBookmarkTags(works: works);
    expect(tags.map((CuratedTag t) => t.name), <String>['Read', 'Secret']);
    expect(tags.first.ficCount, 3);
    final List<CuratedTag> blocked = buildBookmarkTags(
      works: works,
      blockedBookmarkTags: const <String>{'secret'},
    );
    expect(blocked.map((CuratedTag t) => t.name), <String>['Read']);
    final List<CuratedTag> noSpoilers =
        buildBookmarkTags(works: works, spoilersOn: true);
    expect(
        noSpoilers.firstWhere((CuratedTag t) => t.name == 'Read').ficCount, 1);
    // A work tag never shows up in my bookmark tags.
    expect(tags.any((CuratedTag t) => t.name == 'Slow Burn'), isFalse);
  });

  test('the curation key is stable for a tag name and kind', () {
    expect(HomeTagCuration.keyFor(TagKind.freeform, 'Slow Burn'),
        'freeform|slow burn');
    expect(HomeTagCuration.keyFor(TagKind.relationship, 'Draco/Harry'),
        HomeTagCuration.keyFor(TagKind.relationship, 'Harry/Draco'));
    expect(HomeTagCuration.manualKey('My Tag'), 'manual|my tag');
  });
}
