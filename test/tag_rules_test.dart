import 'package:fic_tracker/core/tags/tag_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the key of a tag', () {
    test('ignores capital letters and extra spaces', () {
      expect(
        TagRules.comparisonKey('  Slow   Burn '),
        TagRules.comparisonKey('slow burn'),
      );
    });

    test('a pair keeps the same key when the two people swap places', () {
      expect(TagRules.pairKey('Kirk/Spock'), TagRules.pairKey('Spock/Kirk'));
      expect(
          TagRules.pairKey('Kirk & Spock'), TagRules.pairKey('Spock & Kirk'));
    });

    test('a slash pair and an ampersand pair never share a key', () {
      expect(
        TagRules.pairKey('Kirk/Spock'),
        isNot(TagRules.pairKey('Kirk & Spock')),
      );
    });
  });

  group('counting', () {
    test('one work counts once, even when it lists the tag twice', () {
      final List<TagCount> counts = TagRules.countPerWork(<List<String>>[
        <String>['Fluff', 'fluff', 'Slow Burn'],
        <String>['Fluff'],
      ]);
      final TagCount fluff = counts.firstWhere(
        (TagCount tag) => tag.name.toLowerCase() == 'fluff',
      );
      expect(fluff.count, 2);
    });

    test('relationship tags in either order are one entry', () {
      final List<TagCount> counts = TagRules.combineRelationships(
        const <TagCount>[
          TagCount('Kirk/Spock', 3),
          TagCount('Spock/Kirk', 5),
          TagCount('Kirk & Spock', 2),
        ],
      );
      expect(counts.length, 2);
      final TagCount slash =
          counts.firstWhere((TagCount tag) => tag.name.contains('/'));
      expect(slash.name, 'Spock/Kirk', reason: 'the most used order is shown');
      expect(slash.count, 8);
      final TagCount and =
          counts.firstWhere((TagCount tag) => tag.name.contains('&'));
      expect(and.count, 2, reason: 'the ampersand pair stays apart');
    });

    test('a single name relationship is left alone', () {
      final List<TagCount> counts = TagRules.combineRelationships(
        const <TagCount>[TagCount('Aro Character', 4)],
      );
      expect(counts.single.name, 'Aro Character');
      expect(counts.single.count, 4);
    });
  });

  group('character merges', () {
    test('a merged name joins the counts and shows the most used spelling', () {
      final List<TagCount> counts = TagRules.combineCharacters(
        const <TagCount>[
          TagCount('James T. Kirk', 2),
          TagCount('Jim Kirk', 7),
          TagCount('Spock', 9),
        ],
        <String, String>{'james t. kirk': 'jim kirk'},
      );
      final TagCount kirk = counts.firstWhere(
        (TagCount tag) => tag.name.contains('Kirk'),
      );
      expect(kirk.count, 9);
      expect(kirk.name, 'Jim Kirk');
    });

    test('a chain of merges is followed to the end', () {
      final List<TagCount> counts = TagRules.combineCharacters(
        const <TagCount>[
          TagCount('JT Kirk', 1),
          TagCount('James Kirk', 1),
          TagCount('Jim Kirk', 4),
        ],
        <String, String>{
          'jt kirk': 'james kirk',
          'james kirk': 'jim kirk',
        },
      );
      expect(counts.single.name, 'Jim Kirk');
      expect(counts.single.count, 6);
    });

    test('a loop does not hang', () {
      final List<TagCount> counts = TagRules.combineCharacters(
        const <TagCount>[TagCount('A', 1), TagCount('B', 2)],
        <String, String>{'a': 'b', 'b': 'a'},
      );
      expect(counts.fold<int>(0, (int sum, TagCount t) => sum + t.count), 3);
    });
  });

  group('main pairing', () {
    test('the first relationship is the main one', () {
      expect(
        TagRules.mainPairingName(<String>['Kirk/Spock', 'Kirk/Bones']),
        'Kirk/Spock',
      );
    });

    test('my pick wins over the first one', () {
      expect(
        TagRules.mainPairingName(
          <String>['Kirk/Spock', 'Kirk/Bones'],
          override: 'Kirk/Bones',
        ),
        'Kirk/Bones',
      );
    });

    test('a swapped order still matches the main pairing', () {
      expect(
        TagRules.isMainPairing('Spock/Kirk', <String>['Kirk/Spock']),
        isTrue,
      );
      expect(
        TagRules.isMainPairing('Kirk & Spock', <String>['Kirk/Spock']),
        isFalse,
        reason: 'an ampersand pair is a different pairing',
      );
    });
  });

  test('a pair written both ways is listed, not merged', () {
    final List<PairClash> clashes = TagRules.slashAndAmpersandClashes(
      const <TagCount>[
        TagCount('Kirk/Spock', 4),
        TagCount('Spock & Kirk', 2),
        TagCount('Kirk/Bones', 1),
      ],
    );
    expect(clashes.length, 1);
    expect(clashes.single.slashName, 'Kirk/Spock');
    expect(clashes.single.andName, 'Spock & Kirk');
  });
}
