/// Applies Stage 3 tag changes: in the app only with Undo, or on AO3 after an
/// explicit "Save to AO3" with a slow queue, progress, pause and cancel.
///
/// Rules kept from bookmark tag editing:
/// - only my own bookmark's tag line changes on AO3;
/// - notes, collections, private and rec go back exactly as AO3 had them;
/// - AO3 is read before each change and a difference is never hidden;
/// - a failed change stays in the waiting list with its reason;
/// - an accepted change joins the tag history so it can be undone later;
/// - no bookmark is ever deleted or recreated.
library;

import 'dart:async';
import 'dart:math';

import '../ao3/fetch/page_source.dart';
import '../ao3/fetch/request_gate.dart';
import '../ao3/parse/parsed.dart';
import '../ao3/write/bookmark_tag_writer.dart';
import '../db/dao/work_dao.dart';
import '../i18n/strings.dart';
import '../models/work.dart';
import '../safety/activity_log.dart';
import 'bookmark_tag_update.dart';
import 'tag_batch_store.dart';
import 'tag_edit_store.dart';
import 'tag_workshop.dart';

/// How long the batch runner waits between AO3 requests. Ten seconds is the
/// app's normal gap, twice AO3's minimum of five seconds.
const Duration kTagBatchMinGap = RequestGate.kMinimumGap;

typedef TagBatchWait = Future<void> Function(Duration duration);

/// About how long a batch of [count] fics takes. Each fic needs one read and
/// one save, with the normal gap between requests.
Duration tagBatchEstimatedTime(
  int count, {
  Duration minGap = kTagBatchMinGap,
}) {
  if (count <= 0) {
    return Duration.zero;
  }
  return minGap * (count * 2 - 1);
}

/// What I chose when AO3 had different bookmark tags.
enum TagConflictChoice {
  /// Leave AO3 as it is and make the app match AO3.
  keepAo3,

  /// Save the tags from this change over AO3's tags.
  saveMine,
}

/// True when the app is allowed to change this fic's bookmark on AO3.
bool canChangeBookmarkOnAo3(Work work) {
  final String? bookmarkId = work.bookmarkId;
  return WorkSources.isMyOwnBookmark(work.importSource) &&
      bookmarkId != null &&
      bookmarkId.trim().isNotEmpty;
}

/// What a local "Apply in the app only" did.
class TagLocalApplyResult {
  const TagLocalApplyResult({
    required this.batchId,
    required this.rows,
  });

  final String batchId;
  final List<TagChangeRow> rows;

  int get count => rows.length;
}

/// Changes bookmark tags in the app only and keeps enough history to undo.
class TagLocalTagService {
  TagLocalTagService({
    required WorkDao workDao,
    required TagLocalHistoryStore history,
    required ActivityLog activityLog,
  })  : _workDao = workDao,
        _history = history,
        _log = activityLog;

  final WorkDao _workDao;
  final TagLocalHistoryStore _history;
  final ActivityLog _log;

  /// Applies [rows] to the library. Nothing is sent to AO3 and AO3's own copy
  /// (the bookmark tag baseline) is left alone.
  Future<TagLocalApplyResult> apply({
    required List<TagChangeRow> rows,
    required String description,
  }) async {
    final String batchId =
        'local-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
    final DateTime now = DateTime.now();
    final List<TagLocalHistoryEntry> entries = <TagLocalHistoryEntry>[];
    final List<TagChangeRow> changed = <TagChangeRow>[];
    for (final TagChangeRow row in rows) {
      final int? id = row.work.id;
      final Work current =
          id == null ? row.work : (await _workDao.findById(id)) ?? row.work;
      final List<String> before = bookmarkTagNames(current);
      if (sameTagWorkshopList(before, row.after)) {
        continue;
      }
      await _workDao.update(workWithBookmarkTags(current, row.after));
      changed.add(row);
      entries.add(TagLocalHistoryEntry(
        id: '$batchId-${id ?? entries.length}',
        batchId: batchId,
        at: now,
        workId: id,
        bookmarkId: current.bookmarkId ?? '',
        workTitle: current.title,
        before: List<String>.unmodifiable(before),
        after: List<String>.unmodifiable(row.after),
        action: description,
      ));
    }
    if (entries.isNotEmpty) {
      await _history.addAll(entries);
      try {
        await _log.add(
          kind: ActivityKind.tagEdit,
          action: tr('tag.batch.activity.app_only',
              <String, String>{'value1': description}),
          summary: tr('tag.batch.activity.summary', <String, String>{
            'value1': '${entries.length}',
            'value2':
                _titles(entries.map((TagLocalHistoryEntry e) => e.workTitle)),
          }),
        );
      } on Object {
        // The tag change in the library is the important part.
      }
    }
    return TagLocalApplyResult(
      batchId: batchId,
      rows: List<TagChangeRow>.unmodifiable(changed),
    );
  }

