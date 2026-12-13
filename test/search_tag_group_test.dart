/// Searching the name of one of my tag groups finds the fics of every tag.
library;

import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/search/global_search.dart';
import 'package:fic_tracker/core/tags/tag_group_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work fic(String title, List<String> tags) => Work(
      ao3Id: 's-$title',
      title: title,
      readingStatus: ReadingStatus.unread,
      authors: const <Author>[Author(name: 'Made Up Author')],
      tags: <Tag>[
        for (int i = 0; i < tags.length; i++)
          Tag(name: tags[i], kind: TagKind.freeform, position: i),
      ],
    );

void main() {
  test('a group name finds every fic with one of its tags', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(<Work>[
      fic('One', <String>['Angst']),
      fic('Two', <String>['Hurt/Comfort']),
      fic('Three', <String>['Fluff']),
    ]);
    await TagGroupStore.fromAppDatabase(library.database)
        .create('Bad feelings', <String>['Angst', 'Hurt/Comfort']);

    final List<SearchHit> hits = await GlobalSearch(library.database).search(
      'bad feelings',
      kinds: const <SearchKind>{SearchKind.tagGroup},
    );
    expect(
        hits.map((SearchHit h) => h.ficTitle).toSet(), <String>{'One', 'Two'});
    expect(hits.first.kind, SearchKind.tagGroup);
    expect(hits.first.matchText, contains('Bad feelings'));
  });

  test('a group with no matching name adds nothing', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insert(fic('One', <String>['Angst']));
    await TagGroupStore.fromAppDatabase(library.database)
        .create('Bad feelings', <String>['Angst']);

    final List<SearchHit> hits = await GlobalSearch(library.database).search(
      'quiet',
      kinds: const <SearchKind>{SearchKind.tagGroup},
    );
    expect(hits, isEmpty);
  });
}
