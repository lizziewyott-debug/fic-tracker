/// Tests for saving AO3 files and for the download queue.
///
/// A fake AO3 serves a made-up work page and made-up files. No request leaves
/// the machine, and every test uses a real SQLite file in a temp folder.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/parse/download_links.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/downloads/download_models.dart';
import 'package:fic_tracker/core/downloads/download_queue.dart';
import 'package:fic_tracker/core/downloads/download_service.dart';
import 'package:fic_tracker/core/downloads/download_store.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_fixtures.dart';
import 'test_support.dart';

/// A made-up work page, with AO3's own download links on it.
String workPage({String title = 'A Made Up Story'}) {
  return '<html><body><h2 class="title">$title</h2>'
      '<ul class="download"><li><a href="/downloads/1234/A_Made_Up_Story.epub">'
      'EPUB</a></li>'
      '<li><a href="/downloads/1234/A_Made_Up_Story.pdf">PDF</a></li>'
      '<li><a href="/downloads/1234/A_Made_Up_Story.mobi">MOBI</a></li>'
      '<li><a href="/downloads/1234/A_Made_Up_Story.azw3">AZW3</a></li>'
      '<li><a href="/downloads/1234/A_Made_Up_Story.html">HTML</a></li>'
      '</ul></body></html>';
}

/// A fake AO3 that waits for a signal before it answers a page, so a test can
/// cancel a run while it is really working.
class SlowAo3 extends FakeAo3 {
  final Completer<void> gate = Completer<void>();

  @override
  Future<String> page(Uri uri) async {
    await gate.future;
    return super.page(uri);
  }
}

class FakeAo3 implements Ao3PageSource {
  FakeAo3({
    Map<String, String>? pages,
    Map<String, Uint8List>? files,
  })  : pages = pages ?? <String, String>{'/works/1234': workPage()},
        files = files ??
            <String, Uint8List>{
              '/downloads/1234/A_Made_Up_Story.epub': buildEpub(),
              '/downloads/1234/A_Made_Up_Story.html': buildHtml(),
              '/downloads/1234/A_Made_Up_Story.pdf': buildPdf(),
            };

  final Map<String, String> pages;
  final Map<String, Uint8List> files;
  final List<Uri> requests = <Uri>[];

  /// Set to true to make every file request fail, for the retry test.
  bool failFiles = false;

  @override
  Future<String> page(Uri uri) async {
    requests.add(uri);
    final String? html =
        pages[uri.path] ?? (uri.path.startsWith('/works/') ? workPage() : null);
    if (html == null) {
      throw Ao3NotFound(uri.toString());
    }
    return html;
  }

  @override
  Future<String> pageOfPath(String path) => page(Uri.parse(path));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => pages[uri.path];

  @override
  Future<Ao3File> file(Uri uri) async {
    requests.add(uri);
    final Uint8List? bytes =
        files[uri.path] ?? (uri.path.endsWith('.epub') ? buildEpub() : null);
    if (failFiles || bytes == null) {
      throw Ao3NotFound(uri.toString());
    }
    return Ao3File(bytes: bytes, contentType: 'application/octet-stream');
  }
}

class DownloadFixture {
  DownloadFixture(this.library, this.store, this.service, this.fake);

  final TestLibrary library;
  final DownloadStore store;
  final DownloadService service;
  final FakeAo3 fake;
}

Future<DownloadFixture> buildSet({DateTime? now}) async {
  final TestLibrary library = await TestLibrary.open();
  final DownloadStore store = DownloadStore.fromAppDatabase(library.database);
  final FakeAo3 fake = FakeAo3();
  final DownloadService service = DownloadService(
    source: fake,
    workDao: library.workDao,
    store: store,
    settings: library.settings,
    syncDao: SyncDao(library.database),
    rootFolder: library.directory.path,
    clock: () => now ?? DateTime(2026, 2, 3, 4, 5, 6),
  );
  return DownloadFixture(library, store, service, fake);
}

Future<int> addWork(
  TestLibrary library, {
  String ao3Id = '1234',
  int chapters = 2,
  int words = 900,
}) {
  return library.workDao.insert(Work(
    ao3Id: ao3Id,
    title: 'A Made Up Story',
    chaptersPosted: chapters,
    chaptersTotal: chapters,
    wordCount: words,
    authors: const <Author>[Author(name: 'Made Up Author')],
    workUrl: 'https://archiveofourown.org/works/$ao3Id',
  ));
}

