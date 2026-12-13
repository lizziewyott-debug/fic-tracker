/// The fandom and ship pages, read from the library.
library;

import 'package:fic_tracker/core/browse/tag_page.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/tags/tag_rules.dart';
import 'package:flutter_test/flutter_test.dart';

Tag tag(String name, TagKind kind, int at) =>
    Tag(name: name, kind: kind, position: at);

Work fic(
  int id,
  String title,
  List<Tag> tags, {
  String author = 'Writer One',
  int words = 1000,
  ReadingStatus status = ReadingStatus.unread,
  bool favourite = false,
  String? notes,
}) =>
    Work(
      id: id,
      ao3Id: 'ao3-$id',
      title: title,
      wordCount: words,
      readingStatus: status,
      isFavorite: favourite,
      notes: notes,
      authors: <Author>[Author(name: author)],
      tags: tags,
    );

void main() {
  late List<Work> works;
  setUp(() {
    works = <Work>[
      fic(
          1,
          'Lantern One',
          <Tag>[
            tag('Lanterns', TagKind.fandom, 0),
            tag('Ari/Bo', TagKind.relationship, 1),
            tag('Angst', TagKind.freeform, 2),
          ],
          words: 1000,
          status: ReadingStatus.read,
          favourite: true,
          notes: 'A note.'),
      fic(
          2,
          'Lantern Two',
          <Tag>[
            tag('Lanterns', TagKind.fandom, 0),
            tag('Bo/Ari', TagKind.relationship, 1),
            tag('Fluff', TagKind.freeform, 2),
          ],
          author: 'Writer Two',
          words: 2000,
          status: ReadingStatus.reading),
      fic(
          3,
          'Other Fic',
          <Tag>[
            tag('Other', TagKind.fandom, 0),
            tag('Ari & Bo', TagKind.relationship, 1),
          ],
          status: ReadingStatus.unread),
    ];
  });

  test('a ship page asks for either order of the pair', () {
    final TagPageData page = TagPageData.of(
      works,
      name: 'Ari/Bo',
      isShip: true,
      reviews: const <int, String>{2: 'Loved it'},
    );
    expect(page.works.map((Work w) => w.title),
        <String>['Lantern Two', 'Lantern One'],
        reason: 'reading fics come first');
    expect(page.total, 2);
    expect(page.read, 1);
    expect(page.reading, 1);
    expect(page.unread, 0);
    expect(page.words, 3000);
    expect(page.favourites, 1);
    expect(page.ao3Url, contains('Ari%2FBo'));
    expect(page.authors.first.name, 'Writer One',
        reason: 'the author of my favourite fic comes first');
    expect(page.notes.length, 2);
    expect(page.notes.any((TagPageNote n) => n.text == 'Loved it'), isTrue);
    expect(page.topTags.map((TagCount t) => t.name), contains('Angst'));
    expect(page.topTags.map((TagCount t) => t.name), isNot(contains('Bo/Ari')),
        reason: 'the page leaves its own pairing out');
  });

  test('a slash ship and an ampersand ship stay apart', () {
    final TagPageData page = TagPageData.of(
      works,
      name: 'Ari & Bo',
      isShip: true,
      reviews: const <int, String>{},
    );
    expect(page.works.map((Work w) => w.title), <String>['Other Fic']);
    expect(page.isShip, isTrue);
  });

  test('a fandom page holds every fic of the fandom', () {
    final TagPageData page = TagPageData.of(
      works,
      name: 'Lanterns',
      isShip: false,
      reviews: const <int, String>{},
    );
    expect(page.total, 2);
    expect(page.works.map((Work w) => w.title).toSet(),
        <String>{'Lantern One', 'Lantern Two'});
    expect(page.notes.single.text, 'A note.');
    expect(page.authors.length, 2);
    // 1 of 2 read is 50%.
    expect(page.readShare, 0.5);
  });

  test('a tag a merged name points to still lands on the page', () {
    final TagPageData page = TagPageData.of(
      works,
      name: 'Lanterns',
      isShip: false,
      reviews: const <int, String>{},
      tagMerges: <String, String>{
        TagRules.comparisonKey('Lamps'): TagRules.comparisonKey('Lanterns'),
      },
    );
    expect(page.total, 2);
  });

  test('the AO3 link escapes a space and a slash', () {
    expect(TagPageData.urlFor('Ari/Bo'),
        'https://archiveofourown.org/tags/Ari%2FBo/works');
    expect(TagPageData.urlFor('Made Up Fandom'),
        'https://archiveofourown.org/tags/Made%20Up%20Fandom/works');
  });
}
