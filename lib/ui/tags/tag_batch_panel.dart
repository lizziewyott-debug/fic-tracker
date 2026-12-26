/// The shared before-and-after panel for Stage 3 tag changes.
///
/// It offers two clear choices:
/// - "Save to AO3": asks first, shows the estimated time, tests one bookmark
///   for a batch, then sends one fic at a time with progress, pause and cancel.
/// - "Apply in the app only": changes the library only, with Undo, and sends
///   nothing to AO3.
///
/// Whatever happens, no bookmark is deleted.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/ao3/write/bookmark_tag_writer.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work.dart';
import '../../core/safety/activity_log.dart';
import '../../core/tags/tag_batch_service.dart';
import '../../core/tags/tag_batch_store.dart';
import '../../core/tags/tag_edit_store.dart';
import '../../core/tags/tag_workshop.dart';
import 'bookmark_tag_dialogs.dart';

/// A short, plain estimate such as "about 20 seconds" or "about 3 minutes".
String tagBatchEstimateText(Duration duration) {
  final int seconds = duration.inSeconds;
  if (seconds < 60) {
    return tr('tag.batch.estimated_seconds', <String, String>{
      'value1': '${math.max(1, seconds)}',
    });
  }
  final int minutes = (seconds / 60).ceil();
  return tr('tag.batch.estimated_minutes', <String, String>{
    'value1': '$minutes',
  });
}

/// The preview rows for a dialog.
List<BookmarkTagPreviewRow> tagPreviewRows(List<TagChangeRow> rows) =>
    <BookmarkTagPreviewRow>[
      for (final TagChangeRow row in rows)
        BookmarkTagPreviewRow(
          title: row.title,
          before: row.beforeText,
          after: row.afterText,
        ),
    ];

/// Shows the same before-and-after preview dialog used by bookmark tag edits.
Future<bool?> showTagBatchPreviewDialog(
  BuildContext context, {
  required List<TagChangeRow> rows,
  required String title,
  required String intro,
  required String note,
  required String saveLabel,
  required String cancelLabel,
  Key? saveKey,
  Key? cancelKey,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext context) => BookmarkTagPreviewDialog(
      rows: tagPreviewRows(rows),
      title: title,
      intro: intro,
      beforeLabel: (String tags) => tr('tag.batch.before', <String, String>{
        'value1': tags.isEmpty ? tr('tag.batch.none') : tags,
      }),
      afterLabel: (String tags) => tr('tag.batch.after', <String, String>{
        'value1': tags.isEmpty ? tr('tag.batch.none') : tags,
      }),
      moreLabel: (int count) => tr(
          'screen.tags.bookmark.tag.edit.screen.and_value1_more',
          <String, String>{'value1': '$count'}),
      note: note,
      cancelLabel: cancelLabel,
      saveLabel: saveLabel,
      cancelKey: cancelKey,
      saveKey: saveKey,
    ),
  );
}

/// Buttons, preview, progress and undo for a planned tag change.
class TagBatchPanel extends StatefulWidget {
  const TagBatchPanel({
    super.key,
    required this.rows,
    required this.actionDescription,
    this.onChanged,
    this.minGap = kTagBatchMinGap,
    this.wait,
    this.keyPrefix = 'tag-batch',
  });

  /// Every fic the change will touch.
  final List<TagChangeRow> rows;

  /// A plain line for the activity log, such as "renamed tag X to Y".
  final String actionDescription;

  /// Called after a change or an undo, so the screen can read the library again.
  final Future<void> Function()? onChanged;

  /// The gap between AO3 requests. Tests use zero.
  final Duration minGap;

  /// The wait function. Tests use one that returns at once.
  final TagBatchWait? wait;

  final String keyPrefix;

  @override
  State<TagBatchPanel> createState() => _TagBatchPanelState();
}

class _TagBatchPanelState extends State<TagBatchPanel> {
  bool _busy = false;
  TagBatchProgress? _progress;
  String? _message;
  String? _localUndoBatchId;
  BookmarkTagBatchRunner? _runner;

