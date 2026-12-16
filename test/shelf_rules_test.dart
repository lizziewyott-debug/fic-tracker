/// Smart shelf rules: several tags must all be on a work, and a shelf saved
/// with the old single-tag rule still works.
library;

import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final List<Work> works = SampleData.generate(60);

  test('a shelf with several tags keeps only works that have them all', () {
    final Work withTwo = works.firstWhere(
      (Work work) => work.tags.length >= 2,
    );
    final String first = withTwo.tags[0].name;
    final String second = withTwo.tags[1].name;
    final ShelfRules rules = ShelfRules(tags: <String>[first, second]);

    final List<Work> matched = works.where(rules.matches).toList();
    expect(matched, isNotEmpty);
    for (final Work work in matched) {
      final List<String> names =
          work.tags.map((Tag tag) => tag.name.toLowerCase()).toList();
      expect(names, contains(first.toLowerCase()));
      expect(names, contains(second.toLowerCase()));
    }
  });

  test('the tags survive a round trip through JSON', () {
    const ShelfRules rules = ShelfRules(tags: <String>['A/B', 'Fluff']);
    final ShelfRules? back = ShelfRules.fromJson(rules.toJson());
    expect(back, isNotNull);
    expect(back!.tags, <String>['A/B', 'Fluff']);
    expect(back.isEmpty, isFalse);
  });

  test('an old shelf with one tag still matches', () {
    final Work work = works.firstWhere((Work w) => w.tags.isNotEmpty);
    final ShelfRules rules = ShelfRules(tag: work.tags.first.name);
    expect(rules.matches(work), isTrue);
    expect(rules.allTags, <String>[work.tags.first.name]);
  });

  test('the single tag and the list work together', () {
    final Work work = works.firstWhere((Work w) => w.tags.length >= 2);
    final String a = work.tags[0].name;
    final String b = work.tags[1].name;
    final ShelfRules rules = ShelfRules(tag: a, tags: <String>[b]);
    expect(rules.matches(work), isTrue);
    expect(rules.isEmpty, isFalse);
    expect(rules.describe(), contains(a));
    expect(ShelfRules.fromJson(rules.toJson())!.tags, <String>[b]);
  });

  test('a bookmark-tag shelf matches only bookmark tags', () {
    const Work work = Work(
      title: 'Two kinds of tag',
      tags: <Tag>[
        Tag(name: 'shared', kind: TagKind.freeform),
        Tag(name: 'mine', kind: TagKind.bookmark),
      ],
    );
    expect(const ShelfRules(tag: 'shared', bookmarkTag: true).matches(work),
        isFalse);
    expect(const ShelfRules(tag: 'shared').matches(work), isTrue);
    expect(const ShelfRules(tags: <String>['mine']).matches(work), isFalse);
    const ShelfRules bookmarkShelf = ShelfRules(tag: 'mine', bookmarkTag: true);
    expect(bookmarkShelf.matches(work), isTrue);
    final ShelfRules? back = ShelfRules.fromJson(bookmarkShelf.toJson());
    expect(back, isNotNull);
    expect(back!.bookmarkTag, isTrue);
    expect(back.matches(work), isTrue);
  });

  test('rules from a damaged list drop the parts that are not text', () {
    final ShelfRules? rules = ShelfRules.fromJson(<String, Object?>{
      'tags': <Object?>['Fluff', 4, '', null],
    });
    expect(rules, isNotNull);
    expect(rules!.tags, <String>['Fluff']);
  });
}
