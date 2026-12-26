/// Lets me choose a reading status for fics whose AO3 bookmark has no status
/// tag. I can choose one status for each fic, or set all of them at once.
///
/// It also has an option to add the chosen status as a tag on the original AO3
/// bookmark. That option is off by default. When it is on, nothing is sent to
/// AO3 until I confirm a preview. For more than one bookmark, I pick one for a
/// live test first, and then confirm the rest.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/fetch/ao3_source_status.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/ao3/fetch/request_gate.dart';
import '../../core/ao3/write/bookmark_tag_writer.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/enums.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/safety/activity_log.dart';
import '../../core/sync/bookmark_status.dart';
import '../../core/sync/status_choice_store.dart';
import '../../core/sync/status_tag_saver.dart';
import '../../core/tags/tag_edit_store.dart';
import '../tags/bookmark_tag_dialogs.dart';

class StatusChoiceScreen extends StatefulWidget {
  const StatusChoiceScreen({super.key, required this.workIds});

  /// The fics that have no reading status tag on AO3 yet.
  final List<int> workIds;

  static Future<void> open(BuildContext context, List<int> workIds) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => StatusChoiceScreen(workIds: workIds),
      ),
    );
  }

  @override
  State<StatusChoiceScreen> createState() => _StatusChoiceScreenState();
}