  List<TagChangeRow> get _ao3Rows => widget.rows
      .where((TagChangeRow row) => canChangeBookmarkOnAo3(row.work))
      .toList(growable: false);

  Future<void> _saveToAo3() async {
    final List<TagChangeRow> ao3Rows = _ao3Rows;
    if (_busy || ao3Rows.isEmpty) {
      return;
    }
    final bool? go = await showTagBatchPreviewDialog(
      context,
      rows: widget.rows,
      title: tr('tag.batch.preview_title'),
      intro: tr('tag.batch.preview_intro', <String, String>{
        'value1': '${widget.rows.length}',
        'value2': widget.rows.length == 1 ? '' : 's',
      }),
      note: _ao3Note(ao3Rows.length),
      saveLabel: tr('screen.tags.bookmark.tag.edit.screen.save_to_ao3'),
      cancelLabel: tr('common.cancel'),
      saveKey: ValueKey<String>('${widget.keyPrefix}-preview-save'),
      cancelKey: ValueKey<String>('${widget.keyPrefix}-preview-cancel'),
    );
    if (go != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final Ao3PageSource? source = Ao3WriteSource.shared;
    if (source == null) {
      setState(() {
        _message = tr('tag.batch.no_connection');
        _localUndoBatchId = null;
      });
      return;
    }

    List<TagChangeRow> queue = List<TagChangeRow>.of(ao3Rows);
    int saved = 0;
    int unchanged = 0;
    int failed = 0;
    int skipped = 0;
    bool cancelled = false;
    String? stopped;
    final List<TagChangeRow> savedRows = <TagChangeRow>[];
    String? testTitle;

    BookmarkTagBatchRunner makeRunner() => BookmarkTagBatchRunner(
          source: source,
          workDao: scope.workDao,
          store: TagEditStore.fromAppDatabase(scope.database),
          activityLog: ActivityLog(rootFolder: scope.rootFolder),
          minGap: widget.minGap,
          wait: widget.wait,
          onProgress: _onProgress,
          onConflict: _askConflict,
        );

    void addResult(TagBatchResult result) {
      saved += result.saved;
      unchanged += result.unchanged;
      failed += result.failed;
      skipped += result.skipped;
      cancelled = cancelled || result.cancelled;
      if (result.stoppedMessage != null) {
        stopped = result.stoppedMessage;
      }
      savedRows.addAll(result.savedRows);
    }

    setState(() {
      _busy = true;
      _message = null;
      _localUndoBatchId = null;
      _progress = null;
    });

    if (queue.length > 1) {
      final Work? test = await showBookmarkTagTestPicker(
        context: context,
        works: <Work>[for (final TagChangeRow row in queue) row.work],
        title: tr(
            'screen.tags.bookmark.tag.edit.screen.pick_one_bookmark_for_live_test'),
        intro: tr(
            'screen.tags.bookmark.tag.edit.screen.fic_tracker_will_save_this_one'),
        cancelLabel: tr('common.cancel'),
        keyFor: (Work work) => ValueKey<String>(
            '${widget.keyPrefix}-test-${work.id ?? work.title}'),
        cancelKey: ValueKey<String>('${widget.keyPrefix}-test-cancel'),
        subtitleFor: (Work work) => work.bookmarkTags.isEmpty
            ? tr('screen.tags.bookmark.tag.edit.screen.no_bookmark_tags_yet')
            : work.bookmarkTags.map((dynamic tag) => tag.name).join(', '),
      );
      if (test == null || !mounted) {
        setState(() => _busy = false);
        return;
      }
      final TagChangeRow chosen = widget.rows.firstWhere(
        (TagChangeRow row) =>
            row.work.id == test.id && row.work.title == test.title,
      );
      testTitle = test.title;
      final BookmarkTagBatchRunner runner = makeRunner();
      _runner = runner;
      final TagBatchResult firstResult =
          await runner.run(<TagChangeRow>[chosen], askOnConflict: false);
      _runner = null;
      addResult(firstResult);
      if (!mounted) {
        return;
      }
      if (firstResult.cancelled ||
          firstResult.failed > 0 ||
          firstResult.stoppedMessage != null) {
        setState(() {
          _busy = false;
          _progress = null;
          _message = _resultMessage(
            saved: saved,
            unchanged: unchanged,
            failed: failed,
            skipped: skipped,
            cancelled: cancelled,
            stopped: stopped,
          );
        });
        await _finish(saved > 0);
        return;
      }
      queue =
          queue.where((TagChangeRow row) => row.work.id != test.id).toList();
      final bool? carryOn = await showBookmarkTestWorkedDialog(
        context: context,
        title: tr('screen.tags.bookmark.tag.edit.screen.the_test_worked'),
        content: tr(
            'screen.tags.bookmark.tag.edit.screen.ao3_saved_the_tags_on_value1',
            <String, String>{
              'value1': testTitle,
              'value2': '${queue.length}',
              'value3': queue.length == 1 ? '' : 's',
              'value4': queue.length == 1 ? 'it' : 'them',
            }),
        stopLabel: tr('screen.tags.bookmark.tag.edit.screen.stop_here'),
        continueLabel: tr('screen.tags.bookmark.tag.edit.screen.save_value1',
            <String, String>{'value1': queue.length == 1 ? 'it' : 'them'}),
        stopKey: ValueKey<String>('${widget.keyPrefix}-test-stop'),
        continueKey: ValueKey<String>('${widget.keyPrefix}-test-continue'),
      );
      if (carryOn != true || !mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _message = _resultMessage(
            saved: saved,
            unchanged: unchanged,
            failed: failed,
            skipped: skipped,
            cancelled: cancelled,
            stopped: stopped,
          );
        });
        await _finish(saved > 0);
        return;
      }
    }

