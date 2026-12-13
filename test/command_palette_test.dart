/// The command palette: forgiving matches, recent actions, and finding a fic.
library;

import 'package:fic_tracker/core/command/command_palette.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work fic(int id, String title, {String author = 'Writer One'}) => Work(
      id: id,
      ao3Id: 'p-$id',
      title: title,
      readingStatus: ReadingStatus.unread,
      authors: <Author>[Author(name: author)],
      tags: const <Tag>[
        Tag(name: 'Made Up Fandom', kind: TagKind.fandom, position: 0),
      ],
    );

void main() {
  test('a few letters find an action, and a wrong letter finds nothing', () {
    expect(commandScore('Mark as read', 'mark'), greaterThan(0));
    expect(commandScore('Mark as read', 'read'), greaterThan(0));
    expect(commandScore('Mark as read', 'zzz'), 0);
    expect(commandScore('Open settings', 'sett'), greaterThan(0));
    expect(
      commandScore('Mark as read', 'mark'),
      greaterThan(commandScore('Remember the milk', 'mark')),
      reason: 'a word at the start is a better match',
    );
  });

  test('a fic is found by its title or its author', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(<Work>[
      fic(1, 'The Lantern Keeper', author: 'penny_dreadful'),
      fic(2, 'A Quiet Story', author: 'someone_else'),
    ]);
    final List<Work> works = await library.workDao.all();
    final CommandCatalog catalog =
        await CommandCatalog.of(library.database, works);

    expect(
      catalog.search('lantern').map((CommandItem i) => i.label),
      contains('The Lantern Keeper'),
    );
    expect(
      catalog.search('penny').map((CommandItem i) => i.label),
      contains('The Lantern Keeper'),
    );
    expect(catalog.search('zzzz'), isEmpty);
  });

  test('actions come before fics for the same word', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insert(fic(1, 'Open Settings'));
    final CommandCatalog catalog =
        await CommandCatalog.of(library.database, await library.workDao.all());
    final List<CommandItem> found = catalog.search('settings');
    expect(found.first.kind, CommandKind.action);
    expect(found.map((CommandItem i) => i.kind), contains(CommandKind.fic));
  });

  test('the recent actions come first, then the rest', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final CommandRecents recents = CommandRecents(library.database);
    await recents.remember('open-settings');
    await recents.remember('open-search');
    final CommandCatalog catalog =
        await CommandCatalog.of(library.database, const <Work>[]);

    final List<CommandItem> idle = catalog.idle;
    expect(idle.take(2).map((CommandItem i) => i.id),
        <String>['open-search', 'open-settings']);
    expect(idle.map((CommandItem i) => i.id).toSet().length, idle.length,
        reason: 'the same action never appears twice');
  });

  test('the recent list is short and has no repeats', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final CommandRecents recents = CommandRecents(library.database);
    for (final String id in <String>[
      'a',
      'b',
      'c',
      'a',
      'd',
      'e',
      'f',
      'g',
    ]) {
      await recents.remember(id);
    }
    final List<String> kept = await recents.read();
    expect(kept.length, CommandRecents.keep);
    expect(kept.first, 'g');
    expect(kept.toSet().length, kept.length);
    await recents.clear();
    expect(await recents.read(), isEmpty);
  });
}
