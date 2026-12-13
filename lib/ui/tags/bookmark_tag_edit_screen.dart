/// Changing the tags on my own bookmark, in one place, with a preview first.
///
/// What this screen may and may not do:
/// - it changes my bookmark tags only;
/// - AO3's own work tags are shown read only;
/// - the notes, collections, private and rec settings are never edited here,
///   and the app sends them back exactly as AO3 had them;
/// - nothing is sent until I press "Save to AO3", after I have seen the change;
/// - a change that AO3 or the network refuses stays "Pending" until I try it
///   again;
/// - for more than one bookmark, one bookmark is saved as a live test first.
library;

import 'package:flutter/material.dart';

import '../../core/safety/activity_log.dart';

import '../../app.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/ao3/parse/parsed.dart';
import '../../core/ao3/write/bookmark_tag_writer.dart';
import '../../core/models/enums.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/tags/tag_edit_store.dart';
import '../work/work_edit_screen.dart' show TagEditor;
import '../../core/i18n/strings.dart';

class BookmarkTagEditScreen extends StatefulWidget {
  const BookmarkTagEditScreen({super.key, required this.works});

  /// The bookmarks to edit. Works without an AO3 bookmark are skipped.
  final List<Work> works;

  /// Opens the screen. True means at least one change was saved to AO3.
  static Future<bool?> open(BuildContext context, List<Work> works) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => BookmarkTagEditScreen(works: works),
      ),
    );
  }

  @override
  State<BookmarkTagEditScreen> createState() => _BookmarkTagEditScreenState();
}

class _BookmarkTagEditScreenState extends State<BookmarkTagEditScreen> {
  late final List<Work> _works;
  late final List<Work> _skipped;

  /// One bookmark: the tags it should have. More than one: tags to add.
  List<String> _tags = <String>[];
  final List<String> _removals = <String>[];
  List<String> _suggestions = <String>[];

  List<PlannedTagEdit> _waiting = <PlannedTagEdit>[];
  List<TagHistoryEntry> _history = <TagHistoryEntry>[];

  bool _busy = false;
  bool _stop = false;
  String _progress = '';
  int _savedCount = 0;
  String? _result;
  bool _savedAnything = false;

  bool get _single => _works.length == 1;

