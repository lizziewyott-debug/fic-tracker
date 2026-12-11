/// Tag filters in the library query: all of these, any of these, and excluded.
library;

import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/tags/tag_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all of these needs every tag, any of these needs one', () {
    const WorkQuery all = WorkQuery(
      tags: <String>{'Fluff', 'Angst'},
      tagMatchAll: true,
    );
    expect(all.tagMatchAll, isTrue);

    const WorkQuery any = WorkQuery(
      tags: <String>{'Fluff', 'Angst'},
      tagMatchAll: false,
    );
    expect(any.tagMatchAll, isFalse);
  });

  test('an excluded tag is kept apart from the chosen ones', () {
    const WorkQuery query = WorkQuery(
      tags: <String>{'Fluff'},
      excludedTags: <String>{'Major Character Death'},
    );
    expect(query.tags, contains('Fluff'));
    expect(query.excludedTags, contains('Major Character Death'));
    expect(query.tags.contains('Major Character Death'), isFalse);
  });

  test('copyWith keeps the tag mode and the excluded list', () {
    const WorkQuery query = WorkQuery(
      tags: <String>{'Fluff'},
      excludedTags: <String>{'Angst'},
      tagMatchAll: false,
    );
    final WorkQuery changed = query.copyWith(sort: WorkSort.words);
    expect(changed.tags, <String>{'Fluff'});
    expect(changed.excludedTags, <String>{'Angst'});
    expect(changed.tagMatchAll, isFalse);

    final WorkQuery cleared = query.copyWith(excludedTags: const <String>{});
    expect(cleared.excludedTags, isEmpty);
  });

  test('a tag filter counts as a filter, so the bar is shown', () {
    expect(const WorkQuery(tags: <String>{'Fluff'}).hasFilters, isTrue);
    expect(const WorkQuery(allTags: <String>{'Fluff'}).hasFilters, isTrue);
    expect(const WorkQuery(excludedTags: <String>{'Fluff'}).hasFilters, isTrue);
    expect(const WorkQuery().hasFilters, isFalse);
  });

  test('a relationship tag matches in either order', () {
    expect(TagRules.pairKey('A/B'), TagRules.pairKey('B/A'));
    expect(TagRules.pairKey('A & B'), TagRules.pairKey('B & A'));
    // A romantic pair and a platonic pair stay apart.
    expect(TagRules.pairKey('A/B'), isNot(TagRules.pairKey('A & B')));
    expect(TagRules.pairParts('Sherlock/John'), <String>['Sherlock', 'John']);
    expect(TagRules.pairParts('Sherlock & John'), <String>['Sherlock', 'John']);
  });

  test('case and extra spaces do not make a different tag', () {
    expect(
        TagRules.comparisonKey('  Fix-It  '), TagRules.comparisonKey('fix-it'));
    expect(TagRules.comparisonKey('FOUND  FAMILY'),
        TagRules.comparisonKey('found family'));
  });
}
