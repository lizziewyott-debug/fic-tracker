/// Adds a chosen reading status as a tag on my own AO3 bookmark.
///
/// Rules from MASTER_PROMPT.md:
/// - only my bookmark tags change; notes, collections, private and rec stay
///   exactly as AO3 has them;
/// - a bookmark that already has a status tag on AO3 is left alone;
/// - the current bookmark is read first, and the status tag is added to AO3's
///   current tags, so a change made in a browser is not overwritten;
/// - a failed change stays Pending until I retry it, and every accepted change
///   joins the tag history.
library;

import '../ao3/fetch/page_source.dart';
import '../ao3/fetch/request_gate.dart';
import '../ao3/parse/parsed.dart';
import '../ao3/write/bookmark_tag_writer.dart';
import '../db/dao/work_dao.dart';
import '../i18n/strings.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../safety/activity_log.dart';
import '../tags/bookmark_tag_update.dart';
import '../tags/tag_edit_store.dart';
import 'bookmark_mapper.dart';
import 'bookmark_status.dart';

enum StatusTagSaveKind {
  /// AO3 accepted the new status tag.
  added,

  /// AO3 already had a status tag on this bookmark. Nothing was sent.
  alreadyHasStatus,

  /// The fic has no AO3 bookmark.
  noBookmark,

  /// The bookmark belongs to another AO3 user, not me.
  notMine,

  /// The change did not finish and is kept as Pending.
  failed,
}

class StatusTagSaveResult {
  const StatusTagSaveResult(this.kind, {this.message});

  final StatusTagSaveKind kind;
  final String? message;

  bool get isAdded => kind == StatusTagSaveKind.added;
  bool get isFailed => kind == StatusTagSaveKind.failed;
}

/// Makes the one bookmark tag change the status chooser needs.
class StatusTagSaver {
  StatusTagSaver({
    required Ao3PageSource source,
    required WorkDao workDao,
    required TagEditStore store,
    required ActivityLog activityLog,
  })  : _source = source,
        _workDao = workDao,
        _store = store,
        _log = activityLog;

  final Ao3PageSource _source;
  final WorkDao _workDao;
  final TagEditStore _store;
  final ActivityLog _log;

