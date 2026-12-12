/// The bar that appears when I tick fics: one count, one Clear, and one menu
/// of batch actions.
///
/// Every action asks first when more than a few fics are ticked. It shows what
/// will change, who is skipped and why, then runs as one batch. A failure keeps
/// what worked, names the problem, and offers "Retry failed". Undo puts the old
/// values back.
///
/// The only AO3 change here is my own bookmark tags, on a screen that shows a
/// before-and-after preview and sends nothing until I press Save to AO3.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/downloads/download_models.dart';
import '../../core/library/bulk_actions.dart';
import '../../core/library/library_columns.dart';
import '../../core/library/selection.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/org/org_store.dart';
import '../downloads/folder_picker.dart';
import '../export/export_screen.dart';
import '../looking/rec_card_screen.dart';
import '../share/share_screen.dart';
import '../tags/bookmark_tag_edit_screen.dart';
import 'bulk_confirm.dart';

/// A short line for a value that the ticked fics share, or "Mixed".
String describeValue(
  List<Work> works,
  String Function(Work work) read, {
  String whenEmpty = 'Not set',
}) {
  if (works.isEmpty) {
    return whenEmpty;
  }
  final Set<String> values = <String>{};
  for (final Work work in works) {
    final String value = read(work).trim();
    values.add(value.isEmpty ? whenEmpty : value);
  }
  if (values.length == 1) {
    return values.first;
  }
  return 'Mixed';
}

class BulkBar extends StatefulWidget {
  const BulkBar({
    super.key,
    required this.selection,
    required this.works,
    required this.onRun,
    required this.onClear,
    this.onSelectAll,
    this.selectAllCount = 0,
    this.columnNames = const <String>[],
  });

  /// The ticked fics.
  final SelectionModel selection;

  /// The ticked fics, read by the screen.
  final List<Work> works;

  /// Called when a batch finished, so the screen reads its list again and can
  /// offer Undo.
  final void Function(BulkRun run) onRun;

  final VoidCallback onClear;

  /// Ticks every fic in the current list, including fics not on screen.
  ///
  /// The screen does the ticking and returns the count, so the bar needs no
  /// database. The bar then says how many are ticked.
  final Future<int> Function()? onSelectAll;

  /// How many fics the current list holds.
  final int selectAllCount;

  /// The names of my own columns, for the "set a column" action.
  final List<String> columnNames;

  @override
  State<BulkBar> createState() => _BulkBarState();
}

class _BulkBarState extends State<BulkBar> {
  bool _busy = false;

