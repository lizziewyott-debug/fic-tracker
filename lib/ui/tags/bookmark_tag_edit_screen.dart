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
      _say('There is no AO3 bookmark to change here.');
      return;
    }
    if (!_hasChange) {
      _say('The tags are the same as now, so there is nothing to send.');
      return;
    }
    final Ao3PageSource? source = Ao3WriteSource.shared;
    if (source == null) {
      _say(
        'Fic Tracker cannot reach AO3 right now. Sign in to AO3, then open '
        'this screen again.',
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
          'The test bookmark was not saved, so the other bookmarks were left '
          'alone. Read the reason above, then try again.',
        );
        await _reload();
        return;
      }
      queue = queue.where((Work work) => work.id != test.id).toList();
      final bool? carryOn = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('The test worked'),
          content: Text(
            'AO3 saved the tags on "${test.title}".\n\n'
            '${queue.length} more bookmark${queue.length == 1 ? '' : 's'} can '
            'be saved the same way. Save ${queue.length == 1 ? 'it' : 'them'} '
            'now?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Stop here'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('Save ${queue.length == 1 ? 'it' : 'them'}'),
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
      _progress = 'Starting';
    });

    for (final Work work in queue) {
      if (_stop || !mounted) {
        break;
      }
      setState(() => _progress = 'Saving "${work.title}"');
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
          ? 'Stopped. $_savedCount bookmark'
              '${_savedCount == 1 ? ' was' : 's were'} saved. The others wait '
              'as Pending below.'
          : 'Finished. $_savedCount bookmark'
              '${_savedCount == 1 ? ' was' : 's were'} saved to AO3.';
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
            'I stopped before saving, because AO3 had different tags.',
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
          action: 'changed bookmark tags on AO3',
          summary: '${work.title} · AO3 accepted the change',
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
      await _fail(store, plannedId,
          error.message ?? 'AO3 asked for a sign-in. Please sign in again.');
      return false;
    } on Ao3RateLimited catch (error) {
      final int minutes = ((error.retryAfter?.inSeconds ?? 60) / 60).ceil();
      await _fail(
        store,
        plannedId,
        'AO3 asked the app to slow down. Try again in about $minutes '
        'minute${minutes == 1 ? '' : 's'}.',
      );
      return false;
    } on Ao3NetworkError catch (error) {
      await _fail(store, plannedId, error.message);
      return false;
    } on Ao3NotFound {
      await _fail(
        store,
        plannedId,
        'AO3 no longer shows this bookmark. Nothing was changed.',
      );
      return false;
    } on Ao3ParseException catch (error) {
      await _fail(store, plannedId, error.message);
      return false;
    } on Object catch (error) {
      await _fail(store, plannedId, 'The change did not finish: $error');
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
        title: const Text('Pick one bookmark for a live test'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Fic Tracker will save this one bookmark first, so you can see '
                'what AO3 answers. The others are only touched if this works.',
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
                              ? 'No bookmark tags yet'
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
            child: const Text('Cancel'),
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
        title: const Text('AO3 has different tags'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('"${preview.work.title}"',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 10),
              const Text('Tags on AO3 now:'),
              Text(preview.onAo3Tags.isEmpty
                  ? '(none)'
                  : preview.onAo3Tags.join(', ')),
              const SizedBox(height: 10),
              const Text('Tags in Fic Tracker:'),
              Text(preview.inAppTags.isEmpty
                  ? '(none)'
                  : preview.inAppTags.join(', ')),
              const SizedBox(height: 10),
              Text(
                'Something changed this bookmark after the app last read it. '
                'Choose which tags to keep.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(_ConflictChoice.keepAo3),
            child: const Text('Keep AO3\'s tags'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(_ConflictChoice.saveMine),
            child: const Text('Save my tags'),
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
        title: const Text('Bookmark tags'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton(
              onPressed: _busy ? null : _startSave,
              child: const Text('Save to AO3'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          _Section(
            title: _single ? 'One bookmark' : '${_works.length} bookmarks',
            children: <Widget>[
              Text(
                'Only my bookmark tags change. AO3\'s own fic tags, my notes, '
                'my collections and the private and rec settings stay exactly '
                'as they are.',
                style: theme.textTheme.bodySmall,
              ),
              if (_skipped.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  '${_skipped.length} fic'
                  '${_skipped.length == 1 ? ' has' : 's have'} no AO3 '
                  'bookmark, so they are left out.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              if (_single) ...<Widget>[
                TagEditor(
                  title: 'Bookmark tags',
                  hint: 'Add a bookmark tag',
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
                  title: 'Add these tags to all',
                  hint: 'Add a tag to all',
                  values: _tags,
                  suggestions: _suggestions,
                  onAdd: (String value) => _addTag(value, _tags),
                  onRemove: (String value) {
                    setState(() => _tags.remove(value));
                  },
                ),
                const SizedBox(height: 12),
                TagEditor(
                  title: 'Remove these tags from all',
                  hint: 'Remove a tag from all',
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
            title: 'Before and after',
            children: <Widget>[
              if (!_hasChange)
                Text(
                  'No change yet. Add or remove a tag above, then press Save to '
                  'AO3.',
                  style: theme.textTheme.bodySmall,
                ),
              for (final Work work in _works.take(12)) ...<Widget>[
                Text(work.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium),
                Text(
                  'Now: ${work.bookmarkTags.isEmpty ? '(none)' : work.bookmarkTags.map((Tag tag) => tag.name).join(', ')}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'After: ${_wantedFor(work).isEmpty ? '(none)' : _wantedFor(work).join(', ')}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                const Divider(height: 16),
              ],
              if (_works.length > 12)
                Text(
                  'And ${_works.length - 12} more. Every one of them is '
                  'changed the same way.',
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
          if (_busy || _result != null)
            _Section(
              title: _busy ? 'Saving' : 'Last result',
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
                        child: const Text('Pause'),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() => _stop = true);
                        },
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'A request already sent is always finished. Pause and '
                    'Cancel both stop before the next bookmark.',
                    style: theme.textTheme.bodySmall,
                  ),
                ] else
                  Text(_result!),
              ],
            ),
          if (_waiting.isNotEmpty)
            _Section(
              title: 'Waiting for me',
              children: <Widget>[
                Text(
                  'These changes were not saved. They wait here until I try '
                  'again or forget them.',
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
                          '${edit.state.label}: ${edit.after.isEmpty ? '(none)' : edit.afterLine}',
                          style: theme.textTheme.bodySmall,
                        ),
                        if (edit.error != null)
                          Text(edit.error!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              )),
                        TextButton(
                          onPressed: () => _retry(edit),
                          child: const Text('Send again'),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          _Section(
            title: 'Tag history',
            children: <Widget>[
              if (_history.isEmpty)
                Text('No tag changes yet.', style: theme.textTheme.bodySmall),
              for (final TagHistoryEntry entry in _history) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(entry.workTitle,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        '${entry.before.isEmpty ? '(none)' : entry.before.join(', ')}'
                        '  ->  '
                        '${entry.after.isEmpty ? '(none)' : entry.after.join(', ')}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (!entry.undone)
                        TextButton(
                          onPressed: () => _undo(entry),
                          child: const Text('Undo this change'),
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
      _say('"$value" is already in this list.');
      return;
    }
    setState(() => target.add(value));
  }

  Future<void> _retry(PlannedTagEdit edit) async {
    final Ao3PageSource? source = Ao3WriteSource.shared;
    if (source == null) {
      _say('Fic Tracker cannot reach AO3 right now. Sign in, then try again.');
      return;
    }
    final AppScope scope = AppScope.of(context);
    final Work? work =
        edit.workId == null ? null : await scope.workDao.findById(edit.workId!);
    if (!mounted) {
      return;
    }
    if (work == null) {
      _say('This fic is no longer in the library, so nothing can be sent.');
      return;
    }
    setState(() {
      _busy = true;
      _progress = 'Saving "${work.title}"';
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
        _result = 'AO3 saved the tags on "${work.title}".';
      }
    });
    await _reload();
  }

  Future<void> _undo(TagHistoryEntry entry) async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Put the earlier tags back?'),
        content: Text(
          'Fic Tracker will plan this change:\n\n'
          'Now: ${entry.after.isEmpty ? '(none)' : entry.after.join(', ')}\n'
          'Back to: ${entry.before.isEmpty ? '(none)' : entry.before.join(', ')}\n\n'
          'Nothing is sent to AO3 until you save it, and you will see it in the '
          'waiting list.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Plan the undo'),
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
      _say('The undo waits in the list below. Press "Send again" to save it.');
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
          ? 'Save this change to AO3?'
          : 'Save these ${works.length} changes to AO3?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('Before and after:'),
              const SizedBox(height: 8),
              for (final Work work in works.take(20)) ...<Widget>[
                Text(work.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium),
                Text(
                  'Before: ${work.bookmarkTags.isEmpty ? '(none)' : work.bookmarkTags.map((Tag tag) => tag.name).join(', ')}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'After: ${(wanted[work.id] ?? const <String>[]).isEmpty ? '(none)' : (wanted[work.id] ?? const <String>[]).join(', ')}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
                const SizedBox(height: 8),
              ],
              if (works.length > 20)
                Text('And ${works.length - 20} more.',
                    style: theme.textTheme.bodySmall),
              const SizedBox(height: 10),
              Text(
                'Only bookmark tags change. Notes, collections, private and rec '
                'stay as they are. AO3 is asked for one bookmark at a time, at '
                'least 5 seconds apart.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Save to AO3'),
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
            title: const Text('Rename a tag'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  initialValue: chosen,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tag'),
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
                  decoration: const InputDecoration(labelText: 'New name'),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final String text = controller.text.trim();
                  Navigator.of(context).pop(text.isEmpty ? null : text);
                },
                child: const Text('Rename'),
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
        label: const Text('Rename a tag'),
      ),
    );
  }
}
