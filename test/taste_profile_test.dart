/// Stage 2: my taste, read from my own ratings.
///
/// The tests use made-up works only. Nothing here touches AO3 or a real file.
library;

import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/taste/taste_profile.dart';
import 'package:flutter_test/flutter_test.dart';

Work work({
  String title = 'A work',
  int? rating,
  bool favourite = false,
  ReadingStatus status = ReadingStatus.unread,
  int? words,
  bool hidden = false,
  List<Tag> tags = const <Tag>[],
}) {
  return Work(
    title: title,
    personalRating: rating,
    isFavorite: favourite,
    readingStatus: status,
    wordCount: words,
    isHidden: hidden,
    tags: tags,
  );
}

Tag fandom(String name) => Tag(name: name, kind: TagKind.fandom);

Tag pairing(String name) => Tag(name: name, kind: TagKind.relationship);

Tag freeform(String name) => Tag(name: name, kind: TagKind.freeform);

void main() {
  test('an empty library gives a quiet profile', () {
    final TasteProfile profile = buildTasteProfile(<Work>[]);
    expect(profile.works, 0);
    expect(profile.ratedWorks, 0);
    expect(profile.averageRating, 0);
    expect(profile.loved, isEmpty);
    expect(profile.notForMe, isEmpty);
    expect(profile.isThin, isTrue);
    expect(profile.bestLength, isNull);
  });

  test('the average rating uses only rated works', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(rating: 5),
      work(rating: 3),
      work(),
      work(favourite: true),
    ]);
    expect(profile.works, 4);
    expect(profile.ratedWorks, 2);
    expect(profile.averageRating, 4.0);
    expect(profile.favourites, 1);
  });

  test('a tag I rate high is loved, a tag I rate low is not for me', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(title: 'one', rating: 5, tags: <Tag>[fandom('Star Trek')]),
      work(title: 'two', rating: 5, tags: <Tag>[fandom('Star Trek')]),
      work(title: 'three', rating: 4, tags: <Tag>[fandom('Star Trek')]),
      work(title: 'four', rating: 2, tags: <Tag>[freeform('Angst')]),
      work(title: 'five', rating: 1, tags: <Tag>[freeform('Angst')]),
      work(title: 'six', rating: 2, tags: <Tag>[freeform('Angst')]),
    ]);
    expect(profile.loved.map((TasteTag t) => t.name), contains('Star Trek'));
    expect(profile.notForMe.map((TasteTag t) => t.name), contains('Angst'));
    final TasteTag trek =
        profile.loved.firstWhere((TasteTag t) => t.name == 'Star Trek');
    expect(trek.ratedWorks, 3);
    expect(trek.average, closeTo(4.67, 0.01));
  });

  test('a tag needs three rated works before it is loved', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(rating: 5, tags: <Tag>[fandom('Tiny Fandom')]),
      work(rating: 5, tags: <Tag>[fandom('Tiny Fandom')]),
    ]);
    expect(profile.loved, isEmpty);
    expect(profile.fandoms.single.works, 2);
  });

  test('a pairing counts once in either order, and joins three or more', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(rating: 5, tags: <Tag>[pairing('Kirk/Spock')]),
      work(rating: 4, tags: <Tag>[pairing('Spock/Kirk')]),
      work(rating: 4, tags: <Tag>[pairing(' spock / kirk ')]),
    ]);
    expect(profile.pairings, hasLength(1));
    final TasteTag tag = profile.pairings.single;
    expect(tag.works, 3);
    expect(tag.ratedWorks, 3);
    expect(tag.average, closeTo(4.33, 0.01));
    // The spelling used most often is shown, which is a tie, so either is fine.
    expect(tag.name.toLowerCase(), contains('kirk'));
  });

  test('slash and ampersand stay apart', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(tags: <Tag>[pairing('Kirk/Spock')]),
      work(tags: <Tag>[pairing('Kirk & Spock')]),
    ]);
    expect(profile.pairings, hasLength(2));
  });

  test('a work counts once under a tag, even when it says it twice', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(tags: <Tag>[fandom('Merlin'), fandom('merlin')]),
    ]);
    expect(profile.fandoms.single.works, 1);
  });

  test('a hidden tag and a hidden work stay out', () {
    final TasteProfile profile = buildTasteProfile(
      <Work>[
        work(rating: 5, tags: <Tag>[fandom('Merlin')]),
        work(rating: 5, tags: <Tag>[fandom('Merlin')]),
        work(rating: 5, tags: <Tag>[fandom('Merlin')]),
        work(
          rating: 5,
          hidden: true,
          tags: <Tag>[fandom('Merlin'), fandom('Secret')],
        ),
      ],
      blockedTags: <String>{'MERLIN'},
    );
    expect(profile.works, 3);
    expect(profile.fandoms, isEmpty);
  });

  test('length bands group the words and give an average', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(rating: 5, words: 3000),
      work(rating: 4, words: 4000),
      work(rating: 3, words: 5000),
      work(rating: 5, words: 30000),
      work(words: 200000),
    ]);
    final LengthBand short =
        profile.lengths.firstWhere((LengthBand b) => b.label == 'Under 5k');
    expect(short.works, 2);
    expect(short.average, 4.5);
    final LengthBand middle =
        profile.lengths.firstWhere((LengthBand b) => b.label == '5k to 20k');
    expect(middle.works, 1);
    final LengthBand long =
        profile.lengths.firstWhere((LengthBand b) => b.label == 'Over 100k');
    expect(long.works, 1);
    expect(long.ratedWorks, 0);
    // A favourite length needs three rated works, so there is none yet.
    expect(profile.bestLength, isNull);
  });

  test('a favourite length needs three rated works of that length', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(rating: 5, words: 3000),
      work(rating: 5, words: 4000),
      work(rating: 4, words: 2000),
      work(rating: 2, words: 30000),
    ]);
    expect(profile.bestLength?.label, 'Under 5k');
  });

  test('finished and dropped counts follow the reading status', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(status: ReadingStatus.read),
      work(status: ReadingStatus.rereading),
      work(status: ReadingStatus.dropped),
      work(status: ReadingStatus.reading),
    ]);
    expect(profile.finished, 2);
    expect(profile.dropped, 1);
  });

  test('the rating counts add up to the rated works', () {
    final TasteProfile profile = buildTasteProfile(<Work>[
      work(rating: 5),
      work(rating: 5),
      work(rating: 3),
      work(rating: 1),
    ]);
    expect(profile.ratingCounts[5], 2);
    expect(profile.ratingCounts[3], 1);
    expect(profile.ratingCounts[1], 1);
    expect(profile.ratingCounts[2], 0);
  });
}