  /// Puts the old tags back for one local batch. Returns how many fics changed.
  Future<int> undoBatch(String batchId) async {
    final List<TagLocalHistoryEntry> entries =
        (await _history.history(limit: TagLocalHistoryStore.keep))
            .where((TagLocalHistoryEntry entry) =>
                entry.batchId == batchId && !entry.undone)
            .toList();
    int count = 0;
    final List<String> titles = <String>[];
    for (final TagLocalHistoryEntry entry in entries) {
      Work? current;
      if (entry.workId != null) {
        current = await _workDao.findById(entry.workId!);
      }
      if (current == null && entry.bookmarkId.isNotEmpty) {
        for (final Work work in await _workDao.all()) {
          if (work.bookmarkId == entry.bookmarkId) {
            current = work;
            break;
          }
        }
      }
      if (current == null) {
        continue;
      }
      await _workDao.update(workWithBookmarkTags(current, entry.before));
      count++;
      titles.add(current.title);
    }
    await _history.markBatchUndone(batchId);
    if (count > 0) {
      try {
        await _log.add(
          kind: ActivityKind.tagEdit,
          action: tr('tag.batch.activity.undo_local'),
          summary: tr('tag.batch.activity.summary', <String, String>{
            'value1': '$count',
            'value2': _titles(titles),
          }),
        );
      } on Object {
        // The old tags are back in the library; the log is a record.
      }
    }
    return count;
  }

  static String _titles(Iterable<String> titles) {
    final List<String> list = titles.toList();
    if (list.length <= 3) {
      return list.join(', ');
    }
    return '${list.take(3).join(', ')} +${list.length - 3}';
  }
}

enum TagBatchSendOutcome { saved, unchanged, failed }

/// The state of one batch run, for the progress line on screen.
class TagBatchProgress {
  const TagBatchProgress({
    required this.total,
    required this.done,
    required this.saved,
    required this.unchanged,
    required this.failed,
    required this.skipped,
    this.currentTitle = '',
    this.paused = false,
    this.cancelled = false,
  });

  final int total;
  final int done;
  final int saved;
  final int unchanged;
  final int failed;
  final int skipped;
  final String currentTitle;
  final bool paused;
  final bool cancelled;

  double get fraction => total <= 0 ? 0 : (done / total).clamp(0, 1).toDouble();
}

/// The end result of a batch run.
class TagBatchResult {
  const TagBatchResult({
    required this.total,
    required this.saved,
    required this.unchanged,
    required this.failed,
    required this.skipped,
    required this.cancelled,
    this.stoppedMessage,
    this.savedRows = const <TagChangeRow>[],
  });

  final int total;
  final int saved;
  final int unchanged;
  final int failed;
  final int skipped;
  final bool cancelled;
  final String? stoppedMessage;
  final List<TagChangeRow> savedRows;
}

class _TagBatchCancelled implements Exception {
  const _TagBatchCancelled();
}

/// Sends a batch of bookmark tag changes to AO3, one fic at a time, with a
/// gap between requests, progress, pause and cancel.
class BookmarkTagBatchRunner {
  BookmarkTagBatchRunner({
    required Ao3PageSource source,
    required WorkDao workDao,
    required TagEditStore store,
    required ActivityLog activityLog,
    this.minGap = kTagBatchMinGap,
    TagBatchWait? wait,
    this.onProgress,
    this.onConflict,
  })  : _writer = BookmarkTagWriter(source: source),
        _workDao = workDao,
        _store = store,
        _log = activityLog,
        _wait = wait ?? Future<void>.delayed;

  final BookmarkTagWriter _writer;
  final WorkDao _workDao;
  final TagEditStore _store;
  final ActivityLog _log;
  final Duration minGap;
  final TagBatchWait _wait;
  final void Function(TagBatchProgress progress)? onProgress;
  final Future<TagConflictChoice?> Function(BookmarkEditPreview preview)?
      onConflict;

