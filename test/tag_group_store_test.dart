/// My own tag groups: the names, the tags, the smart shelf rule and undo.
library;

import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/core/tags/tag_group_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work fic(String title, List<String> tags, {int words = 1000}) => Work(
      ao3Id: 'g-$title',
      title: title,
      wordCount: words,
      readingStatus: ReadingStatus.unread,
      authors: const <Author>[Author(name: 'Made Up Author')],
      tags: <Tag>[
        for (int i = 0; i < tags.length; i++)
          Tag(name: tags[i], kind: TagKind.freeform, position: i),
      ],
    );

void main() {
  test('a group is made, changed, removed and put back', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final TagGroupStore store = TagGroupStore.fromAppDatabase(library.database);

    final TagGroup made =
        await store.create('Angst', <String>['Angst', 'Hurt/Comfort', 'Angst']);
    expect(made.id, isNotNull);
    expect(made.tags, <String>['Angst', 'Hurt/Comfort'],
        reason: 'a tag is kept once');

    expect(
      () => store.create('angst', <String>['Sad']),
      throwsA(isA<FormatException>()),
      reason: 'a name is used once, whatever the capitals',
    );

    await store
        .update(made.id!, name: 'Hard feelings', tags: <String>['Angst']);
    final TagGroup changed = (await store.byName('Hard feelings'))!;
    expect(changed.tags, <String>['Angst']);

    await store.remove(made.id!);
    expect(await store.all(), isEmpty);

    await store.restore(made);
    final TagGroup back = (await store.byName('Angst'))!;
    expect(back.tags, <String>['Angst', 'Hurt/Comfort']);
  });

  test('a group covers its tags and their pair variants', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final TagGroupStore store = TagGroupStore.fromAppDatabase(library.database);
    final TagGroup group =
        await store.create('Sad ships', <String>['Ari/Bo', 'Rain']);

    expect(group.covers('ari/bo'), isTrue);
    expect(group.covers('Bo/Ari'), isTrue);
    expect(group.covers('Rain'), isTrue);
    expect(group.covers('Ari & Bo'), isFalse,
        reason: 'a slash and an ampersand never mix');
    expect(group.covers('Sun'), isFalse);
  });

  test('a filter for a group finds the fics of every tag in it', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(<Work>[
      fic('One', <String>['Angst', 'Rain']),
      fic('Two', <String>['Hurt/Comfort']),
      fic('Three', <String>['Fluff']),
    ]);
    await TagGroupStore.fromAppDatabase(library.database)
        .create('Bad feelings', <String>['Angst', 'Hurt/Comfort']);

    final List<Work> found = await library.workDao.list(
      const WorkQuery(allTags: <String>{'Bad feelings'}),
    );
    expect(found.map((Work w) => w.title).toSet(), <String>{'One', 'Two'});

    final List<Work> others = await library.workDao.list(
      const WorkQuery(allTags: <String>{'Fluff'}),
    );
    expect(others.map((Work w) => w.title), <String>['Three']);
  });

  test('a smart shelf keeps a group rule, and the tags stay as they were',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(<Work>[
      fic('One', <String>['Angst']),
      fic('Two', <String>['Fluff']),
    ]);
    await TagGroupStore.fromAppDatabase(library.database)
        .create('Bad feelings', <String>['Angst']);
    final OrgStore org = OrgStore(library.database, library.workDao);
    final int shelfId = await org.createShelf('Sad',
        rules: const ShelfRules(group: 'Bad feelings'));
    final List<Shelf> shelves = await org.shelves();
    final Shelf shelf = shelves.firstWhere((Shelf s) => s.id == shelfId);
    expect(shelf.rules!.allGroups, <String>['Bad feelings']);

    final List<Work> works = await org.worksForRules(shelf.rules!);
    expect(works.map((Work w) => w.title), <String>['One']);
    final Work one =
        (await library.workDao.list(const WorkQuery(search: 'One'))).single;
    expect(one.tags.map((Tag t) => t.name), <String>['Angst'],
        reason: 'a group never changes a tag on a fic');
  });
}