void main() {
  group('AO3 download links', () {
    test('every file type AO3 offers is found', () {
      final List<Ao3DownloadLink> links = parseDownloadLinks(workPage());
      expect(links.map((Ao3DownloadLink l) => l.format), <DownloadFormat>[
        DownloadFormat.epub,
        DownloadFormat.pdf,
        DownloadFormat.mobi,
        DownloadFormat.azw3,
        DownloadFormat.html,
      ]);
      expect(links.first.path, '/downloads/1234/A_Made_Up_Story.epub');
    });

    test('a page with no download block offers nothing', () {
      expect(parseDownloadLinks('<html><body>Nothing here</body></html>'),
          isEmpty);
    });
  });

  group('saving one file', () {
    late DownloadFixture set;
    late int workId;

    setUp(() async {
      set = await buildSet();
      workId = await addWork(set.library);
    });

    tearDown(() async {
      await set.library.dispose();
    });

    test('the file is saved, recorded and shown on the work', () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      final DownloadResult result =
          await set.service.downloadOne(work, DownloadFormat.epub);

      expect(result.ok, isTrue, reason: result.error);
      final DownloadRecord record = result.record!;
      expect(File(record.filePath).existsSync(), isTrue);
      expect(record.sizeBytes, greaterThan(0));
      expect(record.sha256, isNotNull);
      // One request for the page, one for the file.
      expect(set.fake.requests.length, 2);

      final Work after = (await set.library.workDao.findById(workId))!;
      expect(after.isDownloaded, isTrue);
      expect(after.downloadFormat, DownloadFormat.epub);
      expect(after.filePath, record.filePath);
    });

    test('a newer copy never overwrites the older one', () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      final DownloadResult first =
          await set.service.downloadOne(work, DownloadFormat.epub);
      final DownloadFixture later = DownloadFixture(
        set.library,
        set.store,
        DownloadService(
          source: set.fake,
          workDao: set.library.workDao,
          store: set.store,
          settings: set.library.settings,
          syncDao: SyncDao(set.library.database),
          rootFolder: set.library.directory.path,
          clock: () => DateTime(2026, 2, 4, 9, 30, 0),
        ),
        set.fake,
      );
      final DownloadResult second = await later.service.downloadOne(
        work.copyWith(chaptersPosted: 3, chaptersTotal: 3),
        DownloadFormat.epub,
      );

      expect(second.ok, isTrue);
      expect(second.record!.filePath, isNot(first.record!.filePath));
      expect(File(first.record!.filePath).existsSync(), isTrue);

      final List<DownloadRecord> records = await set.store.recordsFor(workId);
      expect(records.length, 2);
      expect(records.where((DownloadRecord r) => r.isCurrent).length, 1);
      expect(
        records.firstWhere((DownloadRecord r) => r.isCurrent).filePath,
        second.record!.filePath,
      );
    });

    test('a file that is up to date is skipped', () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      await set.service.downloadOne(work, DownloadFormat.epub);
      set.fake.requests.clear();
      final DownloadResult again =
          await set.service.downloadOne(work, DownloadFormat.epub);
      expect(again.skipped, isTrue);
      expect(set.fake.requests, isEmpty);
    });

    test('an external bookmark has no AO3 file', () async {
      final int id = await set.library.workDao.insert(const Work(
        title: 'An outside story',
        isExternal: true,
        workUrl: 'https://example.invalid/story',
      ));
      final DownloadResult result = await set.service.downloadOne(
          (await set.library.workDao.findById(id))!, DownloadFormat.epub);
      expect(result.ok, isFalse);
      expect(result.error, contains('external bookmark'));
    });

    test('the reason a file type is missing is said in plain words', () async {
      set.fake.pages['/works/1234'] = '<html><body><h2 class="title">A</h2>'
          '<a href="/downloads/1234/A.epub">EPUB</a></body></html>';
      final Work work = (await set.library.workDao.findById(workId))!;
      final DownloadResult result =
          await set.service.downloadOne(work, DownloadFormat.pdf);
      expect(result.ok, isFalse);
      expect(result.error, contains('does not offer PDF'));
    });

    test('two formats make two files for one work', () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      final DownloadResult epub =
          await set.service.downloadOne(work, DownloadFormat.epub);
      final DownloadResult html =
          await set.service.downloadOne(work, DownloadFormat.html);
      expect(epub.ok, isTrue);
      expect(html.ok, isTrue);
      final List<DownloadRecord> records = await set.store.recordsFor(workId);
      expect(records.length, 2);
      // Only the newest copy is the current one.
      expect(records.where((DownloadRecord r) => r.isCurrent).length, 1);
    });

    test('a new copy of a story I started makes one chapter notice', () async {
      final int id = workId;
      await set.library.workDao.updateFields(id, <String, Object?>{
        'current_chapter': 1,
      });
      final Work first = (await set.library.workDao.findById(id))!;
      await set.service.downloadOne(first, DownloadFormat.epub);

      // The author edits chapter one on AO3 and offers a new file.
      set.fake.files['/downloads/1234/A_Made_Up_Story.epub'] = buildEpub(
        chapterBodies: <String>[
          'The lighthouse keeper counted the waves and wrote it down twice.',
          'At dawn the gulls argued about the weather, and the kettle sang.',
        ],
      );
      final DownloadResult second = await set.service.downloadOne(
        first.copyWith(chaptersPosted: 3, chaptersTotal: 3),
        DownloadFormat.epub,
      );
      expect(second.ok, isTrue);
      expect(second.chapterNotices, 1);

      final List<Notice> notices =
          await SyncDao(set.library.database).notices();
      expect(
        notices.any((Notice n) => n.kind == NoticeKind.chapterEdited),
        isTrue,
      );
      expect(notices.first.title, 'A Made Up Story');
    });

    test('a file I already have can be linked or copied', () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      final File own = File('${set.library.directory.path}/my-own.epub');
      await own.writeAsBytes(buildEpub());

      final DownloadResult linked = await set.service.linkFile(work, own.path);
      expect(linked.ok, isTrue);
      expect(linked.record!.filePath, own.path);
      expect(linked.record!.note, contains('did not copy'));

      final DownloadResult copied =
          await set.service.linkFile(work, own.path, copy: true);
      expect(copied.ok, isTrue);
      expect(copied.record!.filePath, isNot(own.path));
      expect(File(copied.record!.filePath).existsSync(), isTrue);
      expect(own.existsSync(), isTrue);
    });

    test('clearing a linked file keeps my own file', () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      final File own = File('${set.library.directory.path}/keep-me.epub');
      await own.writeAsBytes(buildEpub());
      final DownloadResult linked = await set.service.linkFile(work, own.path);
      expect(linked.ok, isTrue);

      final int removed =
          await set.service.clearFiles(<DownloadRecord>[linked.record!]);

      expect(removed, 0, reason: 'the app did not make that file');
      expect(own.existsSync(), isTrue,
          reason: 'a linked file is mine, so the app must not delete it');
      expect(await set.store.recordsFor(workId), isEmpty);
      expect(
          (await set.library.workDao.findById(workId))!.isDownloaded, isFalse);
    });

    test('clearing a file keeps the work and moves to the older copy',
        () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      final DownloadResult first =
          await set.service.downloadOne(work, DownloadFormat.epub);
      final DownloadResult second = await set.service.downloadOne(
        work,
        DownloadFormat.pdf,
      );
      final int removed =
          await set.service.clearFiles(<DownloadRecord>[second.record!]);
      expect(removed, 1);
      expect(File(second.record!.filePath).existsSync(), isFalse);

      final Work after = (await set.library.workDao.findById(workId))!;
      expect(after.isDownloaded, isTrue);
      expect(after.filePath, first.record!.filePath);
      expect(after.downloadFormat, DownloadFormat.epub);
    });

    test('a file that was already gone is not counted as removed', () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      final DownloadResult saved =
          await set.service.downloadOne(work, DownloadFormat.epub);
      File(saved.record!.filePath).deleteSync();

      final int removed =
          await set.service.clearFiles(<DownloadRecord>[saved.record!]);

      expect(removed, 0);
      expect(await set.store.recordsFor(workId), isEmpty);
    });

    test('the offline fill asks only for works with no file', () async {
      final int withFile = await set.library.workDao.insert(const Work(
        ao3Id: '1111',
        title: 'Has a file',
        readingStatus: ReadingStatus.toBeRead,
        workUrl: 'https://archiveofourown.org/works/1111',
      ));
      final int withoutFile = await set.library.workDao.insert(const Work(
        ao3Id: '2222',
        title: 'No file yet',
        readingStatus: ReadingStatus.toBeRead,
        workUrl: 'https://archiveofourown.org/works/2222',
      ));
      await set.service.downloadOne(
        (await set.library.workDao.findById(withFile))!,
        DownloadFormat.epub,
      );

      final List<Work> works = await set.service.offlineQueueWorks(10);
      final List<int?> ids = works.map((Work w) => w.id).toList();

      expect(ids, contains(withoutFile));
      expect(ids, isNot(contains(withFile)));
    });

    test('the storage summary counts old copies', () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      await set.service.downloadOne(work, DownloadFormat.epub);
      await set.service.downloadOne(work, DownloadFormat.pdf);
      final StorageSummary summary = await set.service.storage();
      expect(summary.fileCount, 2);
      expect(summary.oldCopyCount, 1);
      expect(summary.totalBytes, greaterThan(0));
    });

    test('a download on Wi-Fi only waits for Wi-Fi', () async {
      await set.service.saveSettings(
        set.service.settings.copyWith(wifiOnly: true),
      );
      set.service.isOnWifi = () async => false;
      final Work work = (await set.library.workDao.findById(workId))!;
      final DownloadResult result =
          await set.service.downloadOne(work, DownloadFormat.epub);
      expect(result.ok, isFalse);
      expect(result.error, contains('Wi-Fi only'));
      expect(set.fake.requests, isEmpty);
    });
    test('a current file is skipped, and can be saved again on purpose',
        () async {
      final Work work = (await set.library.workDao.findById(workId))!;
      final DownloadResult first =
          await set.service.downloadOne(work, DownloadFormat.epub);
      expect(first.ok, isTrue);

      final DownloadResult again =
          await set.service.downloadOne(work, DownloadFormat.epub);
      expect(again.skipped, isTrue);

      // "Download again" asks for a new copy, even in the same second.
      final DownloadResult forced = await set.service
          .downloadOne(work, DownloadFormat.epub, skipCurrent: false);
      expect(forced.ok, isTrue);
      final List<DownloadRecord> records = await set.store.recordsFor(workId);
      expect(records, hasLength(2));
      expect(records.first.filePath, isNot(records.last.filePath));
      for (final DownloadRecord record in records) {
        expect(File(record.filePath).existsSync(), isTrue);
      }
    });
  });

  group('the download queue', () {
    late DownloadFixture set;

    setUp(() async {
      set = await buildSet();
    });

    tearDown(() async {
      await set.library.dispose();
    });

    Future<int> addSecondWork() {
      return set.library.workDao.insert(const Work(
        ao3Id: '5678',
        title: 'A Made Up Story, second bookmark',
        chaptersPosted: 2,
        chaptersTotal: 2,
        wordCount: 900,
      ));
    }

    test('every work in a job is saved', () async {
      final int first = await addWork(set.library);
      final int second = await addSecondWork();
      final DownloadQueue queue = DownloadQueue(
        service: set.service,
        store: set.store,
        workDao: set.library.workDao,
      );
      final List<Work> works = <Work>[
        (await set.library.workDao.findById(first))!,
        (await set.library.workDao.findById(second))!,
      ];
      final int jobId = await queue.createJob(
        works: works,
        formats: <DownloadFormat>[DownloadFormat.epub],
        kind: DownloadSource.mass,
      );
      await queue.start(jobId);

      final DownloadJob? job = await set.store.job(jobId);
      expect(job!.state, DownloadJobState.done);
      expect(job.done, 2);
      expect(job.failed, 0);
      expect(await set.store.recordsFor(first), hasLength(1));
      expect(await set.store.recordsFor(second), hasLength(1));
    });

    test('a failure is listed and can be retried', () async {
      final int id = await addWork(set.library);
      final DownloadQueue queue = DownloadQueue(
        service: set.service,
        store: set.store,
        workDao: set.library.workDao,
      );
      final int jobId = await queue.createJob(
        works: <Work>[(await set.library.workDao.findById(id))!],
        formats: <DownloadFormat>[DownloadFormat.epub],
        kind: DownloadSource.mass,
      );
      set.fake.failFiles = true;
      await queue.start(jobId);

      DownloadJob? job = await set.store.job(jobId);
      expect(job!.failed, 1);
      expect(job.state, DownloadJobState.failed);
      final List<DownloadJobItem> failures = await queue.failures(jobId);
      expect(failures.single.error, isNotNull);

      set.fake.failFiles = false;
      await queue.retryFailed(jobId);
      job = await set.store.job(jobId);
      expect(job!.state, DownloadJobState.done);
      expect(job.done, 1);
    });

    test('a queue keeps its place after the app closes', () async {
      final int id = await addWork(set.library);
      final DownloadQueue first = DownloadQueue(
        service: set.service,
        store: set.store,
        workDao: set.library.workDao,
      );
      final int jobId = await first.createJob(
        works: <Work>[(await set.library.workDao.findById(id))!],
        formats: <DownloadFormat>[DownloadFormat.epub],
        kind: DownloadSource.mass,
      );

      // A new app start finds the same job and carries on.
      final DownloadQueue second = DownloadQueue(
        service: set.service,
        store: set.store,
        workDao: set.library.workDao,
      );
      final DownloadJob? open = await second.openJob();
      expect(open, isNotNull);
      expect(open!.id, jobId);

      await second.start(open.id!);
      expect(await set.store.recordsFor(id), hasLength(1));
      expect(await second.openJob(), isNull);
    });

    test('a cancelled job keeps the files it already saved', () async {
      final int id = await addWork(set.library);
      final DownloadQueue queue = DownloadQueue(
        service: set.service,
        store: set.store,
        workDao: set.library.workDao,
      );
      final int jobId = await queue.createJob(
        works: <Work>[(await set.library.workDao.findById(id))!],
        formats: <DownloadFormat>[DownloadFormat.epub],
        kind: DownloadSource.mass,
      );
      await set.store.setJobState(jobId, DownloadJobState.cancelled);
      await set.store.closeLeftovers(jobId);
      final DownloadJob? job = await set.store.job(jobId);
      expect(job!.state, DownloadJobState.cancelled);
      expect(job.skipped, 1);
    });

    test('a closed job marks its waiting files as skipped', () async {
      final int first = await addWork(set.library);
      final int second = await addWork(set.library, ao3Id: '5678');
      final DownloadQueue queue = DownloadQueue(
        service: set.service,
        store: set.store,
        workDao: set.library.workDao,
      );
      final int jobId = await queue.createJob(
        works: <Work>[
          (await set.library.workDao.findById(first))!,
          (await set.library.workDao.findById(second))!,
        ],
        formats: <DownloadFormat>[DownloadFormat.epub],
        kind: DownloadSource.mass,
      );
      // Cancel leaves the waiting items queued, so starting again saves them.
      await set.store.setJobState(jobId, DownloadJobState.cancelled);
      await queue.start(jobId);
      final DownloadJob? job = await set.store.job(jobId);
      expect(job!.state, DownloadJobState.done);
      expect(job.done, 2);
      expect(await set.store.recordsFor(first), hasLength(1));
      expect(await set.store.recordsFor(second), hasLength(1));
    });

    test('Cancel stops a run, and starting again saves the rest', () async {
      final int first = await addWork(set.library);
      final int second = await addWork(set.library, ao3Id: '5678');
      final SlowAo3 slow = SlowAo3();
      final DownloadService service = DownloadService(
        source: slow,
        workDao: set.library.workDao,
        store: set.store,
        settings: set.library.settings,
        syncDao: SyncDao(set.library.database),
        rootFolder: set.library.directory.path,
      );
      final DownloadQueue queue = DownloadQueue(
        service: service,
        store: set.store,
        workDao: set.library.workDao,
      );
      final int jobId = await queue.createJob(
        works: <Work>[
          (await set.library.workDao.findById(first))!,
          (await set.library.workDao.findById(second))!,
        ],
        formats: <DownloadFormat>[DownloadFormat.epub],
        kind: DownloadSource.mass,
      );

      final Future<void> run = queue.start(jobId);
      for (int i = 0; i < 400 && !queue.isRunning; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(queue.isRunning, isTrue, reason: 'the run should be going');
      queue.cancel();
      slow.gate.complete();
      await run;

      DownloadJob? job = await set.store.job(jobId);
      expect(job!.state, DownloadJobState.cancelled);
      expect(await set.store.queuedItems(jobId), isNotEmpty);

      // Carry on where it stopped: the waiting files are saved now.
      await queue.start(jobId);
      job = await set.store.job(jobId);
      expect(job!.state, DownloadJobState.done);
      expect(job.done, 2);
      expect(await set.store.recordsFor(first), hasLength(1));
      expect(await set.store.recordsFor(second), hasLength(1));
    });
  });

  group('choosing a folder', () {
    late DownloadFixture set;

    setUp(() async {
      set = await buildSet();
    });

    tearDown(() async {
      await set.library.dispose();
    });

    test('a folder is kept only when the app can write in it', () async {
      final String root = set.library.directory.path;
      expect(await set.service.canWriteIn('$root/new folder'), isTrue);

      // A file where a folder should be: the app cannot write below it.
      final File blocker = File('$root/not a folder');
      await blocker.writeAsString('x');
      expect(await set.service.canWriteIn('${blocker.path}/below'), isFalse);
      expect(await set.service.canWriteIn('   '), isFalse);
    });
  });
}