class _StatusChoiceScreenState extends State<StatusChoiceScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<Work> _works = const <Work>[];
  final Map<int, ReadingStatus> _choices = <int, ReadingStatus>{};
  ReadingStatus? _allChoice;
  bool _addToAo3 = false;
  bool _stop = false;
  String _progress = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final List<Work> works = await scope.workDao.findByIds(widget.workIds);
      if (!mounted) {
        return;
      }
      setState(() {
        _works = works;
        _choices
          ..clear()
          ..addEntries(works.map((Work work) =>
              MapEntry<int, ReadingStatus>(work.id!, work.readingStatus)));
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = tr('screen.status.choice.load_error',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  void _setAll(ReadingStatus? value) {
    if (value == null) {
      return;
    }
    setState(() {
      _allChoice = value;
      for (final Work work in _works) {
        _choices[work.id!] = value;
      }
    });
  }

  bool _hasBookmark(Work work) =>
      work.bookmarkId != null &&
      work.bookmarkId!.trim().isNotEmpty &&
      WorkSources.isMyOwnBookmark(work.importSource);

  String get _wordFic => _works.length == 1
      ? tr('screen.status.choice.word_fic')
      : tr('screen.status.choice.word_fics');

  String _bookmarks(int count) => count == 1
      ? tr('screen.status.choice.word_bookmark')
      : tr('screen.status.choice.word_bookmarks');

  String _bookmarksWere(int count) => count == 1
      ? tr('screen.status.choice.word_bookmark_was')
      : tr('screen.status.choice.word_bookmarks_were');

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final StatusChoiceStore choiceStore = StatusChoiceStore(scope.settingsDao);
    final Map<int, ReadingStatus> choices = <int, ReadingStatus>{
      for (final Work work in _works)
        work.id!: _choices[work.id!] ?? work.readingStatus,
    };
    List<_StatusTarget> targets = <_StatusTarget>[
      if (_addToAo3)
        for (final Work work in _works)
          if (_hasBookmark(work))
            _StatusTarget(work: work, status: choices[work.id!]!),
    ];

    setState(() {
      _saving = true;
      _error = null;
      _stop = false;
      _progress = '';
    });
    // Save the statuses in the app first, so they stay saved even if the AO3
    // step is skipped, cancelled or fails.
    try {
      for (final Work work in _works) {
        final ReadingStatus wanted = choices[work.id!]!;
        if (wanted != work.readingStatus) {
          await scope.workDao.setReadingStatus(work.id!, wanted);
        }
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _error = tr('screen.status.choice.save_error',
            <String, String>{'value1': describeProblem(error).message});
      });
      return;
    }
    if (!mounted) {
      return;
    }
    scope.libraryRevision.value++;
    try {
      await choiceStore.remember(<int>[
        for (final Work work in _works) work.id!,
      ]);
    } on Object {
      // The statuses are saved. A missing marker only means the choice may be
      // offered again after a later sync.
    }
    if (!mounted) {
      return;
    }

    if (!_addToAo3) {
      Navigator.of(context).pop();
      return;
    }

    if (targets.isEmpty) {
      setState(() => _saving = false);
      await _showSummary(
        added: 0,
        already: 0,
        failed: 0,
        notSent: 0,
        stopped: false,
        firstError: null,
        note: tr('screen.status.choice.summary_note_not_yours'),
      );
      return;
    }
    final Ao3PageSource? source = Ao3WriteSource.shared;
    if (source == null) {
      setState(() => _saving = false);
      await _showSummary(
        added: 0,
        already: 0,
        failed: 0,
        notSent: 0,
        stopped: false,
        firstError: null,
        note: tr('screen.status.choice.summary_note_no_source'),
      );
      return;
    }

    // Each bookmark needs at most two AO3 requests: one read and one save.
    // Leave the rest for a new app session instead of hitting the session
    // request limit halfway through.
    int deferred = 0;
    final RequestGate? gate = gateOf(source);
    if (gate != null && gate.maxRequests > 0) {
      final int left = (gate.maxRequests - gate.requestsThisSession) ~/ 2;
      final int allowed = left < 0 ? 0 : left;
      if (allowed < targets.length) {
        deferred = targets.length - allowed;
        targets = targets.take(allowed).toList();
      }
    }
    final String limitNote =
        tr('screen.status.choice.summary_note_limit', <String, String>{
      'value1': '$deferred',
      'value2': _bookmarksWere(deferred),
    });

    if (targets.isEmpty) {
      setState(() => _saving = false);
      await _showSummary(
        added: 0,
        already: 0,
        failed: 0,
        notSent: deferred,
        stopped: false,
        firstError: null,
        note: limitNote,
      );
      return;
    }

    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => BookmarkTagPreviewDialog(
        rows: <BookmarkTagPreviewRow>[
          for (final _StatusTarget target in targets) _previewRow(target),
        ],
        title: tr('screen.status.choice.preview_title'),
        intro: tr('screen.status.choice.preview_intro'),
        beforeLabel: (String tags) =>
            tr('screen.status.choice.before', <String, String>{'value1': tags}),
        afterLabel: (String tags) =>
            tr('screen.status.choice.after', <String, String>{'value1': tags}),
        moreLabel: (int count) => tr(
            'screen.status.choice.more', <String, String>{'value1': '$count'}),
        note: tr('screen.status.choice.preview_note'),
        cancelLabel: tr('common.cancel'),
        saveLabel: tr('screen.status.choice.save_to_ao3'),
        cancelKey: const ValueKey<String>('status-ao3-cancel'),
        saveKey: const ValueKey<String>('status-ao3-preview-save'),
      ),
    );
    if (!mounted) {
      return;
    }
    if (go != true) {
      // The statuses are already saved. Stop here.
      setState(() => _saving = false);
      Navigator.of(context).pop();
      return;
    }

    // For more than one bookmark, pick one for a live test before the rest
    // are sent.
    List<_StatusTarget> queue = targets;
    if (queue.length > 1) {
      final Map<int, _StatusTarget> byId = <int, _StatusTarget>{
        for (final _StatusTarget target in queue) target.work.id!: target,
      };
      final Work? picked = await showBookmarkTagTestPicker(
        context: context,
        works: <Work>[for (final _StatusTarget target in queue) target.work],
        title: tr('screen.status.choice.test_pick_title'),
        intro: tr('screen.status.choice.test_pick_intro'),
        cancelLabel: tr('common.cancel'),
        cancelKey: const ValueKey<String>('status-test-cancel'),
        keyFor: (Work work) => ValueKey<String>('status-test-${work.id}'),
        subtitleFor: (Work work) {
          final ReadingStatus status = choices[work.id!] ?? work.readingStatus;
          final String tags = work.bookmarkTags.isEmpty
              ? tr('screen.status.choice.no_bookmark_tags')
              : work.bookmarkTags.map((Tag tag) => tag.name).join(', ');
          return tr('screen.status.choice.test_pick_subtitle',
              <String, String>{'value1': status.label, 'value2': tags});
        },
      );
      if (!mounted) {
        return;
      }
      if (picked == null || picked.id == null || !byId.containsKey(picked.id)) {
        // The statuses are already saved. Stop here.
        setState(() => _saving = false);
        Navigator.of(context).pop();
        return;
      }
      final _StatusTarget test = byId[picked.id!]!;
      queue = <_StatusTarget>[
        test,
        ...queue.where((_StatusTarget item) => item.work.id != test.work.id),
      ];
    }

    final StatusTagSaver saver = StatusTagSaver(
      source: source,
      workDao: scope.workDao,
      store: TagEditStore.fromAppDatabase(scope.database),
      activityLog: ActivityLog(rootFolder: scope.rootFolder),
    );
    int added = 0;
    int already = 0;
    int failed = 0;
    int notSent = deferred;
    String? firstError;
    bool stopped = false;

    // A bulk change sends one bookmark first. The rest wait for my OK. If a
    // bookmark turns out to already have a status tag, the next one is tested.
    if (queue.length > 1) {
      while (queue.isNotEmpty) {
        final _StatusTarget test = queue.removeAt(0);
        if (mounted) {
          setState(() => _progress = tr('screen.status.choice.testing_one',
              <String, String>{'value1': test.work.title}));
        }
        final StatusTagSaveResult result =
            await saver.save(test.work, test.status);
        if (!mounted) {
          return;
        }
        if (result.isAdded) {
          added++;
        } else if (result.isFailed) {
          failed++;
          firstError = result.message;
          stopped = true;
          notSent += queue.length;
          queue = <_StatusTarget>[];
          break;
        } else if (result.kind == StatusTagSaveKind.alreadyHasStatus) {
          already++;
          continue;
        } else {
          notSent++;
          continue;
        }
        if (queue.isEmpty) {
          break;
        }
        final bool? carryOn = await showBookmarkTestWorkedDialog(
          context: context,
          title: tr('screen.status.choice.test_worked_title'),
          content: tr('screen.status.choice.test_worked_body', <String, String>{
            'value1': test.work.title,
            'value2': '${queue.length}',
            'value3': _bookmarks(queue.length),
          }),
          stopLabel: tr('screen.status.choice.stop_here'),
          continueLabel: tr('screen.status.choice.add_more',
              <String, String>{'value1': '${queue.length}'}),
          stopKey: const ValueKey<String>('status-test-stop'),
          continueKey: const ValueKey<String>('status-test-continue'),
        );
        if (!mounted) {
          return;
        }
        if (carryOn != true) {
          stopped = true;
          notSent += queue.length;
          queue = <_StatusTarget>[];
        }
        break;
      }
    }

    for (int index = 0; index < queue.length; index++) {
      if (_stop || !mounted) {
        stopped = true;
        notSent += queue.length - index;
        break;
      }
      final _StatusTarget target = queue[index];
      setState(() =>
          _progress = tr('screen.status.choice.adding_tag_of', <String, String>{
            'value1': '${index + 1}',
            'value2': '${queue.length}',
            'value3': target.work.title,
          }));
      final StatusTagSaveResult result =
          await saver.save(target.work, target.status);
      if (!mounted) {
        return;
      }
      if (result.isAdded) {
        added++;
      } else if (result.isFailed) {
        failed++;
        firstError = result.message;
        stopped = true;
        notSent += queue.length - index - 1;
        break;
      } else if (result.kind == StatusTagSaveKind.alreadyHasStatus) {
        already++;
      } else {
        notSent++;
      }
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      _progress = '';
      _stop = false;
    });
    await _showSummary(
      added: added,
      already: already,
      failed: failed,
      notSent: notSent,
      stopped: stopped,
      firstError: firstError,
      note: deferred > 0 ? limitNote : null,
    );
  }

  BookmarkTagPreviewRow _previewRow(_StatusTarget target) {
    final List<String> before =
        target.work.bookmarkTags.map((Tag tag) => tag.name).toList();
    final List<String> after = withStatusTag(before, target.status) ?? before;
    return BookmarkTagPreviewRow(
      title: target.work.title,
      before: before.isEmpty ? '(none)' : before.join(', '),
      after: after.isEmpty ? '(none)' : after.join(', '),
    );
  }

  Future<void> _showSummary({
    required int added,
    required int already,
    required int failed,
    required int notSent,
    required bool stopped,
    required String? firstError,
    String? note,
  }) async {
    final String title = failed > 0 || stopped
        ? tr('screen.status.choice.summary_failed_title')
        : tr('screen.status.choice.summary_saved_title');
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(tr('screen.status.choice.summary_local', <String, String>{
              'value1': '${_works.length}',
              'value2': _wordFic,
            })),
            if (note != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(note),
            ],
            if (added > 0) ...<Widget>[
              const SizedBox(height: 6),
              Text(tr('screen.status.choice.summary_added', <String, String>{
                'value1': '$added',
                'value2': _bookmarks(added),
              })),
            ],
            if (already > 0) ...<Widget>[
              const SizedBox(height: 6),
              Text(tr('screen.status.choice.summary_already', <String, String>{
                'value1': '$already',
                'value2': _bookmarks(already),
                'value3': already == 1
                    ? tr('screen.status.choice.word_was')
                    : tr('screen.status.choice.word_were'),
              })),
            ],
            if (failed > 0) ...<Widget>[
              const SizedBox(height: 6),
              Text(tr('screen.status.choice.summary_failed', <String, String>{
                'value1': '$failed',
                'value2': failed == 1
                    ? tr('screen.status.choice.word_it_stays')
                    : tr('screen.status.choice.word_they_stay'),
              })),
            ],
            if (firstError != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(firstError),
            ],
            if (notSent > 0) ...<Widget>[
              const SizedBox(height: 6),
              Text(tr('screen.status.choice.summary_not_sent', <String, String>{
                'value1': '$notSent',
                'value2': _bookmarksWere(notSent),
              })),
            ],
          ],
        ),
        actions: <Widget>[
          FilledButton(
            key: const ValueKey<String>('status-ao3-done'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.close')),
          ),
        ],
      ),
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Widget _header(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr('screen.status.choice.intro', <String, String>{
            'value1': '${_works.length}',
            'value2': _works.length == 1
                ? tr('screen.status.choice.word_fic_has')
                : tr('screen.status.choice.word_fics_have'),
          }),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Text(tr('screen.status.choice.set_all'),
                style: theme.textTheme.titleSmall),
            const SizedBox(width: 12),
            DropdownButton<ReadingStatus>(
              key: const ValueKey<String>('status-all'),
              value: _allChoice,
              hint: Text(tr('screen.status.choice.choose_status')),
              items: ReadingStatus.values
                  .map(
                      (ReadingStatus status) => DropdownMenuItem<ReadingStatus>(
                            value: status,
                            child: Text(status.label),
                          ))
                  .toList(),
              onChanged: _saving ? null : _setAll,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: CheckboxListTile(
            key: const ValueKey<String>('status-choice-also-ao3'),
            value: _addToAo3,
            onChanged: _saving
                ? null
                : (bool? value) => setState(() => _addToAo3 = value ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(tr('screen.status.choice.also_ao3')),
            subtitle: Text(tr('screen.status.choice.also_ao3_note')),
          ),
        ),
      ],
    );
  }

  Widget _workCard(ThemeData theme, Work work) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(work.title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    tr('screen.status.choice.no_status_tag_line',
                        <String, String>{'value1': work.authorLine}),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<ReadingStatus>(
              key: ValueKey<String>('status-choice-${work.id}'),
              value: _choices[work.id] ?? work.readingStatus,
              items: ReadingStatus.values
                  .map(
                      (ReadingStatus status) => DropdownMenuItem<ReadingStatus>(
                            value: status,
                            child: Text(status.label),
                          ))
                  .toList(),
              onChanged: _saving
                  ? null
                  : (ReadingStatus? value) {
                      if (value == null) {
                        return;
                      }
                      setState(() {
                        _choices[work.id!] = value;
                        _allChoice = null;
                      });
                    },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // The user must choose a status or keep Pending before this closes. With
    // no fics to choose (empty list or load error), closing is allowed.
    return PopScope(
      canPop: !_loading && _works.isEmpty,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(tr('screen.status.choice.title')),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _works.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            key: const ValueKey<String>('status-choice-close'),
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(tr('common.close')),
                          ),
                        ],
                      ),
                    ),
                  )
                : _works.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(tr('screen.status.choice.empty')),
                              const SizedBox(height: 12),
                              FilledButton(
                                key: const ValueKey<String>(
                                    'status-choice-close'),
                                onPressed: () => Navigator.of(context).pop(),
                                child: Text(tr('common.close')),
                              ),
                            ],
                          ),
                        ),
                      )
                    : Column(
                        children: <Widget>[
                          Expanded(
                            child: ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                              itemCount: _works.length + 1,
                              itemBuilder: (BuildContext context, int index) {
                                if (index == 0) {
                                  return _header(theme);
                                }
                                return _workCard(theme, _works[index - 1]);
                              },
                            ),
                          ),
                          if (_saving && _addToAo3)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  const LinearProgressIndicator(),
                                  if (_progress.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(_progress,
                                          style: theme.textTheme.bodySmall),
                                    ),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                      key: const ValueKey<String>(
                                          'status-choice-stop'),
                                      onPressed: _stop
                                          ? null
                                          : () => setState(() => _stop = true),
                                      child: Text(tr(
                                          'screen.status.choice.stop_after')),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (_error != null)
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              child: Text(
                                _error!,
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: theme.colorScheme.error),
                              ),
                            ),
                          SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: FilledButton(
                                  key: const ValueKey<String>(
                                      'status-choice-save'),
                                  onPressed: _saving ? null : _save,
                                  child: Text(_saving
                                      ? tr('screen.status.choice.saving')
                                      : _addToAo3
                                          ? tr(
                                              'screen.status.choice.save_and_add')
                                          : tr(
                                              'screen.status.choice.save_statuses')),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
      ),
    );
  }
}

class _StatusTarget {
  const _StatusTarget({required this.work, required this.status});

  final Work work;
  final ReadingStatus status;
}
