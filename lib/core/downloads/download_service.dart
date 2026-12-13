/// Saving AO3's own files, and keeping the library's download details right.
///
/// The rules from MASTER_PROMPT.md that this file enforces:
/// - only AO3's own EPUB, PDF, MOBI, AZW3 and HTML files are used, never a file
///   the app rebuilds;
/// - a new copy never overwrites an older one: every file gets its own name;
/// - one request at a time with at least 5 seconds between them, through the
///   same queue as the sync;
/// - nothing is sent to AO3 and nothing is posted.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../ao3/ao3_urls.dart';
import '../ao3/fetch/page_source.dart';
import '../ao3/parse/download_links.dart';
import '../db/dao/settings_dao.dart';
import '../db/dao/sync_dao.dart';
import '../db/dao/work_dao.dart';
import '../models/enums.dart';
import '../models/work.dart';
import '../models/work_query.dart';
import '../reader/book.dart';
import '../reader/book_opener.dart';
import '../sync/sync_models.dart';
import 'chapter_change_store.dart';
import 'chapter_diff.dart';
import 'download_models.dart';
import 'download_paths.dart';
import 'download_store.dart';

class DownloadService extends ChangeNotifier {
  DownloadService({
    required Ao3PageSource source,
    required WorkDao workDao,
    required DownloadStore store,
    required SettingsDao settings,
    required SyncDao syncDao,
    required String rootFolder,
    BookOpener opener = const BookOpener(),
    DateTime Function()? clock,
  })  : _source = source,
        _workDao = workDao,
        _store = store,
        _settingsDao = settings,
        _syncDao = syncDao,
        _rootFolder = rootFolder,
        _opener = opener,
        _clock = clock ?? DateTime.now;

  /// The settings table key. One line of JSON, so a backup keeps it.
  static const String settingsKey = 'downloads.settings';

  final Ao3PageSource _source;
  final WorkDao _workDao;
  final DownloadStore _store;
  final SettingsDao _settingsDao;
  final SyncDao _syncDao;
  final String _rootFolder;
  final BookOpener _opener;
  final DateTime Function() _clock;

  DownloadSettings _settings = const DownloadSettings();

  DownloadSettings get settings => _settings;

  /// Set at start-up, so this file needs no network plugin and tests need no
  /// network.
  Future<bool> Function()? isOnWifi;

  // --------------------------------------------------------------- settings

  Future<void> loadSettings() async {
    _settings = DownloadSettings.decode(await _settingsDao.read(settingsKey));
    notifyListeners();
  }

  Future<void> saveSettings(DownloadSettings value) async {
    _settings = value;
    await _settingsDao.write(settingsKey, value.encode());
    notifyListeners();
  }

  /// The folder my files go in.
  Directory folder() =>
      DownloadPaths.resolve(root: _rootFolder, chosen: _settings.folder);

  /// True when a file can really be written in [path].
  ///
  /// On Android a folder chosen with the system picker may be a place the app
  /// cannot write to. This tries it, so the screen can say so at once instead of
  /// failing later with a message about a file.
  Future<bool> canWriteIn(String path) async {
    final String clean = path.trim();
    if (clean.isEmpty) {
      return false;
    }
    final Directory probe = Directory(clean);
    File? test;
    try {
      await probe.create(recursive: true);
      test = File(p.join(probe.path, '.fic-tracker-write-test'));
      await test.writeAsString('ok', flush: true);
      return true;
    } on Object {
      return false;
    } finally {
      try {
        if (test != null && await test.exists()) {
          await test.delete();
        }
      } on Object {
        // A leftover test file is not worth a message.
      }
    }
  }

  // -------------------------------------------------------------- one story

