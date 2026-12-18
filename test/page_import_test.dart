/// One page from the built-in browser is imported, and progress is kept.
///
/// No network: the saved AO3 sample stands in for the page on screen.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/page_import/page_import_progress.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/sync/status_choice_store.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

String _read(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

/// A reader that must never be asked for a page: the screen has the page.
class _NeverAsked implements Ao3PageSource {
  int requests = 0;

  @override
  Future<String> page(Uri uri) async {
    requests++;
    throw Ao3NotFound(uri.toString());
  }

  @override
  Future<String> pageOfPath(String path) =>
      page(Uri.parse('${Ao3Urls.site}$path'));

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    requests++;
    return null;
  }

  @override
  Future<Ao3File> file(Uri uri) async {
    requests++;
    throw const Ao3NetworkError('A page import must not download.');
  }
}

class _NoSession implements SessionStore {
  @override
  Future<Ao3Session?> load() async => null;

  @override
  Future<void> save(Ao3Session session) async {}

  @override
  Future<void> clear() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late _NeverAsked source;
  late SyncService service;

  setUp(() async {
    library = await TestLibrary.open();
    source = _NeverAsked();
    service = SyncService(
      source: source,
      sessionStore: _NoSession(),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
    );
  });

  tearDown(() async {
    await library.dispose();
  });

  test('one page is imported with no request, and its count is kept', () async {
    final PageImportResult result = await service.importReadBookmarkPage(
      _read('success.html'),
      page: 1,
    );

    expect(result.seen, 1);
    expect(result.added, 1);
    expect(result.totalPages, 2);
    expect(source.requests, 0, reason: 'the screen already has the page');

    final List<Work> works = await library.workDao.list(const WorkQuery());
    expect(works.length, 1);
    expect(works.single.title, 'A Lantern in the Rain');
    expect(works.single.isDeletedOnAo3, isFalse);
  });

  test('an untagged page offers the status chooser, until I choose', () async {
    SyncOutcome? offered;
    service.onStatusChoice = (SyncOutcome outcome) => offered = outcome;

    await service.importReadBookmarkPage(_read('success.html'), page: 1);

    final Work work = (await library.workDao.list(const WorkQuery())).single;
    expect(work.readingStatus, ReadingStatus.pending);
    expect(offered?.untaggedWorkIds, <int>[work.id!]);

    // After I keep Pending, importing the page again does not offer it again.
    await rememberManualChoice(library.settings, <int>[work.id!]);
    offered = null;
    await service.importReadBookmarkPage(_read('success.html'), page: 1);
    expect(offered, isNull);

    // Unread set by hand also stays, and the page import does not offer it.
    await library.workDao.setReadingStatus(work.id!, ReadingStatus.unread);
    await rememberManualChoice(library.settings, <int>[work.id!]);
    offered = null;
    await service.importReadBookmarkPage(_read('success.html'), page: 1);
    expect((await library.workDao.findById(work.id!))!.readingStatus,
        ReadingStatus.unread);
    expect(offered, isNull);
  });

  test('the same page again keeps my note and adds nothing', () async {
    await service.importReadBookmarkPage(_read('success.html'), page: 1);
    final Work work = (await library.workDao.list(const WorkQuery())).single;
    await library.workDao.updateFields(
      work.id!,
      <String, Object?>{'notes': 'Keep this note'},
    );

    final PageImportResult again = await service.importReadBookmarkPage(
      _read('success.html'),
      page: 1,
    );

    expect(again.added, 0);
    final Work after = (await library.workDao.findById(work.id!))!;
    expect(after.notes, 'Keep this note');
  });

  test('a sign-in page says so and imports nothing', () async {
    await expectLater(
      service.importReadBookmarkPage(_read('sign_in.html'), page: 1),
      throwsA(isA<Ao3NeedsSignIn>()),
    );
    expect(await library.workDao.list(const WorkQuery()), isEmpty);
  });

  test('progress is saved and read back', () async {
    final PageImportStore store = PageImportStore(library.settings);
    await store.save(PageImportProgress(
      page: 3,
      totalPages: 12,
      imported: 55,
      updatedAt: DateTime(2026, 12, 13, 16),
    ));

    final PageImportProgress back = await store.load();
    expect(back.page, 3);
    expect(back.totalPages, 12);
    expect(back.imported, 55);

    await store.clear();
    expect((await store.load()).started, isFalse);
  });
}
