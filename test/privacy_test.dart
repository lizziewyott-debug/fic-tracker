/// Stage 11: hiding works, spoiler control, the help search and the erase.
library;

import 'dart:io';

import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/help/faq.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/core/safety/block_filter.dart';
import 'package:fic_tracker/core/safety/wipe.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

Work _work({int? id, String title = 'A work', String author = 'someone'}) =>
    Work(
      id: id,
      ao3Id: '1',
      title: title,
      authors: <Author>[Author(name: author)],
      tags: <Tag>[const Tag(name: 'Fluff', kind: TagKind.freeform)],
    );

void main() {
  test('a blocked author or tag hides the work, and showing brings it back',
      () async {
    final Work one = _work(title: 'One', author: 'Beta');
    final Work two = _work(title: 'Two', author: 'Gamma');

    const BlockFilter byAuthor = BlockFilter(authors: <String>{'beta'});
    expect(byAuthor.isBlocked(one), isTrue);
    expect(byAuthor.isBlocked(two), isFalse);
    expect(byAuthor.apply(<Work>[one, two]).length, 1);
    expect(byAuthor.countHidden(<Work>[one, two]), 1);

    const BlockFilter byTag = BlockFilter(tags: <String>{'fluff'});
    expect(byTag.isBlocked(two), isTrue);

    const BlockFilter shown =
        BlockFilter(authors: <String>{'beta'}, showBlocked: true);
    expect(shown.isBlocked(one), isFalse);
    expect(shown.apply(<Work>[one, two]).length, 2);
  });

  test('spoilers hide tags only for works I have not started', () {
    bool hide(ReadingStatus status, bool revealed) =>
        hideForSpoilers(spoilersOn: true, status: status, revealed: revealed);

    expect(hide(ReadingStatus.unread, false), isTrue);
    expect(hide(ReadingStatus.toBeRead, false), isTrue);
    expect(hide(ReadingStatus.unread, true), isFalse);
    expect(hide(ReadingStatus.reading, false), isFalse);
    expect(hide(ReadingStatus.read, false), isFalse);
    expect(
        hideForSpoilers(
            spoilersOn: false, status: ReadingStatus.unread, revealed: false),
        isFalse);
  });

  test('a hidden bookmark tag stays apart from a work tag with the same name',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final OrgStore org = OrgStore(library.database, library.workDao);

    const Work workTagWork = Work(
      title: 'Work tag fic',
      tags: <Tag>[Tag(name: 'shared', kind: TagKind.freeform)],
    );
    const Work bookmarkTagWork = Work(
      title: 'Bookmark tag fic',
      tags: <Tag>[Tag(name: 'shared', kind: TagKind.bookmark)],
    );

    await org.block('bookmark_tag', 'shared');
    expect((await org.blockFilter()).bookmarkTags, contains('shared'));
    expect((await org.blockFilter()).tags, isEmpty);
    expect(org.isBlocked(workTagWork, tags: <String>{'shared'}), isTrue);
    expect(org.isBlocked(bookmarkTagWork, tags: <String>{'shared'}), isFalse);
    expect(
      org.isBlocked(bookmarkTagWork, bookmarkTags: <String>{'shared'}),
      isTrue,
    );
    expect(
      org.isBlocked(workTagWork, bookmarkTags: <String>{'shared'}),
      isFalse,
    );

    const BlockFilter filter = BlockFilter(bookmarkTags: <String>{'shared'});
    expect(filter.isBlocked(workTagWork), isFalse);
    expect(filter.isBlocked(bookmarkTagWork), isTrue);
    expect(
        const BlockFilter(tags: <String>{'shared'}).isBlocked(bookmarkTagWork),
        isFalse);

    await org.unblock('bookmark_tag', 'shared');
    expect((await org.blockFilter()).bookmarkTags, isEmpty);
  });

  test('the switches are saved and the block list reads back', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final OrgStore org = OrgStore(library.database, library.workDao);

    expect(await org.showBlocked(), isFalse);
    expect(await org.spoilersOn(), isFalse);

    await org.setShowBlocked(true);
    await org.setSpoilers(true);
    await org.block('author', 'Beta');
    await org.block('tag', 'Fluff');

    expect(await org.showBlocked(), isTrue);
    expect(await org.spoilersOn(), isTrue);
    final BlockFilter filter = await org.blockFilter();
    expect(filter.authors, contains('Beta'));
    expect(filter.tags, contains('Fluff'));
    expect(filter.isBlocked(_work(author: 'Beta')), isFalse,
        reason: 'showing hidden works is on, so nothing is hidden');

    await org.unblock('author', 'Beta');
    expect((await org.blockFilter()).authors, isEmpty);
  });

  test('the help search finds a topic and says nothing about a missing word',
      () {
    expect(searchHelp('').length, kHelpEntries.length);
    expect(searchHelp('kudos').single.topic, 'Safety');
    expect(searchHelp('sync').isNotEmpty, isTrue);
    expect(searchHelp('zzzznothing'), isEmpty);
  });

  test('the erase keeps one backup, clears the library and leaves AO3 alone',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(5, randomSeed: 7));

    final Directory backupsFolder =
        Directory(p.join(library.directory.path, 'backups'));
    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: backupsFolder,
    );
    final Directory downloads =
        Directory(p.join(library.directory.path, 'downloads'));
    downloads.createSync(recursive: true);
    File(p.join(downloads.path, 'story.html')).writeAsStringSync('<p>hi</p>');
    final File syncFile =
        File(p.join(library.directory.path, 'library.ficsync'))
          ..writeAsStringSync('x');

    final WipeResult result = await WipeService(
      database: library.database,
      backups: backups,
      rootFolder: library.directory.path,
    ).wipe();

    expect(result.keptBackup, isTrue);
    expect(File(result.backupPath).existsSync(), isTrue,
        reason: 'the one backup is kept so a mistake can be undone');
    expect(downloads.existsSync(), isFalse);
    expect(syncFile.existsSync(), isFalse);

    final int works =
        (await library.database.db.rawQuery('SELECT COUNT(*) AS n FROM works'))
            .first['n'] as int;
    expect(works, 0, reason: 'the library starts empty and open again');
    expect(library.database.isOpen, isTrue);
  });
}