  /// Saves one file for one work.
  ///
  /// Returns a result with a plain reason when AO3 does not offer the file or
  /// the request fails. Nothing is thrown for a normal problem, so a queue can
  /// carry on with the next work.
  Future<DownloadResult> downloadOne(
    Work work,
    DownloadFormat format, {
    String? folder,
    bool skipCurrent = true,
    DownloadSource reason = DownloadSource.single,
  }) async {
    final int? workId = work.id;
    if (workId == null) {
      return DownloadResult(
        workId: 0,
        format: format,
        error: 'This work is not saved in your library yet.',
      );
    }
    final String? ao3Id = work.ao3Id;
    if (ao3Id == null || ao3Id.isEmpty) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: work.isExternal
            ? 'This is an external bookmark, so AO3 has no file for it.'
            : 'This work has no AO3 link, so there is nothing to download.',
      );
    }

    final Future<bool> Function()? wifiCheck = isOnWifi;
    if (_settings.wifiOnly && wifiCheck != null && !await wifiCheck()) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'Fic Tracker is set to download on Wi-Fi only, and this device '
            'is not on Wi-Fi.',
      );
    }

    final DownloadRecord? current = await _store.currentFor(workId);
    if (skipCurrent &&
        current != null &&
        current.format == format &&
        await File(current.filePath).exists() &&
        !_looksOutdated(work, current)) {
      return DownloadResult(
        workId: workId,
        format: format,
        record: current,
        skipped: true,
      );
    }

    final List<Ao3DownloadLink> links;
    try {
      final String page = await _source.page(Ao3Urls.workPage(ao3Id));
      links = parseDownloadLinks(page);
    } on Ao3NeedsSignIn {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'AO3 asked for a sign-in. Please sign in again, then try.',
      );
    } on Ao3RateLimited catch (error) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'AO3 asked the app to slow down. Try again in about '
            '${_waitText(error.retryAfter)}.',
      );
    } on Ao3NotFound {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'AO3 no longer shows this work, so there is no file to save. '
            'The work stays in your library.',
      );
    } on Ao3NetworkError catch (error) {
      return DownloadResult(
          workId: workId, format: format, error: error.message);
    } on Object catch (error) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'Something went wrong while asking AO3 for this work: $error',
      );
    }

    Ao3DownloadLink? link;
    for (final Ao3DownloadLink candidate in links) {
      if (candidate.format == format) {
        link = candidate;
      }
    }
    if (link == null) {
      final String offered = links.isEmpty
          ? 'AO3 offers no file for this work. It may be a work that needs a '
              'signed-in account, or one AO3 no longer hosts.'
          : 'AO3 does not offer ${format.label} for this work. It offers '
              '${links.map((Ao3DownloadLink l) => l.format.label).join(', ')}.';
      return DownloadResult(workId: workId, format: format, error: offered);
    }

    final Ao3File file;
    try {
      file = await _source.file(Uri.parse(Ao3Urls.absolute(link.path)));
    } on Ao3NeedsSignIn {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'AO3 asked for a sign-in before it sent the file.',
      );
    } on Ao3RateLimited catch (error) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'AO3 asked the app to slow down. Try again in about '
            '${_waitText(error.retryAfter)}.',
      );
    } on Ao3NotFound {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'AO3 no longer has this file.',
      );
    } on Ao3NetworkError catch (error) {
      return DownloadResult(
          workId: workId, format: format, error: error.message);
    } on Object catch (error) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'Something went wrong while asking AO3 for this file: $error',
      );
    }

    if (file.length == 0) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'AO3 sent an empty file.',
      );
    }
    if (_looksLikeSignInPage(file.bytes)) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'AO3 sent its sign-in page instead of the file. Please sign in '
            'again, then try.',
      );
    }

    final DateTime at = _clock();
    final Directory base = _folderDirectory(folder);
    final Directory workFolder = DownloadPaths.workFolder(
      base,
      DownloadPaths.workKey(ao3Id: ao3Id, workId: workId),
    );

    DownloadRecord record;
    try {
      await workFolder.create(recursive: true);
      final String path = _freePath(
        workFolder.path,
        DownloadPaths.fileName(title: work.title, format: format, at: at),
      );
      await File(path).writeAsBytes(file.bytes, flush: true);
      record = DownloadRecord(
        workId: workId,
        filePath: path,
        format: format,
        sizeBytes: file.length,
        downloadedAt: at,
        sha256: sha256.convert(file.bytes).toString(),
        chaptersAtDownload: work.chaptersPosted,
        wordsAtDownload: work.wordCount,
      );
    } on FileSystemException catch (error) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'The file could not be saved: ${error.message}. '
            'Choose another download folder in Settings.',
      );
    } on Object catch (error) {
      return DownloadResult(
        workId: workId,
        format: format,
        error: 'The file could not be saved: $error',
      );
    }

    final int recordId = await _store.addNewest(record);
    record = record.copyWith(id: recordId);
    await _workDao.updateFields(workId, <String, Object?>{
      'is_downloaded': 1,
      'download_format': format.name,
      'downloaded_at': at.millisecondsSinceEpoch,
      'file_path': record.filePath,
    });

    final int notices = await watchChapters(work, record);

    if (reason == DownloadSource.autoNew ||
        reason == DownloadSource.autoUpdated) {
      await _settingsDao.write(
          'downloads.lastAutoAt', at.toUtc().toIso8601String());
    }
    return DownloadResult(
      workId: workId,
      format: format,
      record: record,
      chapterNotices: notices,
    );
  }

  Directory _folderDirectory(String? chosen) {
    final String clean = (chosen ?? '').trim();
    if (clean.isEmpty) {
      return DownloadPaths.resolve(root: _rootFolder, chosen: _settings.folder);
    }
    return Directory(clean);
  }

  // ------------------------------------------------------- chapters I read

  /// Compares the chapters in a new copy with the ones I saw before.
  ///
  /// Only chapters I have read are watched, and only a fingerprint is kept. A
  /// changed or missing chapter makes one notice; the file itself is untouched.
  Future<int> watchChapters(Work work, DownloadRecord record) async {
    final int? workId = work.id;
    if (workId == null) {
      return 0;
    }
    BookDocument book;
    try {
      book = await _opener.openFile(record.filePath, format: record.format);
    } on BookOpenException {
      return 0;
    } on Object {
      return 0;
    }

    final Map<int, ChapterSnapshot> previous = await _store.snapshotsOf(workId);
    final List<DownloadRecord> records = await _store.recordsFor(workId);
    DownloadRecord? older;
    for (final DownloadRecord item in records) {
      if (item.id != record.id) {
        older = item;
        break;
      }
    }
    final int readUpTo = work.currentChapter ?? 0;
    final Set<int> seen = <int>{};
    int notices = 0;

    for (int index = 0; index < book.chapters.length; index++) {
      final BookChapter chapter = book.chapters[index];
      final String fingerprint = sha256
          .convert(utf8.encode('${chapter.title}\u0000${chapter.text}'))
          .toString();
      seen.add(index);
      final ChapterSnapshot? before = previous[index];
      if (before != null && before.fingerprint != fingerprint) {
        if (readUpTo > 0 && index < readUpTo) {
          if (await _addNotice(
            kind: NoticeKind.chapterEdited,
            workId: workId,
            title: work.title,
            detail: 'Chapter ${index + 1}',
          )) {
            notices++;
          }
        }
        await _store.saveSnapshot(ChapterSnapshot(
          workId: workId,
          chapterIndex: index,
          fingerprint: fingerprint,
          title: chapter.title,
          words: chapter.wordCount,
        ));
      } else if (before == null) {
        await _store.saveSnapshot(ChapterSnapshot(
          workId: workId,
          chapterIndex: index,
          fingerprint: fingerprint,
          title: chapter.title,
          words: chapter.wordCount,
        ));
      }
    }

    for (final int index in previous.keys) {
      if (seen.contains(index)) {
        continue;
      }
      if (readUpTo > 0 && index < readUpTo) {
        if (await _addNotice(
          kind: NoticeKind.chapterRemoved,
          workId: workId,
          title: work.title,
          detail: 'Chapter ${index + 1}',
        )) {
          notices++;
        }
      }
      await _store.deleteSnapshot(workId, index);
    }

    // Keep what changed between my old copy and the new one. The old file stays
    // where it is; only the comparison is saved.
    if (older != null) {
      try {
        final BookDocument oldBook =
            await _opener.openFile(older.filePath, format: older.format);
        final List<ChapterChange> changes =
            const ChapterDiffer().compare(oldBook.chapters, book.chapters);
        await ChapterChangeStore(_store.database).replace(workId, changes);
      } on Object {
        // An old file that cannot be opened only means no comparison. The new
        // copy and the notices above are already safe.
      }
    }
    return notices;
  }

  Future<bool> _addNotice({
    required NoticeKind kind,
    required int workId,
    required String title,
    required String detail,
  }) async {
    final bool exists = await _syncDao.noticeExists(
      kind: kind,
      workId: workId,
      detail: detail,
    );
    if (exists) {
      return false;
    }
    await _syncDao.addNotice(Notice(
      kind: kind,
      workId: workId,
      title: title,
      detail: detail,
    ));
    return true;
  }

  // --------------------------------------------------------------- my files

  /// Links a file I already have, without changing it.
  ///
  /// [copy] makes a copy in my downloads folder instead of pointing at the
  /// original. Android hands the app a temporary file, so a copy is the only
  /// way the story still opens tomorrow.
  Future<DownloadResult> linkFile(
    Work work,
    String path, {
    bool copy = false,
  }) async {
    final int? workId = work.id;
    if (workId == null) {
      return const DownloadResult(
        workId: 0,
        format: DownloadFormat.other,
        error: 'This work is not saved in your library yet.',
      );
    }
    final File file = File(path);
    if (!await file.exists()) {
      return DownloadResult(
        workId: workId,
        format: DownloadFormat.other,
        error: 'That file is not there any more.',
      );
    }
    final DownloadFormat format =
        BookOpener.formatFromExtension(path) ?? DownloadFormat.other;
    String finalPath = file.path;
    String note =
        'Linked from your own folder. The app did not copy or change it.';
    if (copy) {
      try {
        final DateTime at = _clock();
        final Directory workFolder = DownloadPaths.workFolder(
          _folderDirectory(null),
          DownloadPaths.workKey(ao3Id: work.ao3Id, workId: workId),
        );
        await workFolder.create(recursive: true);
        finalPath = _freePath(
          workFolder.path,
          DownloadPaths.fileName(title: work.title, format: format, at: at),
        );
        await file.copy(finalPath);
        note = 'Copied into Fic Tracker\'s own folder. Your original file was '
            'not changed.';
      } on FileSystemException catch (error) {
        return DownloadResult(
          workId: workId,
          format: format,
          error: 'The file could not be copied: ${error.message}',
        );
      }
    }
    final int size = await File(finalPath).length();
    DownloadRecord record = DownloadRecord(
      workId: workId,
      filePath: finalPath,
      format: format,
      sizeBytes: size,
      downloadedAt: _clock(),
      chaptersAtDownload: work.chaptersPosted,
      wordsAtDownload: work.wordCount,
      note: note,
    );
    final int recordId = await _store.addNewest(record);
    record = record.copyWith(id: recordId);
    await _workDao.updateFields(workId, <String, Object?>{
      'is_downloaded': 1,
      'download_format': format.name,
      'downloaded_at': record.downloadedAt.millisecondsSinceEpoch,
      'file_path': record.filePath,
    });
    final int notices = await watchChapters(work, record);
    return DownloadResult(
      workId: workId,
      format: format,
      record: record,
      chapterNotices: notices,
    );
  }

  Future<DownloadRecord?> currentFor(int workId) => _store.currentFor(workId);

  /// Every saved file, with a check for a missing file and an outdated copy.
  Future<List<DownloadCheck>> checkFiles() async {
    final List<DownloadRecord> records = await _store.recordsWithPaths();
    final List<DownloadCheck> checks = <DownloadCheck>[];
    final Map<int, Work?> works = <int, Work?>{};
    for (final DownloadRecord record in records) {
      if (!works.containsKey(record.workId)) {
        works[record.workId] = await _workDao.findById(record.workId);
      }
      final Work? work = works[record.workId];
      final bool exists = await File(record.filePath).exists();
      checks.add(DownloadCheck(
        record: record,
        state: _stateFor(work, record, exists),
        workTitle: work?.title ?? 'Work ${record.workId}',
      ));
    }
    return checks;
  }

  /// Missing, outdated or current: the one place that decides.
  FileState _stateFor(Work? work, DownloadRecord record, bool exists) {
    if (!exists) {
      return FileState.missing;
    }
    if (work != null && _looksOutdated(work, record)) {
      return FileState.outdated;
    }
    return FileState.current;
  }

  /// A wait in words that reads well: never "0 minutes", never "1 minutes".
  static String _waitText(Duration? wait) {
    final int seconds = wait?.inSeconds ?? 60;
    if (seconds < 60) {
      return '${seconds <= 0 ? 5 : seconds} seconds';
    }
    final int minutes = (seconds / 60).ceil();
    return '$minutes minute${minutes == 1 ? '' : 's'}';
  }

  bool _looksOutdated(Work work, DownloadRecord record) {
    final int? posted = work.chaptersPosted;
    if (posted != null &&
        record.chaptersAtDownload != null &&
        posted > record.chaptersAtDownload!) {
      return true;
    }
    final int? words = work.wordCount;
    if (words != null &&
        record.wordsAtDownload != null &&
        words != record.wordsAtDownload) {
      return true;
    }
    return false;
  }

  /// The checks for one work, used by the work screen.
  Future<List<DownloadCheck>> checksFor(Work work) async {
    final int? workId = work.id;
    if (workId == null) {
      return const <DownloadCheck>[];
    }
    final List<DownloadRecord> records = await _store.recordsFor(workId);
    final List<DownloadCheck> checks = <DownloadCheck>[];
    for (final DownloadRecord record in records) {
      final bool exists = await File(record.filePath).exists();
      checks.add(DownloadCheck(
        record: record,
        state: _stateFor(work, record, exists),
        workTitle: work.title,
      ));
    }
    return checks;
  }

  /// How much space my files use, and what is in the folder.
  Future<StorageSummary> storage() async {
    final List<DownloadRecord> records = await _store.allRecords();
    int total = 0;
    int current = 0;
    final Set<int> works = <int>{};
    for (final DownloadRecord record in records) {
      total += record.sizeBytes;
      works.add(record.workId);
      if (record.isCurrent) {
        current++;
      }
    }
    return StorageSummary(
      totalBytes: total,
      fileCount: records.length,
      oldCopyCount: records.length - current,
      worksWithFiles: works.length,
    );
  }

  /// Deletes the files I chose, after the screen asked me to confirm.
  ///
  /// This is the only place that removes a file, and it never runs on its own.
  /// A work keeps its row; its download details are updated to match.
  Future<int> clearFiles(List<DownloadRecord> records) async {
    int removed = 0;
    final Set<int> works = <int>{};
    for (final DownloadRecord record in records) {
      // A file I linked from my own folder is mine, not the app's. Only the
      // row goes; the file stays where it is.
      if (!record.isLinkedFromMyFolder) {
        final File file = File(record.filePath);
        final bool existed = await file.exists();
        try {
          if (existed) {
            await file.delete();
          }
        } on FileSystemException {
          // A file in use stays: the app never forces it.
          continue;
        }
        if (existed) {
          removed++;
        }
      }
      final int? id = record.id;
      if (id != null) {
        await _store.deleteRecord(id);
      }
      works.add(record.workId);
    }
    for (final int workId in works) {
      await _store.refreshCurrent(workId);
      final DownloadRecord? newest = await _store.currentFor(workId);
      await _workDao.updateFields(workId, <String, Object?>{
        'is_downloaded': newest == null ? 0 : 1,
        'download_format': newest?.format.name,
        'downloaded_at': newest?.downloadedAt.millisecondsSinceEpoch,
        'file_path': newest?.filePath,
      });
    }
    return removed;
  }

  // -------------------------------------------------------- an e-reader

  /// Copies the best file I have into a folder my e-reader can read.
  Future<String> sendToEreader(
    Work work,
    EreaderTarget target,
    String folderPath,
  ) async {
    final int? workId = work.id;
    if (workId == null) {
      return 'This work is not saved in your library yet.';
    }
    final List<DownloadRecord> records = await _store.recordsFor(workId);
    if (records.isEmpty) {
      return 'Download this work first, then copy it to your ${target.name}.';
    }
    DownloadRecord? chosen;
    for (final DownloadFormat format in target.formats) {
      for (final DownloadRecord record in records) {
        if (record.format == format) {
          chosen = record;
          break;
        }
      }
      if (chosen != null) {
        break;
      }
    }
    if (chosen == null) {
      return 'Your ${target.name} reads '
          '${target.formats.map((DownloadFormat f) => f.label).join(', ')}. '
          'Download one of those for this work, then try again.';
    }
    final File source = File(chosen.filePath);
    if (!await source.exists()) {
      return 'That file is missing from this device. Download the work again.';
    }
    final Directory target_ = Directory(folderPath);
    try {
      await target_.create(recursive: true);
      final String to = _freePath(target_.path, p.basename(chosen.filePath));
      await source.copy(to);
      return 'Copied ${chosen.format.label} to $to';
    } on Object catch (error) {
      return 'The file could not be copied: $error';
    }
  }

  /// True when AO3 sent its sign-in page instead of a file.
  static bool _looksLikeSignInPage(Uint8List bytes) {
    if (bytes.length > 2000000) {
      return false;
    }
    final String text = utf8.decode(bytes, allowMalformed: true);
    return text.contains('name="user[username]"') &&
        text.contains('name="user[password]"') &&
        !text.contains('/users/logout');
  }

  /// A name no file in [folder] has yet, so a copy never replaces an older one.
  static String _freePath(String folder, String fileName) {
    String candidate = p.join(folder, fileName);
    if (!File(candidate).existsSync()) {
      return candidate;
    }
    final String base = p.basenameWithoutExtension(fileName);
    final String extension = p.extension(fileName);
    for (int number = 2; number < 1000; number++) {
      candidate = p.join(folder, '$base ($number)$extension');
      if (!File(candidate).existsSync()) {
        return candidate;
      }
    }
    return p.join(
        folder, '$base ${DateTime.now().millisecondsSinceEpoch}$extension');
  }

  // ----------------------------------------------------------- auto plans

  /// Works that have no file yet, newest bookmarks first.
  Future<List<Work>> worksWithoutFiles({int limit = 50}) async {
    final List<DownloadRecord> records = await _store.allRecords();
    final Set<int> withFiles = <int>{
      for (final DownloadRecord record in records)
        if (record.isCurrent) record.workId,
    };
    final List<Work> works = <Work>[];
    int offset = 0;
    while (works.length < limit && offset < 2000) {
      final List<Work> page = await _workDao.list(
        WorkQuery(limit: 100, offset: offset, sort: WorkSort.added),
      );
      if (page.isEmpty) {
        break;
      }
      for (final Work work in page) {
        if (work.id != null &&
            !work.isExternal &&
            work.ao3Id != null &&
            !withFiles.contains(work.id)) {
          works.add(work);
          if (works.length >= limit) {
            break;
          }
        }
      }
      offset += page.length;
    }
    return works;
  }

  /// Works whose file AO3 has changed, for "updated works" auto-download.
  Future<List<Work>> worksWithOldFiles({int limit = 25}) async {
    final List<DownloadCheck> checks = await checkFiles();
    final List<Work> works = <Work>[];
    for (final DownloadCheck check in checks) {
      if (!check.record.isCurrent || check.state != FileState.outdated) {
        continue;
      }
      final Work? work = await _workDao.findById(check.record.workId);
      if (work != null) {
        works.add(work);
        if (works.length >= limit) {
          break;
        }
      }
    }
    return works;
  }

  /// The next few To Be Read stories, best priority first.
  Future<List<Work>> nextToBeRead(int count) async {
    final int want = count < 1 ? 1 : (count > 20 ? 20 : count);
    final List<Work> works = await _workDao.list(WorkQuery(
      statuses: const <ReadingStatus>{ReadingStatus.toBeRead},
      limit: want * 4,
      sort: WorkSort.added,
    ));
    const Map<Priority, int> order = <Priority, int>{
      Priority.high: 0,
      Priority.medium: 1,
      Priority.low: 2,
      Priority.none: 3,
    };
    final List<Work> sorted = List<Work>.of(works)
      ..sort((Work a, Work b) =>
          (order[a.priority] ?? 3).compareTo(order[b.priority] ?? 3));
    return sorted.take(want).toList();
  }

  /// The next To Be Read works that have no file yet, up to [count].
  ///
  /// Both the start-up fill and the Downloads screen use this, so they always
  /// ask for the same works.
  Future<List<Work>> offlineQueueWorks(int count) async {
    final List<Work> next = await nextToBeRead(count);
    final List<Work> missing = <Work>[];
    for (final Work work in next) {
      final int? id = work.id;
      if (id != null && await _store.currentFor(id) == null) {
        missing.add(work);
      }
    }
    return missing;
  }
}