  List<Work> get _works => widget.works;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.selection,
      builder: (BuildContext context, Widget? child) {
        final int count = widget.selection.count;
        if (count == 0) {
          return const SizedBox.shrink();
        }
        return Material(
          color: theme.colorScheme.secondaryContainer,
          child: Semantics(
            container: true,
            liveRegion: true,
            label: '$count fics selected.',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '$count ${count == 1 ? 'fic' : 'fics'} selected',
                    key: const ValueKey<String>('bulk2-count'),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (widget.onSelectAll != null &&
                      widget.selectAllCount > count)
                    TextButton(
                      key: const ValueKey<String>('bulk2-select-all'),
                      onPressed: _busy ? null : _selectAll,
                      child: Text(
                        'Select all in this list (${widget.selectAllCount})',
                      ),
                    ),
                  FilledButton.tonalIcon(
                    key: const ValueKey<String>('bulk2-actions'),
                    onPressed: _busy ? null : _openActions,
                    icon: const Icon(Icons.playlist_add_check, size: 18),
                    label: const Text('Actions'),
                  ),
                  TextButton.icon(
                    key: const ValueKey<String>('bulk2-clear'),
                    onPressed: _busy ? null : widget.onClear,
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text('Clear'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _selectAll() async {
    final Future<int> Function()? ask = widget.onSelectAll;
    if (ask == null) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ask();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ------------------------------------------------------------------ menu

  Future<void> _openActions() async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) => _ActionSheet(
        count: widget.works.length,
        hasColumns: widget.columnNames.isNotEmpty,
      ),
    );
    if (action == null || !mounted) {
      return;
    }
    await _start(action);
  }

  Future<void> _start(String action) async {
    switch (action) {
      case 'reading-status':
        return _pickReadingStatus();
      case 'favourite':
        return _pickFavourite();
      case 'rating':
        return _pickRating();
      case 'started':
        return _pickDate(started: true);
      case 'finished':
        return _pickDate(started: false);
      case 'shelf-add':
        return _pickShelf(add: true);
      case 'shelf-remove':
        return _pickShelf(add: false);
      case 'shelf-new':
        return _newShelf();
      case 'priority':
        return _pickPriority();
      case 'recommended':
        return _pickRecommendedBy();
      case 'label':
      case 'mood':
      case 'trope':
        return _pickOwnTag(action);
      case 'column':
        return _pickColumn();
      case 'block-authors':
        return _block(authors: true);
      case 'block-tags':
        return _block(authors: false);
      case 'trash':
        return _toTrash();
      case 'share':
        return _share();
      case 'rec-card':
        return _recCard();
      case 'export':
        return _export();
      case 'ao3-tags':
        return _ao3Tags();
      case 'merge':
        return _mergeCopies();
      case 'picks':
        return _hideFromPicks();
      case 'gone':
        return _clearGone();
      case 'download':
        return _download();
      case 'ereader':
        return _sendToEreader();
    }
  }

  // --------------------------------------------------------------- dialogs

  Future<T?> _pickOne<T>({
    required String title,
    required String now,
    required Map<String, T> choices,
  }) {
    return showDialog<T>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(title),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Now: $now'),
          ),
          for (final MapEntry<String, T> choice in choices.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(choice.value),
              child: Text(choice.key),
            ),
        ],
      ),
    );
  }

  Future<void> _pickReadingStatus() async {
    final ReadingStatus? value = await _pickOne<ReadingStatus>(
      title: 'Set the reading status',
      now: describeValue(
        _works,
        (Work work) => work.readingStatus.label,
        whenEmpty: 'Unread',
      ),
      choices: <String, ReadingStatus>{
        for (final ReadingStatus status in ReadingStatus.values)
          status.label: status,
      },
    );
    if (value == null || !mounted) {
      return;
    }
    await _run(
      label: 'set the reading status to ${value.label} for',
      predicted: <int, String>{
        for (final Work work in _works)
          if (work.id != null && work.readingStatus == value)
            work.id!: 'already ${value.label}',
      },
      run: (List<Work> works) => _actions().setReadingStatus(works, value),
    );
  }

  Future<void> _pickFavourite() async {
    final bool? value = await _pickOne<bool>(
      title: 'Favourite',
      now: describeValue(
        _works,
        (Work work) => work.isFavorite ? 'Favourite' : 'Not favourite',
      ),
      choices: <String, bool>{
        'Mark as favourite': true,
        'Remove the favourite mark': false,
      },
    );
    if (value == null || !mounted) {
      return;
    }
    await _run(
      label: value ? 'mark as favourite' : 'remove the favourite mark from',
      predicted: <int, String>{
        for (final Work work in _works)
          if (work.id != null && work.isFavorite == value)
            work.id!: value ? 'already a favourite' : 'not a favourite',
      },
      run: (List<Work> works) => _actions().setFavourite(works, value),
    );
  }

  Future<void> _pickRating() async {
    final int? value = await _pickOne<int>(
      title: 'Set my rating',
      now: describeValue(
        _works,
        (Work work) => work.personalRating?.toString() ?? '',
        whenEmpty: 'No rating',
      ),
      choices: <String, int>{
        for (int stars = 5; stars >= 1; stars--) '$stars stars': stars,
        'No rating': 0,
      },
    );
    if (value == null || !mounted) {
      return;
    }
    final int? rating = value == 0 ? null : value;
    await _run(
      label: rating == null ? 'clear my rating for' : 'set $rating stars for',
      predicted: <int, String>{
        for (final Work work in _works)
          if (work.id != null && work.personalRating == rating)
            work.id!: 'already has this rating',
      },
      run: (List<Work> works) => _actions().setRating(works, rating),
    );
  }

  Future<void> _pickDate({required bool started}) async {
    final String now = describeValue(
      _works,
      (Work work) {
        final DateTime? date = started ? work.dateStarted : work.dateFinished;
        return date == null ? '' : date.toIso8601String().split('T').first;
      },
      whenEmpty: 'Not set',
    );
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
      helpText: started ? 'Date started' : 'Date finished',
    );
    if (picked == null || !mounted) {
      return;
    }
    await _run(
      label: started ? 'set the date started for' : 'set the date finished for',
      detail: 'Now: $now.',
      run: (List<Work> works) => _actions().setDates(
        works,
        started: started ? picked : null,
        finished: started ? null : picked,
      ),
    );
  }

  Future<void> _pickPriority() async {
    final Priority? value = await _pickOne<Priority>(
      title: 'Set the To Be Read priority',
      now: describeValue(_works, (Work work) => work.priority.label),
      choices: <String, Priority>{
        for (final Priority priority in Priority.values)
          priority.label: priority,
      },
    );
    if (value == null || !mounted) {
      return;
    }
    await _run(
      label: 'set the TBR priority to ${value.label} for',
      predicted: <int, String>{
        for (final Work work in _works)
          if (work.id != null && work.priority == value)
            work.id!: 'already ${value.label}',
      },
      run: (List<Work> works) => _actions().setPriority(works, value),
    );
  }

  Future<void> _pickRecommendedBy() async {
    final TextEditingController text = TextEditingController();
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Who recommended it?'),
        content: TextField(
          key: const ValueKey<String>('bulk2-recommended-field'),
          controller: text,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'Leave empty to clear it',
          ),
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    text.dispose();
    if (value == null || !mounted) {
      return;
    }
    await _run(
      label: 'set who recommended it for',
      run: (List<Work> works) => _actions().setRecommendedBy(works, value),
    );
  }

  Future<void> _pickOwnTag(String action) async {
    final TagKind kind = switch (action) {
      'mood' => TagKind.mood,
      'trope' => TagKind.trope,
      _ => TagKind.customLabel,
    };
    final String what = switch (action) {
      'mood' => 'mood tag',
      'trope' => 'trope tag',
      _ => 'label',
    };
    final TextEditingController text = TextEditingController();
    final String? answer = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('My $what'),
        content: TextField(
          key: const ValueKey<String>('bulk2-tag-field'),
          controller: text,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'The $what to add or remove',
            hintText: action == 'mood'
                ? 'For example: cosy'
                : 'For example: slow burn',
          ),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('remove:${text.text}'),
            child: const Text('Remove it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('add:${text.text}'),
            child: const Text('Add it'),
          ),
        ],
      ),
    );
    text.dispose();
    if (answer == null || !mounted) {
      return;
    }
    final bool remove = answer.startsWith('remove:');
    final String name = answer.substring(answer.indexOf(':') + 1).trim();
    if (name.isEmpty) {
      return;
    }
    await _run(
      label: '${remove ? 'remove' : 'add'} the $what "$name" '
          '${remove ? 'from' : 'to'}',
      run: (List<Work> works) => remove
          ? _actions().removeTag(works, kind, name)
          : _actions().addTag(works, kind, name),
    );
  }

  Future<void> _pickShelf({required bool add}) async {
    final AppScope scope = AppScope.of(context);
    final List<Shelf> shelves =
        await OrgStore(scope.database, scope.workDao).shelves();
    if (!mounted) {
      return;
    }
    if (shelves.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('You have no shelves yet. Make one here.'),
      ));
      return;
    }
    final Shelf? shelf = await _pickOne<Shelf>(
      title: add ? 'Add to a shelf' : 'Remove from a shelf',
      now: '${shelves.length} shelves',
      choices: <String, Shelf>{
        for (final Shelf shelf in shelves)
          '${shelf.name} (${shelf.count})': shelf,
      },
    );
    if (shelf == null || !mounted) {
      return;
    }
    await _run(
      label: '${add ? 'add to' : 'remove from'} the shelf "${shelf.name}"',
      run: (List<Work> works) => add
          ? _actions().addToShelf(works, shelf.id, shelf.name)
          : _actions().removeFromShelf(works, shelf.id, shelf.name),
    );
  }

  Future<void> _newShelf() async {
    final TextEditingController text = TextEditingController();
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Make a shelf'),
        content: TextField(
          key: const ValueKey<String>('bulk2-shelf-name'),
          controller: text,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Shelf name',
            hintText: 'For example: Winter reads',
          ),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: const Text('Make it'),
          ),
        ],
      ),
    );
    text.dispose();
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    await _run(
      label: 'make the shelf "${name.trim()}" and add',
      run: (List<Work> works) => _actions().createShelfWith(works, name.trim()),
    );
  }

  Future<void> _pickColumn() async {
    if (widget.columnNames.isEmpty) {
      return;
    }
    final String? column = await _pickOne<String>(
      title: 'Which column?',
      now: '${widget.columnNames.length} of my columns',
      choices: <String, String>{
        for (final String name in widget.columnNames) name: name,
      },
    );
    if (column == null || !mounted) {
      return;
    }
    final TextEditingController text = TextEditingController();
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('$column for these fics'),
        content: TextField(
          controller: text,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Value'),
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    text.dispose();
    if (value == null || !mounted) {
      return;
    }
    await _run(
      label: 'set "$column" for',
      run: (List<Work> works) => _actions().setColumn(works, column, value),
    );
  }

  // ----------------------------------------------------------- run a batch

  BulkActions _actions() {
    final AppScope scope = AppScope.of(context);
    return BulkActions(
      database: scope.database,
      works: scope.workDao,
      settings: scope.settingsDao,
      columns: LibraryColumnStore(scope.settingsDao),
    );
  }

  /// Shows the summary on more than a few fics, runs the batch, then reports.
  Future<void> _run({
    required String label,
    required Future<BulkRun> Function(List<Work> works) run,
    Map<int, String> predicted = const <int, String>{},
    String? detail,
  }) async {
    if (_busy || _works.isEmpty) {
      return;
    }
    if (_works.length > 5) {
      final bool go = await showBulkConfirm(
        context,
        BulkConfirmRequest(
          action: label,
          total: _works.length,
          willChange: _works.length - predicted.length,
          skipped: predicted,
          works: _works,
          detail: detail,
        ),
      );
      if (!go || !mounted) {
        return;
      }
    }
    await _runNow(label: label, run: run);
  }

  Future<void> _runNow({
    required String label,
    required Future<BulkRun> Function(List<Work> works) run,
  }) async {
    setState(() => _busy = true);
    BulkRun result;
    try {
      result = await _withProgress(run(_works));
    } on Object catch (error) {
      result = BulkRun(
        label: label,
        failed: <int, String>{
          for (final Work work in _works)
            if (work.id != null) work.id!: '$error',
        },
      );
    }
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    widget.onRun(result);
    await _showResult(result, run);
  }

  Future<T> _withProgress<T>(Future<T> future) async {
    BuildContext? dialogContext;
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        dialogContext = context;
        return const PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: <Widget>[
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 16),
                Expanded(child: Text('Working…')),
              ],
            ),
          ),
        );
      },
    ));
    try {
      return await future;
    } finally {
      if (dialogContext != null && dialogContext!.mounted) {
        Navigator.of(dialogContext!).pop();
      }
    }
  }

  Future<void> _showResult(
    BulkRun run,
    Future<BulkRun> Function(List<Work> works) again,
  ) async {
    final Map<int, Work> byId = <int, Work>{
      for (final Work work in _works)
        if (work.id != null) work.id!: work,
    };
    final bool? retry = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        final ThemeData theme = Theme.of(context);
        return AlertDialog(
          title: Text(run.changed ? 'Done' : 'Nothing changed'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(run.summary,
                      key: const ValueKey<String>('bulk2-result-summary')),
                  if (run.failed.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Text('Could not change:',
                        style: theme.textTheme.titleSmall),
                    for (final MapEntry<int, String> failure
                        in run.failed.entries.take(10))
                      Text(
                        '• ${byId[failure.key]?.title ?? 'A fic'}: '
                        '${failure.value}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                  if (run.skipped.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Text('Skipped:', style: theme.textTheme.titleSmall),
                    for (final MapEntry<int, String> skip
                        in run.skipped.entries.take(10))
                      Text(
                        '• ${byId[skip.key]?.title ?? 'A fic'}: ${skip.value}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: <Widget>[
            if (run.undo != null)
              TextButton(
                key: const ValueKey<String>('bulk2-result-undo'),
                onPressed: () async {
                  Navigator.of(context).pop(null);
                  await run.undo!.apply();
                  if (mounted) {
                    widget.onRun(run);
                  }
                },
                child: const Text('Undo'),
              ),
            if (run.failed.isNotEmpty)
              FilledButton(
                key: const ValueKey<String>('bulk2-retry-failed'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Retry failed'),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
    if (retry == true && mounted) {
      final List<Work> failed = <Work>[
        for (final int id in run.failed.keys)
          if (byId[id] != null) byId[id]!,
      ];
      if (failed.isEmpty) {
        return;
      }
      await _runNow(label: run.label, run: (List<Work> _) => again(failed));
    }
  }

  // ------------------------------------------------------ outside the app

  Future<void> _block({required bool authors}) async {
    await _run(
      label: authors ? 'block the authors of' : 'block the tags on',
      detail: 'Blocking only hides. It changes nothing on AO3.',
      run: (List<Work> works) => authors
          ? _actions().blockAuthors(works)
          : _actions().blockTags(works),
    );
  }

  Future<void> _toTrash() async {
    await _run(
      label: 'move to the trash',
      detail: 'The fics leave every list and can come back from Settings. '
          'Nothing is deleted, and a bookmark stays on AO3.',
      run: (List<Work> works) => _actions().moveToTrash(works),
    );
  }

  Future<void> _share() async {
    await ShareScreen.open(
      context,
      preselected: <int>{
        for (final Work work in _works)
          if (work.id != null) work.id!,
      },
    );
  }

  Future<void> _recCard() async {
    if (_works.length != 1) {
      return;
    }
    await RecCardScreen.open(context, work: _works.first);
  }

  Future<void> _export() async {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('The export screen writes your whole library, with a '
          'preview first.'),
    ));
    await ExportScreen.open(context);
  }

  Future<void> _ao3Tags() async {
    final bool? saved = await BookmarkTagEditScreen.open(context, _works);
    if (saved == true && mounted) {
      widget.onRun(BulkRun(label: 'edited my AO3 bookmark tags'));
    }
  }

  // ---------------------------------------- copies, picks, marks and files

  /// Folds the ticked copies into the one I choose to keep.
  Future<void> _mergeCopies() async {
    final List<Work> copies = <Work>[
      for (final Work work in _works)
        if (work.id != null) work,
    ];
    if (copies.length < 2) {
      return;
    }
    final int? keepId = await showDialog<int>(
      context: context,
      builder: (BuildContext context) {
        int chosen = copies.first.id!;
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) => AlertDialog(
            title: const Text('Merge copies of the same fic'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Choose the fic to keep. The notes, reading place and '
                      'details of the other copies join it, and their rows go. '
                      'Undo puts them back. AO3 is not changed.',
                    ),
                    const SizedBox(height: 8),
                    for (final Work work in copies)
                      ListTile(
                        key: ValueKey<String>('bulk2-keep-${work.id}'),
                        leading: Icon(
                          chosen == work.id
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                        ),
                        title: Text(
                          work.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(work.authorLine),
                        onTap: () => setState(() => chosen = work.id!),
                      ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey<String>('bulk2-merge-go'),
                onPressed: () => Navigator.of(context).pop(chosen),
                child: const Text('Merge'),
              ),
            ],
          ),
        );
      },
    );
    if (keepId == null || !mounted) {
      return;
    }
    await _run(
      label: 'merge the ticked copies into one fic',
      detail: 'The other copies leave the library. Undo puts them back.',
      run: (List<Work> works) => _actions().mergeCopies(works, keepId: keepId),
    );
  }

  Future<void> _hideFromPicks() async {
    final String? choice = await _pickOne<String>(
      title: 'Random pick',
      now: 'A random pick uses the unread fics in your library.',
      choices: <String, String>{
        'Hide from the random pick': 'hide',
        'Show in the random pick again': 'show',
      },
    );
    if (choice == null || !mounted) {
      return;
    }
    final bool hidden = choice == 'hide';
    await _run(
      label: hidden ? 'hide from the random pick' : 'show in the random pick',
      detail: 'The fics stay in every list. Only the random pick leaves '
          'them out.',
      run: (List<Work> works) =>
          _actions().setHiddenFromPicks(works, hidden: hidden),
    );
  }

  Future<void> _clearGone() async {
    await _run(
      label: 'clear the "gone from AO3" mark on',
      detail: 'Only the mark goes. The fic stays in your library, and the '
          'next check reads AO3 again.',
      run: (List<Work> works) => _actions().clearGoneCheck(works),
    );
  }

  Future<void> _download() async {
    final AppScope scope = AppScope.of(context);
    List<DownloadFormat> chosen =
        List<DownloadFormat>.of(scope.downloads.settings.formats);
    if (chosen.isEmpty) {
      chosen = <DownloadFormat>[DownloadFormat.epub];
    }
    final List<DownloadFormat>? picked = await showDialog<List<DownloadFormat>>(
      context: context,
      builder: (BuildContext context) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) => AlertDialog(
          title: const Text('Download these fics'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Choose the file types. The queue keeps going after you '
                    'close this screen, and Downloads shows the progress.',
                  ),
                  const SizedBox(height: 8),
                  for (final DownloadFormat format in DownloadFormat.values)
                    CheckboxListTile(
                      key: ValueKey<String>('bulk2-format-${format.name}'),
                      value: chosen.contains(format),
                      title: Text(format.label),
                      onChanged: (bool? on) => setState(() {
                        if (on == true) {
                          chosen = <DownloadFormat>[...chosen, format];
                        } else {
                          chosen = List<DownloadFormat>.of(chosen)
                            ..remove(format);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey<String>('bulk2-download-go'),
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(chosen),
              child: const Text('Start the download'),
            ),
          ],
        ),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) {
      return;
    }
    await _run(
      label: 'start the download of',
      run: (List<Work> works) => _actions()
          .queueDownloads(works, queue: scope.downloadQueue, formats: picked),
    );
  }

  Future<void> _sendToEreader() async {
    final EreaderTarget? target = await _pickOne<EreaderTarget>(
      title: 'Send to e-reader',
      now: 'The best saved file of each fic is copied to a folder.',
      choices: <String, EreaderTarget>{
        for (final EreaderTarget device in kEreaderTargets)
          '${device.name} '
                  '(${device.formats.map((DownloadFormat f) => f.label).join(', ')})':
              device,
      },
    );
    if (target == null || !mounted) {
      return;
    }
    final String? folder = await pickWritableFolder(
      context,
      title: 'Which folder belongs to your e-reader?',
      refusal: 'Fic Tracker cannot write in that folder. Try another folder, '
          'such as the e-reader\'s documents folder.',
    );
    if (folder == null || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await _run(
      label: 'copy to my ${target.name}',
      detail: 'The copies stay in that folder. A fic with no saved file is '
          'skipped, with the reason.',
      run: (List<Work> works) => _actions().sendToEreader(
        works,
        downloads: scope.downloads,
        target: target,
        folder: folder,
      ),
    );
  }
}

/// The menu of batch actions, grouped by what they touch.
class _ActionSheet extends StatelessWidget {
  const _ActionSheet({required this.count, required this.hasColumns});

  final int count;
  final bool hasColumns;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: Text(text, style: theme.textTheme.titleSmall),
        );
    Widget item(String action, IconData icon, String label) => ListTile(
          key: ValueKey<String>('bulk2-action-$action'),
          leading: Icon(icon, size: 20),
          title: Text(label),
          onTap: () => Navigator.of(context).pop(action),
        );

    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 560),
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Text('Actions for $count fics',
                  style: theme.textTheme.titleMedium),
            ),
            header('Reading'),
            item('reading-status', Icons.menu_book_outlined, 'Reading status'),
            item('favourite', Icons.favorite_outline, 'Mark as favourite'),
            item('rating', Icons.star_outline, 'My rating'),
            item('started', Icons.event_available_outlined, 'Date started'),
            item('finished', Icons.event_busy_outlined, 'Date finished'),
            header('Lists'),
            item('shelf-add', Icons.collections_bookmark_outlined,
                'Add to a shelf'),
            item('shelf-remove', Icons.playlist_remove, 'Remove from a shelf'),
            item('shelf-new', Icons.add, 'Make a new shelf'),
            item('priority', Icons.low_priority, 'TBR priority'),
            item('recommended', Icons.person_outline, 'Who recommended it'),
            header('My own tags'),
            item('label', Icons.sell_outlined, 'Add or remove a label'),
            item('mood', Icons.mood_outlined, 'Add or remove a mood'),
            item('trope', Icons.auto_awesome_outlined, 'Add or remove a trope'),
            if (hasColumns)
              item('column', Icons.view_column_outlined,
                  'Set one of my columns'),
            header('Copies and safety'),
            if (count > 1)
              item('merge', Icons.merge_type, 'Merge copies of the same fic'),
            item('picks', Icons.casino_outlined, 'Hide from the random pick'),
            item('gone', Icons.cloud_off_outlined,
                'Clear the "gone from AO3" mark'),
            item('block-authors', Icons.person_off_outlined,
                'Block the authors'),
            item('block-tags', Icons.label_off_outlined, 'Block the tags'),
            item('trash', Icons.delete_outline, 'Move to the trash'),
            header('Share and files'),
            item('share', Icons.ios_share, 'Share as a recommendation list'),
            if (count == 1)
              item('rec-card', Icons.card_giftcard_outlined, 'Make a rec card'),
            item(
                'export', Icons.table_chart_outlined, 'Export as CSV or Excel'),
            item('download', Icons.download_outlined, 'Download these fics'),
            item('ereader', Icons.tablet_android_outlined, 'Send to e-reader'),
            if (count > 0)
              item('ao3-tags', Icons.cloud_upload_outlined,
                  'Edit my AO3 bookmark tags'),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