  /// Reads the bookmark, adds the status tag if there is no status tag yet,
  /// and saves the new tag line back. Only the tag line changes on AO3.
  Future<StatusTagSaveResult> save(Work work, ReadingStatus status) async {
    if (!WorkSources.isMyOwnBookmark(work.importSource)) {
      return StatusTagSaveResult(
        StatusTagSaveKind.notMine,
        message: tr('screen.status.choice.not_your_bookmark'),
      );
    }
    final String? bookmarkId = work.bookmarkId;
    if (bookmarkId == null || bookmarkId.trim().isEmpty) {
      return StatusTagSaveResult(
        StatusTagSaveKind.noBookmark,
        message: tr('screen.status.choice.no_ao3_bookmark'),
      );
    }
    final List<String> mine =
        work.bookmarkTags.map((Tag tag) => tag.name).toList(growable: false);
    final List<String>? localAfter = withStatusTag(mine, status);
    if (localAfter == null) {
      return StatusTagSaveResult(
        StatusTagSaveKind.alreadyHasStatus,
        message: tr('screen.status.choice.already_has_status_tag'),
      );
    }

    final BookmarkTagWriter writer = BookmarkTagWriter(source: _source);
    final BookmarkEditPreview preview;
    try {
      preview = await writer.prepare(work, wantedTags: localAfter);
    } on Object catch (error) {
      final String message = describeStatusTagError(error);
      await _rememberFailure(
        bookmarkId: bookmarkId,
        work: work,
        before: mine,
        after: localAfter,
        message: message,
      );
      return StatusTagSaveResult(StatusTagSaveKind.failed, message: message);
    }

    // AO3 may have gained a status tag since the last sync. Leave it alone.
    final List<String>? nextTags = withStatusTag(preview.onAo3Tags, status);
    if (nextTags == null) {
      return StatusTagSaveResult(
        StatusTagSaveKind.alreadyHasStatus,
        message: tr('screen.status.choice.ao3_already_has_status_tag'),
      );
    }

    // AO3's tags differ from the app's copy. Do not replace my own bookmark
    // tag edits; let me review the difference in Bookmark tags first.
    if (preview.hasConflict) {
      final String message = tr('screen.status.choice.tags_differ');
      await _rememberFailure(
        bookmarkId: bookmarkId,
        work: work,
        before: preview.onAo3Tags,
        after: nextTags,
        message: message,
      );
      return StatusTagSaveResult(
        StatusTagSaveKind.failed,
        message: message,
      );
    }

    int? plannedId;
    try {
      plannedId = await _store.plan(
        bookmarkId: bookmarkId,
        workId: work.id,
        workTitle: work.title,
        before: preview.onAo3Tags,
        after: nextTags,
      );
      await _store.markSending(plannedId);
      await writer.save(BookmarkEditPreview(
        work: work,
        wantedTags: nextTags,
        onAo3Tags: preview.onAo3Tags,
        inAppTags: preview.inAppTags,
        address: preview.address,
        page: preview.page,
      ));
      await _store.markSent(plannedId);
    } on Object catch (error) {
      final String message = describeStatusTagError(error);
      if (plannedId == null) {
        await _rememberFailure(
          bookmarkId: bookmarkId,
          work: work,
          before: mine,
          after: localAfter,
          message: message,
        );
      } else {
        try {
          await _store.markFailed(plannedId, message);
        } on Object {
          // The change still failed. The list is a record of it.
        }
      }
      return StatusTagSaveResult(StatusTagSaveKind.failed, message: message);
    }

    // Keep the app's copy in step with AO3, so the next sync has no surprise.
    try {
      final Work current =
          work.id == null ? work : (await _workDao.findById(work.id!)) ?? work;
      await _workDao.update(workWithBookmarkTags(
        current,
        nextTags,
        readingStatus: status,
      ).copyWith(
        bookmarkTagsAo3: BookmarkMapper.encodeTagNames(nextTags),
      ));
    } on Object {
      // AO3 accepted the change. The next sync brings the tags to the app.
    }
    try {
      await _log.add(
        kind: ActivityKind.tagEdit,
        action: tr('screen.status.choice.activity_action',
            <String, String>{'value1': statusTagName(status)}),
        summary: tr('screen.status.choice.activity_summary',
            <String, String>{'value1': work.title}),
      );
    } on Object {
      // The AO3 change is the important part.
    }
    return StatusTagSaveResult(
      StatusTagSaveKind.added,
      message: tr('screen.status.choice.added_tag',
          <String, String>{'value1': statusTagName(status)}),
    );
  }

  Future<void> _rememberFailure({
    required String bookmarkId,
    required Work work,
    required List<String> before,
    required List<String> after,
    required String message,
  }) async {
    try {
      final int id = await _store.plan(
        bookmarkId: bookmarkId,
        workId: work.id,
        workTitle: work.title,
        before: before,
        after: after,
      );
      await _store.markFailed(id, message);
    } on Object {
      // A problem writing the waiting list must not hide the AO3 problem.
    }
  }
}

/// A plain reason for a failed bookmark tag change.
String describeStatusTagError(Object error) {
  if (error is Ao3NeedsSignIn) {
    return error.message ?? tr('screen.status.choice.sign_in_again');
  }
  if (error is Ao3RateLimited) {
    final Duration wait = error.retryAfter ?? RequestGate.kFirstBlock;
    final int minutes = (wait.inSeconds / 60).ceil();
    return tr('screen.status.choice.slow_down', <String, String>{
      'value1': '$minutes',
      'value2': minutes == 1 ? '' : 's',
    });
  }
  if (error is Ao3Blocked) {
    return tr('screen.status.choice.blocked');
  }
  if (error is Ao3Challenge) {
    return tr('screen.status.choice.browser_check');
  }
  if (error is Ao3SessionLimit) {
    return tr('screen.status.choice.session_limit');
  }
  if (error is Ao3RequestCancelled) {
    return tr('screen.status.choice.request_cancelled');
  }
  if (error is Ao3NotFound) {
    return tr('screen.status.choice.not_found');
  }
  if (error is Ao3ParseException) {
    return error.message;
  }
  if (error is Ao3NetworkError) {
    return error.message;
  }
  return tr('screen.status.choice.did_not_finish',
      <String, String>{'value1': '$error'});
}