    if (queue.isNotEmpty && mounted) {
      final BookmarkTagBatchRunner runner = makeRunner();
      _runner = runner;
      final TagBatchResult result = await runner.run(queue);
      _runner = null;
      addResult(result);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _progress = null;
      _message = _resultMessage(
        saved: saved,
        unchanged: unchanged,
        failed: failed,
        skipped: skipped,
        cancelled: cancelled,
        stopped: stopped,
      );
    });
    await _finish(saved > 0);
  }

  String _ao3Note(int ao3Count) {
    final String estimate = tagBatchEstimateText(
        tagBatchEstimatedTime(ao3Count, minGap: widget.minGap));
    final String base = tr('tag.batch.preview_note_ao3', <String, String>{
      'value1': estimate,
    });
    if (ao3Count < widget.rows.length) {
      return '$base\n${tr('tag.batch.preview_note_no_ao3', <String, String>{
            'value1': '${widget.rows.length - ao3Count}',
          })}';
    }
    return base;
  }

  String _resultMessage({
    required int saved,
    required int unchanged,
    required int failed,
    required int skipped,
    required bool cancelled,
    required String? stopped,
  }) {
    if (stopped != null) {
      return tr('tag.batch.result.stopped', <String, String>{
        'value1': '$saved',
        'value2': stopped,
      });
    }
    if (cancelled) {
      return tr('tag.batch.result.cancelled', <String, String>{
        'value1': '$saved',
        'value2': '$failed',
      });
    }
    return tr('tag.batch.result.done', <String, String>{
      'value1': '$saved',
      'value2': '$unchanged',
      'value3': '$failed',
      'value4': '$skipped',
    });
  }

  Future<void> _finish(bool changed) async {
    final AppScope scope = AppScope.of(context);
    if (changed) {
      scope.libraryRevision.value++;
    }
    final Future<void> Function()? callback = widget.onChanged;
    if (callback != null) {
      await callback();
    }
  }

  void _onProgress(TagBatchProgress progress) {
    if (!mounted) {
      return;
    }
    setState(() => _progress = progress);
  }

  void _togglePause() {
    final BookmarkTagBatchRunner? runner = _runner;
    if (runner == null) {
      return;
    }
    if (runner.isPaused) {
      runner.resume();
    } else {
      runner.pause();
    }
    setState(() {});
  }

  void _cancelRun() {
    _runner?.cancel();
  }

  Future<TagConflictChoice?> _askConflict(BookmarkEditPreview preview) {
    return showDialog<TagConflictChoice>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => AlertDialog(
        title: Text(
            tr('screen.tags.bookmark.tag.edit.screen.ao3_has_different_tags')),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('"${preview.work.title}"',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 10),
              Text(tr('screen.tags.bookmark.tag.edit.screen.tags_on_ao3_now')),
              Text(preview.onAo3Tags.isEmpty
                  ? tr('tag.batch.none')
                  : preview.onAo3Tags.join(', ')),
              const SizedBox(height: 10),
              Text(tr(
                  'screen.tags.bookmark.tag.edit.screen.tags_in_fic_tracker')),
              Text(preview.inAppTags.isEmpty
                  ? tr('tag.batch.none')
                  : preview.inAppTags.join(', ')),
              const SizedBox(height: 10),
              Text(
                tr('screen.tags.bookmark.tag.edit.screen.something_changed_this_bookmark_after_the'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: ValueKey<String>('${widget.keyPrefix}-conflict-cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          TextButton(
            key: ValueKey<String>('${widget.keyPrefix}-conflict-keep'),
            onPressed: () =>
                Navigator.of(context).pop(TagConflictChoice.keepAo3),
            child:
                Text(tr('screen.tags.bookmark.tag.edit.screen.keep_ao3_tags')),
          ),
          FilledButton(
            key: ValueKey<String>('${widget.keyPrefix}-conflict-mine'),
            onPressed: () =>
                Navigator.of(context).pop(TagConflictChoice.saveMine),
            child:
                Text(tr('screen.tags.bookmark.tag.edit.screen.save_my_tags')),
          ),
        ],
      ),
    );
  }

  Future<void> _applyLocal() async {
    if (_busy || widget.rows.isEmpty) {
      return;
    }
    final bool? go = await showTagBatchPreviewDialog(
      context,
      rows: widget.rows,
      title: tr('tag.batch.preview_title'),
      intro: tr('tag.batch.preview_intro', <String, String>{
        'value1': '${widget.rows.length}',
        'value2': widget.rows.length == 1 ? '' : 's',
      }),
      note: tr('tag.batch.preview_note_local'),
      saveLabel: tr('tag.batch.apply_app_only'),
      cancelLabel: tr('common.cancel'),
      saveKey: ValueKey<String>('${widget.keyPrefix}-local-save'),
      cancelKey: ValueKey<String>('${widget.keyPrefix}-local-cancel'),
    );
    if (go != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() {
      _busy = true;
      _message = null;
      _localUndoBatchId = null;
      _progress = null;
    });
    try {
      final TagLocalApplyResult result = await TagLocalTagService(
        workDao: scope.workDao,
        history: TagLocalHistoryStore.fromAppDatabase(scope.database),
        activityLog: ActivityLog(rootFolder: scope.rootFolder),
      ).apply(rows: widget.rows, description: widget.actionDescription);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _localUndoBatchId = result.count == 0 ? null : result.batchId;
        _message = tr('tag.batch.result.local', <String, String>{
          'value1': '${result.count}',
        });
      });
      await _finish(result.count > 0);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _message = tr('tag.batch.result.local_failed', <String, String>{
          'value1': describeProblem(error).message,
        });
      });
    }
  }

  Future<void> _undoLocal() async {
    final String? batchId = _localUndoBatchId;
    if (batchId == null || _busy) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() => _busy = true);
    try {
      final int count = await TagLocalTagService(
        workDao: scope.workDao,
        history: TagLocalHistoryStore.fromAppDatabase(scope.database),
        activityLog: ActivityLog(rootFolder: scope.rootFolder),
      ).undoBatch(batchId);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _localUndoBatchId = null;
        _message = tr('tag.batch.undone_local', <String, String>{
          'value1': '$count',
        });
      });
      await _finish(count > 0);
    } on Object {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
    }
  }

  String _progressText(TagBatchProgress p) {
    final int total = p.total;
    final int done = p.done.clamp(0, total);
    if (p.paused) {
      return tr('tag.batch.progress.paused', <String, String>{
        'value1': '$done',
        'value2': '$total',
        'value3': p.currentTitle,
      });
    }
    if (p.currentTitle.isNotEmpty) {
      return tr('tag.batch.progress.saving', <String, String>{
        'value1': '${math.min(total, done + 1)}',
        'value2': '$total',
        'value3': p.currentTitle,
      });
    }
    return tr('tag.batch.progress.done', <String, String>{
      'value1': '$done',
      'value2': '$total',
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<TagChangeRow> ao3Rows = _ao3Rows;
    final TagBatchProgress? progress = _progress;
    final bool busy = _busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              key: ValueKey<String>('${widget.keyPrefix}-save-ao3'),
              onPressed: busy || ao3Rows.isEmpty ? null : _saveToAo3,
              icon: const Icon(Icons.cloud_upload_outlined),
              label:
                  Text(tr('screen.tags.bookmark.tag.edit.screen.save_to_ao3')),
            ),
            OutlinedButton.icon(
              key: ValueKey<String>('${widget.keyPrefix}-apply-local'),
              onPressed: busy || widget.rows.isEmpty ? null : _applyLocal,
              icon: const Icon(Icons.edit_outlined),
              label: Text(tr('tag.batch.apply_app_only')),
            ),
          ],
        ),
        if (ao3Rows.length < widget.rows.length) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            tr('tag.batch.no_ao3_note', <String, String>{
              'value1': '${widget.rows.length - ao3Rows.length}',
            }),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        if (ao3Rows.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            tr('tag.batch.estimate_label', <String, String>{
              'value1': tagBatchEstimateText(tagBatchEstimatedTime(
                ao3Rows.length,
                minGap: widget.minGap,
              )),
            }),
            key: ValueKey<String>('${widget.keyPrefix}-estimate'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        if (busy && progress != null) ...<Widget>[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: progress.fraction),
          const SizedBox(height: 8),
          Text(
            _progressText(progress),
            key: ValueKey<String>('${widget.keyPrefix}-progress'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: <Widget>[
              OutlinedButton(
                key: ValueKey<String>('${widget.keyPrefix}-pause'),
                onPressed: _togglePause,
                child: Text(progress.paused
                    ? tr('tag.batch.resume')
                    : tr('tag.batch.pause')),
              ),
              TextButton(
                key: ValueKey<String>('${widget.keyPrefix}-cancel'),
                onPressed: _cancelRun,
                child: Text(tr('common.cancel')),
              ),
            ],
          ),
        ] else if (busy) ...<Widget>[
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(tr('tag.batch.starting'),
              key: ValueKey<String>('${widget.keyPrefix}-progress')),
        ],
        if (_message != null) ...<Widget>[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _message!,
                  key: ValueKey<String>('${widget.keyPrefix}-result'),
                  style: theme.textTheme.bodyMedium,
                ),
                if (_localUndoBatchId != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: ValueKey<String>('${widget.keyPrefix}-undo-local'),
                      onPressed: busy ? null : _undoLocal,
                      icon: const Icon(Icons.undo),
                      label: Text(tr('tag.batch.undo')),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// A compact list of every fic a plan will change, with tags before and after.
class TagChangePreviewList extends StatelessWidget {
  const TagChangePreviewList({
    super.key,
    required this.rows,
    this.keyPrefix = 'tag-preview-row',
  });

  final List<TagChangeRow> rows;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final TagChangeRow row in rows)
          Padding(
            key: ValueKey<String>('$keyPrefix-${row.work.id ?? row.title}'),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(row.title, style: theme.textTheme.bodyMedium),
                Text(
                  tr('tag.batch.before', <String, String>{
                    'value1': row.beforeText.isEmpty
                        ? tr('tag.batch.none')
                        : row.beforeText,
                  }),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  tr('tag.batch.after', <String, String>{
                    'value1': row.afterText.isEmpty
                        ? tr('tag.batch.none')
                        : row.afterText,
                  }),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