  bool _paused = false;
  bool _cancelled = false;
  bool _stopRun = false;
  Completer<void>? _resume;
  int _requests = 0;
  int _done = 0;
  int _saved = 0;
  int _unchanged = 0;
  int _failed = 0;
  int _skipped = 0;
  int _total = 0;
  String _currentTitle = '';
  String? _stoppedMessage;
  final List<TagChangeRow> _savedRows = <TagChangeRow>[];

  bool get isPaused => _paused;

  void pause() {
    if (_cancelled || _paused) {
      return;
    }
    _paused = true;
    _emit();
  }

  void resume() {
    if (!_paused) {
      return;
    }
    _paused = false;
    final Completer<void>? waiting = _resume;
    _resume = null;
    if (waiting != null && !waiting.isCompleted) {
      waiting.complete();
    }
    _emit();
  }

  /// Stops after the request that is already on its way. No later request is
  /// started, and a prepared change that was not sent is dropped.
  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    _paused = false;
    final Completer<void>? waiting = _resume;
    _resume = null;
    if (waiting != null && !waiting.isCompleted) {
      waiting.complete();
    }
    _emit();
  }

  Future<TagBatchResult> run(
    List<TagChangeRow> rows, {
    bool askOnConflict = true,
  }) async {
    _paused = false;
    _cancelled = false;
    _stopRun = false;
    _resume = null;
    _requests = 0;
    _done = 0;
    _saved = 0;
    _unchanged = 0;
    _failed = 0;
    _skipped = 0;
    _total = rows.length;
    _currentTitle = '';
    _stoppedMessage = null;
    _savedRows.clear();
    _emit();

    for (final TagChangeRow row in rows) {
      if (_cancelled) {
        break;
      }
      await _waitForTurn();
      if (_cancelled) {
        break;
      }
      _currentTitle = row.title;
      _emit();
      if (!canChangeBookmarkOnAo3(row.work)) {
        _skipped++;
        _done++;
        _emit();
        continue;
      }
      bool stopAfter = false;
      try {
        final TagBatchSendOutcome outcome =
            await _sendOne(row, askOnConflict: askOnConflict);
        switch (outcome) {
          case TagBatchSendOutcome.saved:
            _saved++;
            _savedRows.add(row);
          case TagBatchSendOutcome.unchanged:
            _unchanged++;
          case TagBatchSendOutcome.failed:
            _failed++;
            stopAfter = true;
        }
      } on _TagBatchCancelled {
        _cancelled = true;
        break;
      } on Ao3RateLimited catch (error) {
        _failed++;
        _stoppedMessage = _describeError(error);
        stopAfter = true;
      } on Ao3NeedsSignIn catch (error) {
        _failed++;
        _stoppedMessage = _describeError(error);
        stopAfter = true;
      } on Object catch (error) {
        _failed++;
        _stoppedMessage = _describeError(error);
        stopAfter = true;
      }
      _done++;
      _currentTitle = '';
      _emit();
      if (_stopRun || stopAfter) {
        break;
      }
    }
    final bool cancelled = _cancelled;
    _emit();
    return TagBatchResult(
      total: _total,
      saved: _saved,
      unchanged: _unchanged,
      failed: _failed,
      skipped: _skipped,
      cancelled: cancelled,
      stoppedMessage: _stoppedMessage,
      savedRows: List<TagChangeRow>.unmodifiable(_savedRows),
    );
  }

  Future<TagBatchSendOutcome> _sendOne(
    TagChangeRow row, {
    required bool askOnConflict,
  }) async {
    final Work work = row.work;
    final String bookmarkId = work.bookmarkId!.trim();
    final List<String> mine = bookmarkTagNames(work);
    final List<String> wanted = List<String>.of(row.after);
    int? plannedId;
    try {
      plannedId = await _store.plan(
        bookmarkId: bookmarkId,
        workId: work.id,
        workTitle: work.title,
        before: mine,
        after: wanted,
      );
      await _store.markSending(plannedId);

      final BookmarkEditPreview preview = await _request(
        () => _writer.prepare(work, wantedTags: wanted),
      );

      List<String> goingToSend = wanted;
      if (preview.hasConflict && askOnConflict) {
        final TagConflictChoice? choice = await onConflict?.call(preview);
        if (choice == null) {
          await _store.markFailed(
            plannedId,
            tr('screen.tags.bookmark.tag.edit.screen.stopped_before_saving_because_ao3_had'),
          );
          _stopRun = true;
          return TagBatchSendOutcome.failed;
        }
        if (choice == TagConflictChoice.keepAo3) {
          await _store.forget(plannedId);
          await _rememberLocalTags(work, preview.onAo3Tags);
          return TagBatchSendOutcome.unchanged;
        }
      } else if (preview.hasConflict && !askOnConflict) {
        // A live test saves what it was asked to save over AO3's copy.
        goingToSend = wanted;
      }

      if (sameTagNames(preview.onAo3Tags, goingToSend)) {
        await _store.forget(plannedId);
        await _rememberLocalTags(work, goingToSend);
        return TagBatchSendOutcome.unchanged;
      }

      await _request(() => _writer.save(BookmarkEditPreview(
            work: work,
            wantedTags: goingToSend,
            onAo3Tags: preview.onAo3Tags,
            inAppTags: preview.inAppTags,
            address: preview.address,
            page: preview.page,
          )));
      // AO3 accepted the change: keep it, and keep the old tags for Undo.
      await _store.markSent(plannedId);
      await _rememberLocalTags(work, goingToSend);
      try {
        await _log.add(
          kind: ActivityKind.tagEdit,
          action: tr(
              'screen.tags.bookmark.tag.edit.screen.changed_bookmark_tags_on_ao3'),
          summary: work.title,
        );
      } on Object {
        // The AO3 change is the important part.
      }
      return TagBatchSendOutcome.saved;
    } on _TagBatchCancelled {
      if (plannedId != null) {
        try {
          await _store.forget(plannedId);
        } on Object {
          // Nothing was sent.
        }
      }
      rethrow;
    } on Object catch (error) {
      final String message = _describeError(error);
      if (plannedId != null) {
        try {
          await _store.markFailed(plannedId, message);
        } on Object {
          // The error is still reported in the result.
        }
      }
      _stoppedMessage = message;
      return TagBatchSendOutcome.failed;
    }
  }

  Future<void> _rememberLocalTags(Work work, List<String> names) async {
    try {
      await _workDao.update(workWithBookmarkTags(work, names));
    } on Object {
      // The tags are on AO3. The app catches up on the next sync.
    }
  }

  Future<T> _request<T>(Future<T> Function() call) async {
    await _waitForTurn();
    if (_cancelled) {
      throw const _TagBatchCancelled();
    }
    if (_requests > 0 && minGap > Duration.zero) {
      await _wait(minGap);
      await _waitForTurn();
      if (_cancelled) {
        throw const _TagBatchCancelled();
      }
    }
    _requests++;
    return call();
  }

  Future<void> _waitForTurn() async {
    while (_paused && !_cancelled) {
      final Completer<void> waiting = _resume ??= Completer<void>();
      await waiting.future;
    }
  }

  void _emit() {
    onProgress?.call(TagBatchProgress(
      total: _total,
      done: _done,
      saved: _saved,
      unchanged: _unchanged,
      failed: _failed,
      skipped: _skipped,
      currentTitle: _currentTitle,
      paused: _paused,
      cancelled: _cancelled,
    ));
  }

  String _describeError(Object error) {
    if (error is Ao3NeedsSignIn) {
      return error.message ??
          tr('screen.tags.bookmark.tag.edit.screen.ao3_asked_for_sign_in_please');
    }
    if (error is Ao3RateLimited) {
      final Duration wait = error.retryAfter ?? RequestGate.kFirstBlock;
      final int minutes = (wait.inSeconds / 60).ceil();
      return tr(
        'screen.tags.bookmark.tag.edit.screen.ao3_asked_the_app_to_slow',
        <String, String>{
          'value1': '$minutes',
          'value2': minutes == 1 ? '' : 's',
        },
      );
    }
    if (error is Ao3NetworkError) {
      return error.message;
    }
    if (error is Ao3NotFound) {
      return tr(
          'screen.tags.bookmark.tag.edit.screen.ao3_no_longer_shows_this_bookmark');
    }
    if (error is Ao3ParseException) {
      return error.message;
    }
    return tr(
      'screen.tags.bookmark.tag.edit.screen.the_change_did_not_finish_value1',
      <String, String>{'value1': '$error'},
    );
  }
}