  @override
  void initState() {
    super.initState();
    _works = widget.works
        .where((Work work) =>
            work.bookmarkId != null && work.bookmarkId!.trim().isNotEmpty)
        .toList();
    _skipped =
        widget.works.where((Work work) => !_works.contains(work)).toList();
    if (_single) {
      _tags = _works.first.bookmarkTags
          .map((Tag tag) => tag.name)
          .toList(growable: true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final List<String> names =
          await scope.workDao.tagNames(kind: TagKind.bookmark, limit: 60);
      final TagEditStore store = TagEditStore.fromAppDatabase(scope.database);
      final List<PlannedTagEdit> waiting = await store.waiting();
      final List<TagHistoryEntry> history = await store.history(limit: 10);
      if (!mounted) {
        return;
      }
      setState(() {
        _suggestions = names;
        _waiting = waiting;
        _history = history;
      });
    } on Object {
      // Suggestions and history are a convenience. The editor works without.
    }
  }

  /// The tags a work should have after my edit.
  List<String> _wantedFor(Work work) {
    final List<String> current =
        work.bookmarkTags.map((Tag tag) => tag.name).toList(growable: true);
    if (_single) {
      return _tags;
    }
    final List<String> lowerRemoved = _removals
        .map((String name) => name.toLowerCase())
        .toList(growable: false);
    final List<String> result = current
        .where((String name) => !lowerRemoved.contains(name.toLowerCase()))
        .toList(growable: true);
    for (final String add in _tags) {
      final bool exists = result.any(
        (String name) => name.toLowerCase() == add.toLowerCase(),
      );
      if (!exists) {
        result.add(add);
      }
    }
    return result;
  }

  bool get _hasChange {
    for (final Work work in _works) {
      if (!sameTagNames(_wantedFor(work),
          work.bookmarkTags.map((Tag tag) => tag.name).toList())) {
        return true;
      }
    }
    return false;
  }

  // ------------------------------------------------------------------- saving

  Future<void> _startSave() async {
    if (_busy) {
      return;
    }
    if (_works.isEmpty) {
      _say(tr(
          'screen.tags.bookmark.tag.edit.screen.there_is_no_ao3_bookmark_to'));
      return;
    }
    if (!_hasChange) {
      _say(tr('screen.tags.bookmark.tag.edit.screen.the_tags_are_the_same_as'));
      return;
    }
    final Ao3PageSource? source = Ao3WriteSource.shared;
    if (source == null) {
      _say(
        tr('screen.tags.bookmark.tag.edit.screen.fic_tracker_cannot_reach_ao3_right'),
      );
      return;
    }

    final Map<int, List<String>> wanted = <int, List<String>>{
      for (final Work work in _works) work.id!: _wantedFor(work),
    };

    // The preview is the promise: nothing leaves until I have seen it.
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => _PreviewDialog(
        works: _works,
        wanted: wanted,
        isSingle: _single,
      ),
    );
    if (go != true || !mounted) {
      return;
    }

    final BookmarkTagWriter writer = BookmarkTagWriter(source: source);
    List<Work> queue = List<Work>.from(_works);

    // A bulk change asks for one live test first, so I can see what AO3 says
    // before the rest are touched.
    if (queue.length > 1) {
      final Work? test = await _pickTestWork(queue);
      if (test == null || !mounted) {
        return;
      }
      final bool ok = await _sendOne(writer, test, wanted[test.id]!);
      if (!mounted) {
        return;
      }
      if (!ok) {
        _say(
          tr('screen.tags.bookmark.tag.edit.screen.the_test_bookmark_was_not_saved'),
        );
        await _reload();
        return;
      }
      queue = queue.where((Work work) => work.id != test.id).toList();
      final bool? carryOn = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title:
              Text(tr('screen.tags.bookmark.tag.edit.screen.the_test_worked')),
          content: Text(
            tr(
                'screen.tags.bookmark.tag.edit.screen.ao3_saved_the_tags_on_value1',
                <String, String>{
                  'value1': test.title,
                  'value2': '${queue.length}',
                  'value3': queue.length == 1 ? '' : 's',
                  'value4': queue.length == 1 ? 'it' : 'them'
                }),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('screen.tags.bookmark.tag.edit.screen.stop_here')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr(
                  'screen.tags.bookmark.tag.edit.screen.save_value1',
                  <String, String>{
                    'value1': queue.length == 1 ? 'it' : 'them'
                  })),
            ),
          ],
        ),
      );
      if (carryOn != true || !mounted) {
        await _reload();
        return;
      }
    }

    setState(() {
      _busy = true;
      _stop = false;
      _savedCount = 0;
      _result = null;
      _progress = tr('screen.tags.bookmark.tag.edit.screen.starting');
    });

    for (final Work work in queue) {
      if (_stop || !mounted) {
        break;
      }
      setState(() => _progress = tr(
          'screen.tags.bookmark.tag.edit.screen.saving_value1',
          <String, String>{'value1': work.title}));
      await _sendOne(writer, work, wanted[work.id]!, askOnConflict: true);
    }

    if (!mounted) {
      return;
    }
    final bool stopped = _stop;
    setState(() {
      _busy = false;
      _progress = '';
      _result = stopped
          ? tr(
              'screen.tags.bookmark.tag.edit.screen.stopped_value1_bookmark_value2_saved_the',
              <String, String>{
                  'value1': '$_savedCount',
                  'value2': _savedCount == 1
                      ? tr('screen.tags.bookmark.tag.edit.screen.was')
                      : tr('screen.tags.bookmark.tag.edit.screen.were')
                })
          : tr(
              'screen.tags.bookmark.tag.edit.screen.finished_value1_bookmark_value2_saved_to',
              <String, String>{
                  'value1': '$_savedCount',
                  'value2': _savedCount == 1
                      ? tr('screen.tags.bookmark.tag.edit.screen.was')
                      : tr('screen.tags.bookmark.tag.edit.screen.were')
                });
    });
    await _reload();
    if (_savedAnything && mounted) {
      AppScope.of(context).libraryRevision.value++;
    }
  }

  /// Reads one bookmark, asks about a difference, then saves.
  ///
  /// Returns true when AO3 accepted the change, or when there was nothing to
  /// change. A failure is written to the waiting list and reported.
  Future<bool> _sendOne(
    BookmarkTagWriter writer,
    Work work,
    List<String> wanted, {
    bool askOnConflict = false,
  }) async {
    final AppScope scope = AppScope.of(context);
    final TagEditStore store = TagEditStore.fromAppDatabase(scope.database);
    final List<String> mine =
        work.bookmarkTags.map((Tag tag) => tag.name).toList();
    int? plannedId;
    try {
      plannedId = await store.plan(
        bookmarkId: work.bookmarkId!,
        workId: work.id,
        workTitle: work.title,
        before: mine,
        after: wanted,
      );
      await store.markSending(plannedId);

      final BookmarkEditPreview preview =
          await writer.prepare(work, wantedTags: wanted);

      List<String> goingToSend = wanted;
      if (preview.hasConflict && askOnConflict) {
        final _ConflictChoice? choice = await _askAboutConflict(preview);
        if (!mounted || choice == null) {
          await store.markFailed(
            plannedId,
            tr('screen.tags.bookmark.tag.edit.screen.stopped_before_saving_because_ao3_had'),
          );
          return false;
        }
        if (choice == _ConflictChoice.keepAo3) {
          goingToSend = preview.onAo3Tags;
          if (sameTagNames(preview.onAo3Tags, mine)) {
            // AO3 changed and I kept its tags: nothing to send.
            await store.forget(plannedId);
            await _rememberLocalTags(scope, work, preview.onAo3Tags);
            return true;
          }
        }
      }

      if (sameTagNames(preview.onAo3Tags, goingToSend)) {
        // AO3 already has these tags, so no request is made.
        await store.forget(plannedId);
        await _rememberLocalTags(scope, work, goingToSend);
        return true;
      }

      await writer.save(BookmarkEditPreview(
        work: work,
        wantedTags: goingToSend,
        onAo3Tags: preview.onAo3Tags,
        inAppTags: preview.inAppTags,
        address: preview.address,
        page: preview.page,
      ));
      await store.markSent(plannedId);
      await _rememberLocalTags(scope, work, goingToSend);
      try {
        await ActivityLog(rootFolder: scope.rootFolder).add(
          kind: ActivityKind.tagEdit,
          action: tr(
              'screen.tags.bookmark.tag.edit.screen.changed_bookmark_tags_on_ao3'),
          summary: tr(
              'screen.tags.bookmark.tag.edit.screen.value1_ao3_accepted_the_change',
              <String, String>{'value1': work.title}),
        );
      } on Object {
        // The AO3 change is the important part.
      }
      if (mounted) {
        setState(() {
          _savedCount++;
          _savedAnything = true;
        });
      }
      return true;
    } on Ao3NeedsSignIn catch (error) {
      await _fail(
          store,
          plannedId,
          error.message ??
              tr('screen.tags.bookmark.tag.edit.screen.ao3_asked_for_sign_in_please'));
      return false;
    } on Ao3RateLimited catch (error) {
      final int minutes = ((error.retryAfter?.inSeconds ?? 60) / 60).ceil();
      await _fail(
        store,
        plannedId,
        tr(
            'screen.tags.bookmark.tag.edit.screen.ao3_asked_the_app_to_slow',
            <String, String>{
              'value1': '$minutes',
              'value2': minutes == 1 ? '' : 's'
            }),
      );
      return false;
    } on Ao3NetworkError catch (error) {
      await _fail(store, plannedId, error.message);
      return false;
    } on Ao3NotFound {
      await _fail(
        store,
        plannedId,
        tr('screen.tags.bookmark.tag.edit.screen.ao3_no_longer_shows_this_bookmark'),
      );
      return false;
    } on Ao3ParseException catch (error) {
      await _fail(store, plannedId, error.message);
      return false;
    } on Object catch (error) {
      await _fail(
          store,
          plannedId,
          tr('screen.tags.bookmark.tag.edit.screen.the_change_did_not_finish_value1',
              <String, String>{'value1': '$error'}));
      return false;
    }
  }

  Future<void> _fail(TagEditStore store, int? plannedId, String message) async {
    if (plannedId != null) {
      await store.markFailed(plannedId, message);
    }
    if (mounted) {
      setState(() => _result = message);
    }
  }

  /// Keeps the app's copy in step with AO3, so the next sync has no surprise.
  Future<void> _rememberLocalTags(
    AppScope scope,
    Work work,
    List<String> names,
  ) async {
    try {
      await scope.workDao.update(_withBookmarkTags(work, names));
    } on Object {
      // The tags are on AO3. The app catches up on the next sync.
    }
  }

  Future<void> _reload() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    try {
      final TagEditStore store = TagEditStore.fromAppDatabase(scope.database);
      final List<PlannedTagEdit> waiting = await store.waiting();
      final List<TagHistoryEntry> history = await store.history(limit: 10);
      if (!mounted) {
        return;
      }
      setState(() {
        _waiting = waiting;
        _history = history;
      });
    } on Object {
      // The lists are a convenience.
    }
  }

  Future<Work?> _pickTestWork(List<Work> works) async {
    return showDialog<Work>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr(
            'screen.tags.bookmark.tag.edit.screen.pick_one_bookmark_for_live_test')),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                tr('screen.tags.bookmark.tag.edit.screen.fic_tracker_will_save_this_one'),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: <Widget>[
                    for (final Work work in works)
                      ListTile(
                        dense: true,
                        title: Text(work.title,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          work.bookmarkTags.isEmpty
                              ? tr(
                                  'screen.tags.bookmark.tag.edit.screen.no_bookmark_tags_yet')
                              : work.bookmarkTags
                                  .map((Tag tag) => tag.name)
                                  .join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.of(context).pop(work),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
        ],
      ),
    );
  }

  Future<_ConflictChoice?> _askAboutConflict(BookmarkEditPreview preview) {
    return showDialog<_ConflictChoice>(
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
                  ? '(none)'
                  : preview.onAo3Tags.join(', ')),
              const SizedBox(height: 10),
              Text(tr(
                  'screen.tags.bookmark.tag.edit.screen.tags_in_fic_tracker')),
              Text(preview.inAppTags.isEmpty
                  ? '(none)'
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
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(_ConflictChoice.keepAo3),
            child:
                Text(tr('screen.tags.bookmark.tag.edit.screen.keep_ao3_tags')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(_ConflictChoice.saveMine),
            child:
                Text(tr('screen.tags.bookmark.tag.edit.screen.save_my_tags')),
          ),
        ],
      ),
    );
  }

  void _say(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _result = message);
  }

  // ------------------------------------------------------------------ widgets

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('screen.reader.reader.details.panel.bookmark_tags')),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton(
              onPressed: _busy ? null : _startSave,
              child:
                  Text(tr('screen.tags.bookmark.tag.edit.screen.save_to_ao3')),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          _Section(
            title: _single
                ? tr('screen.tags.bookmark.tag.edit.screen.one_bookmark')
                : tr('screen.tags.bookmark.tag.edit.screen.value1_bookmarks',
                    <String, String>{'value1': '${_works.length}'}),
            children: <Widget>[
              Text(
                tr('screen.tags.bookmark.tag.edit.screen.only_my_bookmark_tags_change_ao3'),
                style: theme.textTheme.bodySmall,
              ),
              if (_skipped.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  tr(
                      'screen.tags.bookmark.tag.edit.screen.value1_fic_value2_no_ao3_bookmark',
                      <String, String>{
                        'value1': '${_skipped.length}',
                        'value2': _skipped.length == 1
                            ? tr('screen.tags.bookmark.tag.edit.screen.has')
                            : tr('screen.tags.bookmark.tag.edit.screen.have')
                      }),
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              if (_single) ...<Widget>[
                TagEditor(
                  title: tr('screen.reader.reader.details.panel.bookmark_tags'),
                  hint: tr(
                      'screen.tags.bookmark.tag.edit.screen.add_bookmark_tag'),
                  values: _tags,
                  suggestions: _suggestions,
                  onAdd: (String value) => _addTag(value, _tags),
                  onRemove: (String value) {
                    setState(() => _tags.remove(value));
                  },
                ),
                if (_tags.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  _RenameRow(
                    values: _tags,
                    onRename: (String from, String to) {
                      setState(() {
                        final int index = _tags.indexOf(from);
                        if (index >= 0) {
                          _tags[index] = to;
                        }
                      });
                    },
                  ),
                ],
              ] else ...<Widget>[
                TagEditor(
                  title: tr(
                      'screen.tags.bookmark.tag.edit.screen.add_these_tags_to_all'),
                  hint:
                      tr('screen.tags.bookmark.tag.edit.screen.add_tag_to_all'),
                  values: _tags,
                  suggestions: _suggestions,
                  onAdd: (String value) => _addTag(value, _tags),
                  onRemove: (String value) {
                    setState(() => _tags.remove(value));
                  },
                ),
                const SizedBox(height: 12),
                TagEditor(
                  title: tr(
                      'screen.tags.bookmark.tag.edit.screen.remove_these_tags_from_all'),
                  hint: tr(
                      'screen.tags.bookmark.tag.edit.screen.remove_tag_from_all'),
                  values: _removals,
                  suggestions: _suggestions,
                  onAdd: (String value) => _addTag(value, _removals),
                  onRemove: (String value) {
                    setState(() => _removals.remove(value));
                  },
                ),
              ],
            ],
          ),
          _Section(
            title: tr('screen.tags.bookmark.tag.edit.screen.before_and_after'),
            children: <Widget>[
              if (!_hasChange)
                Text(
                  tr('screen.tags.bookmark.tag.edit.screen.no_change_yet_add_or_remove'),
                  style: theme.textTheme.bodySmall,
                ),
              for (final Work work in _works.take(12)) ...<Widget>[
                Text(work.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium),
                Text(
                  tr('screen.bulk.bulk.bar.now_value1', <String, String>{
                    'value1': work.bookmarkTags.isEmpty
                        ? '(none)'
                        : work.bookmarkTags
                            .map((Tag tag) => tag.name)
                            .join(', ')
                  }),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  tr(
                      'screen.tags.bookmark.tag.edit.screen.after_value1',
                      <String, String>{
                        'value1': _wantedFor(work).isEmpty
                            ? '(none)'
                            : _wantedFor(work).join(', ')
                      }),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                const Divider(height: 16),
              ],
              if (_works.length > 12)
                Text(
                  tr('screen.tags.bookmark.tag.edit.screen.and_value1_more_every_one_of',
                      <String, String>{'value1': '${_works.length - 12}'}),
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
          if (_busy || _result != null)
            _Section(
              title: _busy
                  ? tr('screen.tags.bookmark.tag.edit.screen.saving')
                  : tr('screen.tags.bookmark.tag.edit.screen.last_result'),
              children: <Widget>[
                if (_busy) ...<Widget>[
                  LinearProgressIndicator(
                    value: _works.isEmpty
                        ? null
                        : (_savedCount / _works.length).clamp(0.0, 1.0),
                  ),
                  const SizedBox(height: 8),
                  Text(_progress),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      OutlinedButton(
                        onPressed: () {
                          setState(() => _stop = true);
                        },
                        child: Text(
                            tr('screen.reading.reading.plan.screen.pause')),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() => _stop = true);
                        },
                        child: Text(tr('common.cancel')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('screen.tags.bookmark.tag.edit.screen.request_already_sent_is_always_finished'),
                    style: theme.textTheme.bodySmall,
                  ),
                ] else
                  Text(_result!),
              ],
            ),
          if (_waiting.isNotEmpty)
            _Section(
              title: tr('screen.tags.bookmark.tag.edit.screen.waiting_for_me'),
              children: <Widget>[
                Text(
                  tr('screen.tags.bookmark.tag.edit.screen.these_changes_were_not_saved_they'),
                  style: theme.textTheme.bodySmall,
                ),
                for (final PlannedTagEdit edit in _waiting) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(edit.workTitle,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        Text(
                          tr(
                              'screen.common.report.widgets.value1_value2',
                              <String, String>{
                                'value1': edit.state.label,
                                'value2': edit.after.isEmpty
                                    ? '(none)'
                                    : edit.afterLine
                              }),
                          style: theme.textTheme.bodySmall,
                        ),
                        if (edit.error != null)
                          Text(edit.error!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              )),
                        TextButton(
                          onPressed: () => _retry(edit),
                          child: Text(tr(
                              'screen.tags.bookmark.tag.edit.screen.send_again')),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          _Section(
            title: tr('screen.tags.bookmark.tag.edit.screen.tag_history'),
            children: <Widget>[
              if (_history.isEmpty)
                Text(
                    tr('screen.tags.bookmark.tag.edit.screen.no_tag_changes_yet'),
                    style: theme.textTheme.bodySmall),
              for (final TagHistoryEntry entry in _history) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(entry.workTitle,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        tr(
                            'screen.looking.word.replacements.screen.value1_value2',
                            <String, String>{
                              'value1': entry.before.isEmpty
                                  ? '(none)'
                                  : entry.before.join(', '),
                              'value2': entry.after.isEmpty
                                  ? '(none)'
                                  : entry.after.join(', ')
                            }),
                        style: theme.textTheme.bodySmall,
                      ),
                      if (!entry.undone)
                        TextButton(
                          onPressed: () => _undo(entry),
                          child: Text(tr(
                              'screen.tags.bookmark.tag.edit.screen.undo_this_change')),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  void _addTag(String raw, List<String> target) {
    final String value = raw.trim();
    if (value.isEmpty) {
      return;
    }
    final bool exists = target.any(
      (String name) => name.toLowerCase() == value.toLowerCase(),
    );
    if (exists) {
      _say(tr(
          'screen.tags.bookmark.tag.edit.screen.value1_is_already_in_this_list',
          <String, String>{'value1': value}));
      return;
    }
    setState(() => target.add(value));
  }

  Future<void> _retry(PlannedTagEdit edit) async {
    final Ao3PageSource? source = Ao3WriteSource.shared;
    if (source == null) {
      _say(tr(
          'screen.tags.bookmark.tag.edit.screen.fic_tracker_cannot_reach_ao3_right_53'));
      return;
    }
    final AppScope scope = AppScope.of(context);
    final Work? work =
        edit.workId == null ? null : await scope.workDao.findById(edit.workId!);
    if (!mounted) {
      return;
    }
    if (work == null) {
      _say(tr('screen.tags.bookmark.tag.edit.screen.this_fic_is_no_longer_in'));
      return;
    }
    setState(() {
      _busy = true;
      _progress = tr('screen.tags.bookmark.tag.edit.screen.saving_value1',
          <String, String>{'value1': work.title});
      _result = null;
    });
    final bool ok =
        await _sendOne(BookmarkTagWriter(source: source), work, edit.after);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _progress = '';
      if (ok) {
        _savedAnything = true;
        _result = tr(
            'screen.tags.bookmark.tag.edit.screen.ao3_saved_the_tags_on_value1_56',
            <String, String>{'value1': work.title});
      }
    });
    await _reload();
  }

  Future<void> _undo(TagHistoryEntry entry) async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr(
            'screen.tags.bookmark.tag.edit.screen.put_the_earlier_tags_back')),
        content: Text(
          tr(
              'screen.tags.bookmark.tag.edit.screen.fic_tracker_will_plan_this_change',
              <String, String>{
                'value1':
                    entry.after.isEmpty ? '(none)' : entry.after.join(', '),
                'value2':
                    entry.before.isEmpty ? '(none)' : entry.before.join(', ')
              }),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child:
                Text(tr('screen.tags.bookmark.tag.edit.screen.plan_the_undo')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final TagEditStore store = TagEditStore.fromAppDatabase(scope.database);
    await store.undo(entry);
    if (mounted) {
      _say(tr(
          'screen.tags.bookmark.tag.edit.screen.the_undo_waits_in_the_list'));
    }
    await _reload();
  }
}

enum _ConflictChoice { saveMine, keepAo3 }

/// Builds the work with a new bookmark tag list, keeping AO3's tags in place.
Work _withBookmarkTags(Work work, List<String> names) {
  final List<Tag> others =
      work.tags.where((Tag tag) => tag.kind != TagKind.bookmark).toList();
  int next = 0;
  for (final Tag tag in others) {
    if (tag.position >= next) {
      next = tag.position + 1;
    }
  }
  final List<Tag> tags = <Tag>[...others];
  for (final String name in names) {
    tags.add(Tag(name: name, kind: TagKind.bookmark, position: next));
    next++;
  }
  return work.copyWith(tags: tags);
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _PreviewDialog extends StatelessWidget {
  const _PreviewDialog({
    required this.works,
    required this.wanted,
    required this.isSingle,
  });

  final List<Work> works;
  final Map<int, List<String>> wanted;
  final bool isSingle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: Text(isSingle
          ? tr('screen.tags.bookmark.tag.edit.screen.save_this_change_to_ao3')
          : tr(
              'screen.tags.bookmark.tag.edit.screen.save_these_value1_changes_to_ao3',
              <String, String>{'value1': '${works.length}'})),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(tr(
                  'screen.tags.bookmark.tag.edit.screen.before_and_after_64')),
              const SizedBox(height: 8),
              for (final Work work in works.take(20)) ...<Widget>[
                Text(work.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium),
                Text(
                  tr(
                      'screen.tags.bookmark.tag.edit.screen.before_value1',
                      <String, String>{
                        'value1': work.bookmarkTags.isEmpty
                            ? '(none)'
                            : work.bookmarkTags
                                .map((Tag tag) => tag.name)
                                .join(', ')
                      }),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  tr(
                      'screen.tags.bookmark.tag.edit.screen.after_value1',
                      <String, String>{
                        'value1': (wanted[work.id] ?? const <String>[]).isEmpty
                            ? '(none)'
                            : (wanted[work.id] ?? const <String>[]).join(', ')
                      }),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
                const SizedBox(height: 8),
              ],
              if (works.length > 20)
                Text(
                    tr('screen.tags.bookmark.tag.edit.screen.and_value1_more',
                        <String, String>{'value1': '${works.length - 20}'}),
                    style: theme.textTheme.bodySmall),
              const SizedBox(height: 10),
              Text(
                tr('screen.tags.bookmark.tag.edit.screen.only_bookmark_tags_change_notes_collections'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(tr('screen.tags.bookmark.tag.edit.screen.save_to_ao3')),
        ),
      ],
    );
  }
}

/// A small rename helper for one bookmark's tags.
class _RenameRow extends StatelessWidget {
  const _RenameRow({required this.values, required this.onRename});

  final List<String> values;
  final void Function(String from, String to) onRename;

  Future<void> _rename(BuildContext context) async {
    String chosen = values.first;
    final TextEditingController controller =
        TextEditingController(text: chosen);
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setInner) {
          return AlertDialog(
            title: Text(tr('screen.tags.bookmark.tag.edit.screen.rename_tag')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  initialValue: chosen,
                  isExpanded: true,
                  decoration: InputDecoration(
                      labelText:
                          tr('screen.tags.bookmark.tag.edit.screen.tag')),
                  items: values
                      .map((String name) => DropdownMenuItem<String>(
                            value: name,
                            child: Text(name, overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (String? value) {
                    if (value == null) {
                      return;
                    }
                    setInner(() {
                      chosen = value;
                      controller.text = value;
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  decoration: InputDecoration(
                      labelText:
                          tr('screen.tags.bookmark.tag.edit.screen.new_name')),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr('common.cancel')),
              ),
              FilledButton(
                onPressed: () {
                  final String text = controller.text.trim();
                  Navigator.of(context).pop(text.isEmpty ? null : text);
                },
                child: Text(tr('screen.tags.bookmark.tag.edit.screen.rename')),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (result == null || result == chosen) {
      return;
    }
    onRename(chosen, result);
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => _rename(context),
        icon: const Icon(Icons.drive_file_rename_outline, size: 18),
        label: Text(tr('screen.tags.bookmark.tag.edit.screen.rename_tag')),
      ),
    );
  }
}
