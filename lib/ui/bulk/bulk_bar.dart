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
import '../../core/i18n/strings.dart';

/// A short line for a value that the ticked fics share, or "Mixed".
String describeValue(
  List<Work> works,
  String Function(Work work) read, {
  String? whenEmpty,
}) {
  final String empty = whenEmpty ?? tr('screen.bulk.bulk.bar.not_set');
  if (works.isEmpty) {
    return empty;
  }
  final Set<String> values = <String>{};
  for (final Work work in works) {
    final String value = read(work).trim();
    values.add(value.isEmpty ? empty : value);
  }
  if (values.length == 1) {
    return values.first;
  }
  return tr('screen.bulk.bulk.bar.mixed');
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
            label: tr('screen.bulk.bulk.bar.value1_fics_selected',
                <String, String>{'value1': '$count'}),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    tr(
                        'screen.bulk.bulk.bar.value1_value2_selected',
                        <String, String>{
                          'value1': '$count',
                          'value2': count == 1 ? 'fic' : 'fics'
                        }),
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
                        tr('screen.bulk.bulk.bar.select_all_in_this_list_value1',
                            <String,
                                String>{'value1': '${widget.selectAllCount}'}),
                      ),
                    ),
                  FilledButton.tonalIcon(
                    key: const ValueKey<String>('bulk2-actions'),
                    onPressed: _busy ? null : _openActions,
                    icon: const Icon(Icons.playlist_add_check, size: 18),
                    label: Text(tr('screen.bulk.bulk.bar.actions')),
                  ),
                  TextButton.icon(
                    key: const ValueKey<String>('bulk2-clear'),
                    onPressed: _busy ? null : widget.onClear,
                    icon: const Icon(Icons.close, size: 18),
                    label: Text(tr('screen.bulk.bulk.bar.clear')),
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
            child: Text(tr('screen.bulk.bulk.bar.now_value1',
                <String, String>{'value1': now})),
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
      title: tr('screen.bulk.bulk.bar.set_the_reading_status'),
      now: describeValue(
        _works,
        (Work work) => work.readingStatus.label,
        whenEmpty: tr('screen.bulk.bulk.bar.unread'),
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
      label: tr('screen.bulk.bulk.bar.set_the_reading_status_to_value1',
          <String, String>{'value1': value.label}),
      predicted: <int, String>{
        for (final Work work in _works)
          if (work.id != null && work.readingStatus == value)
            work.id!: tr('screen.bulk.bulk.bar.already_value1',
                <String, String>{'value1': value.label}),
      },
      run: (List<Work> works) => _actions().setReadingStatus(works, value),
    );
  }

  Future<void> _pickFavourite() async {
    final bool? value = await _pickOne<bool>(
      title: tr('screen.bulk.bulk.bar.favourite'),
      now: describeValue(
        _works,
        (Work work) => work.isFavorite
            ? tr('screen.bulk.bulk.bar.favourite')
            : tr('screen.bulk.bulk.bar.not_favourite'),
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
      label: value
          ? tr('screen.bulk.bulk.bar.mark_as_favourite')
          : tr('screen.bulk.bulk.bar.remove_the_favourite_mark_from'),
      predicted: <int, String>{
        for (final Work work in _works)
          if (work.id != null && work.isFavorite == value)
            work.id!: value
                ? tr('screen.bulk.bulk.bar.already_favourite')
                : tr('screen.bulk.bulk.bar.not_favourite_18'),
      },
      run: (List<Work> works) => _actions().setFavourite(works, value),
    );
  }

  Future<void> _pickRating() async {
    final int? value = await _pickOne<int>(
      title: tr('screen.bulk.bulk.bar.set_my_rating'),
      now: describeValue(
        _works,
        (Work work) => work.personalRating?.toString() ?? '',
        whenEmpty: tr('screen.bulk.bulk.bar.no_rating'),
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
      label: rating == null
          ? tr('screen.bulk.bulk.bar.clear_my_rating_for')
          : tr('screen.bulk.bulk.bar.set_value1_stars_for',
              <String, String>{'value1': '$rating'}),
      predicted: <int, String>{
        for (final Work work in _works)
          if (work.id != null && work.personalRating == rating)
            work.id!: tr('screen.bulk.bulk.bar.already_has_this_rating'),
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
      whenEmpty: tr('screen.bulk.bulk.bar.not_set'),
    );
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
      helpText: started
          ? tr('screen.bulk.bulk.bar.date_started')
          : tr('screen.bulk.bulk.bar.date_finished'),
    );
    if (picked == null || !mounted) {
      return;
    }
    await _run(
      label: started
          ? tr('screen.bulk.bulk.bar.set_the_date_started_for')
          : tr('screen.bulk.bulk.bar.set_the_date_finished_for'),
      detail: tr(
          'screen.bulk.bulk.bar.now_value1_3', <String, String>{'value1': now}),
      run: (List<Work> works) => _actions().setDates(
        works,
        started: started ? picked : null,
        finished: started ? null : picked,
      ),
    );
  }

  Future<void> _pickPriority() async {
    final Priority? value = await _pickOne<Priority>(
      title: tr('screen.bulk.bulk.bar.set_the_to_be_read_priority'),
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
      label: tr('screen.bulk.bulk.bar.set_the_tbr_priority_to_value1',
          <String, String>{'value1': value.label}),
      predicted: <int, String>{
        for (final Work work in _works)
          if (work.id != null && work.priority == value)
            work.id!: tr('screen.bulk.bulk.bar.already_value1',
                <String, String>{'value1': value.label}),
      },
      run: (List<Work> works) => _actions().setPriority(works, value),
    );
  }

  Future<void> _pickRecommendedBy() async {
    final TextEditingController text = TextEditingController();
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.bulk.bulk.bar.who_recommended_it')),
        content: TextField(
          key: const ValueKey<String>('bulk2-recommended-field'),
          controller: text,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr('screen.bulk.bulk.bar.name'),
            hintText: tr('screen.bulk.bulk.bar.leave_empty_to_clear_it'),
          ),
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    text.dispose();
    if (value == null || !mounted) {
      return;
    }
    await _run(
      label: tr('screen.bulk.bulk.bar.set_who_recommended_it_for'),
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
      'mood' => tr('screen.bulk.bulk.bar.mood_tag'),
      'trope' => tr('screen.bulk.bulk.bar.trope_tag'),
      _ => 'label',
    };
    final TextEditingController text = TextEditingController();
    final String? answer = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.bulk.bulk.bar.my_value1',
            <String, String>{'value1': what})),
        content: TextField(
          key: const ValueKey<String>('bulk2-tag-field'),
          controller: text,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr('screen.bulk.bulk.bar.the_value1_to_add_or_remove',
                <String, String>{'value1': what}),
            hintText: action == 'mood'
                ? tr('screen.bulk.bulk.bar.for_example_cosy')
                : tr('screen.bulk.bulk.bar.for_example_slow_burn'),
          ),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('remove:${text.text}'),
            child: Text(tr('screen.bulk.bulk.bar.remove_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('add:${text.text}'),
            child: Text(tr('screen.bulk.bulk.bar.add_it')),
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
      label: tr(
          'screen.bulk.bulk.bar.value1_the_value2_value3_value4',
          <String, String>{
            'value1': remove ? 'remove' : 'add',
            'value2': what,
            'value3': name,
            'value4': remove ? 'from' : 'to'
          }),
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('screen.bulk.bulk.bar.you_have_no_shelves_yet_make')),
      ));
      return;
    }
    final Shelf? shelf = await _pickOne<Shelf>(
      title: add
          ? tr('screen.bulk.bulk.bar.add_to_shelf')
          : tr('screen.bulk.bulk.bar.remove_from_shelf'),
      now: tr('screen.bulk.bulk.bar.value1_shelves',
          <String, String>{'value1': '${shelves.length}'}),
      choices: <String, Shelf>{
        for (final Shelf shelf in shelves)
          '${shelf.name} (${shelf.count})': shelf,
      },
    );
    if (shelf == null || !mounted) {
      return;
    }
    await _run(
      label:
          tr('screen.bulk.bulk.bar.value1_the_shelf_value2', <String, String>{
        'value1': add
            ? tr('screen.bulk.bulk.bar.add_to')
            : tr('screen.bulk.bulk.bar.remove_from'),
        'value2': shelf.name
      }),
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
        title: Text(tr('screen.bulk.bulk.bar.make_shelf')),
        content: TextField(
          key: const ValueKey<String>('bulk2-shelf-name'),
          controller: text,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr('screen.bulk.bulk.bar.shelf_name'),
            hintText: tr('screen.bulk.bulk.bar.for_example_winter_reads'),
          ),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: Text(tr('screen.bulk.bulk.bar.make_it')),
          ),
        ],
      ),
    );
    text.dispose();
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    await _run(
      label: tr('screen.bulk.bulk.bar.make_the_shelf_value1_and_add',
          <String, String>{'value1': name.trim()}),
      run: (List<Work> works) => _actions().createShelfWith(works, name.trim()),
    );
  }

  Future<void> _pickColumn() async {
    if (widget.columnNames.isEmpty) {
      return;
    }
    final String? column = await _pickOne<String>(
      title: tr('screen.bulk.bulk.bar.which_column'),
      now: tr('screen.bulk.bulk.bar.value1_of_my_columns',
          <String, String>{'value1': '${widget.columnNames.length}'}),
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
        title: Text(tr('screen.bulk.bulk.bar.value1_for_these_fics',
            <String, String>{'value1': column})),
        content: TextField(
          controller: text,
          autofocus: true,
          decoration:
              InputDecoration(labelText: tr('screen.bulk.bulk.bar.value')),
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    text.dispose();
    if (value == null || !mounted) {
      return;
    }
    await _run(
      label: tr('screen.bulk.bulk.bar.set_value1_for',
          <String, String>{'value1': column}),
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
            if (work.id != null) work.id!: describeProblem(error).message,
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
        return PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: <Widget>[
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 16),
                Expanded(child: Text(tr('screen.bulk.bulk.bar.working'))),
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
          title: Text(run.changed
              ? tr('screen.bulk.bulk.bar.done')
              : tr('screen.bulk.bulk.bar.nothing_changed')),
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
                    Text(tr('screen.bulk.bulk.bar.could_not_change'),
                        style: theme.textTheme.titleSmall),
                    for (final MapEntry<int, String> failure
                        in run.failed.entries.take(10))
                      Text(
                        tr(
                            'screen.bulk.bulk.bar.value1_value2',
                            <String, String>{
                              'value1': byId[failure.key]?.title ??
                                  tr('screen.bulk.bulk.bar.fic'),
                              'value2': failure.value
                            }),
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                  if (run.skipped.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(tr('screen.bulk.bulk.bar.skipped'),
                        style: theme.textTheme.titleSmall),
                    for (final MapEntry<int, String> skip
                        in run.skipped.entries.take(10))
                      Text(
                        tr(
                            'screen.bulk.bulk.bar.value1_value2',
                            <String, String>{
                              'value1': byId[skip.key]?.title ??
                                  tr('screen.bulk.bulk.bar.fic'),
                              'value2': skip.value
                            }),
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
                child: Text(tr('screen.bulk.bulk.bar.undo')),
              ),
            if (run.failed.isNotEmpty)
              FilledButton(
                key: const ValueKey<String>('bulk2-retry-failed'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(tr('screen.bulk.bulk.bar.retry_failed')),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('common.close')),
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
      label: authors
          ? tr('screen.bulk.bulk.bar.block_the_authors_of')
          : tr('screen.bulk.bulk.bar.block_the_tags_on'),
      detail: tr('screen.bulk.bulk.bar.blocking_only_hides_it_changes_nothing'),
      run: (List<Work> works) => authors
          ? _actions().blockAuthors(works)
          : _actions().blockTags(works),
    );
  }

  Future<void> _toTrash() async {
    await _run(
      label: tr('screen.bulk.bulk.bar.move_to_the_trash'),
      detail: tr('screen.bulk.bulk.bar.the_fics_leave_every_list_and'),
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:
          Text(tr('screen.bulk.bulk.bar.the_export_screen_writes_your_whole')),
    ));
    await ExportScreen.open(context);
  }

  Future<void> _ao3Tags() async {
    final bool? saved = await BookmarkTagEditScreen.open(context, _works);
    if (saved == true && mounted) {
      widget.onRun(BulkRun(
          label: tr('screen.bulk.bulk.bar.edited_my_ao3_bookmark_tags')));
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
            title: Text(tr('help.copies.title')),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('screen.bulk.bulk.bar.choose_the_fic_to_keep_the'),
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
                child: Text(tr('common.cancel')),
              ),
              FilledButton(
                key: const ValueKey<String>('bulk2-merge-go'),
                onPressed: () => Navigator.of(context).pop(chosen),
                child: Text(tr('screen.bulk.bulk.bar.merge')),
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
      label: tr('screen.bulk.bulk.bar.merge_the_ticked_copies_into_one'),
      detail: tr('screen.bulk.bulk.bar.the_other_copies_leave_the_library'),
      run: (List<Work> works) => _actions().mergeCopies(works, keepId: keepId),
    );
  }

  Future<void> _hideFromPicks() async {
    final String? choice = await _pickOne<String>(
      title: tr('screen.bulk.bulk.bar.random_pick'),
      now: tr('screen.bulk.bulk.bar.random_pick_uses_the_unread_fics'),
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
      label: hidden
          ? tr('screen.bulk.bulk.bar.hide_from_the_random_pick')
          : tr('screen.bulk.bulk.bar.show_in_the_random_pick'),
      detail: tr('screen.bulk.bulk.bar.the_fics_stay_in_every_list'),
      run: (List<Work> works) =>
          _actions().setHiddenFromPicks(works, hidden: hidden),
    );
  }

  Future<void> _clearGone() async {
    await _run(
      label: tr('screen.bulk.bulk.bar.clear_the_gone_from_ao3_mark'),
      detail: tr('screen.bulk.bulk.bar.only_the_mark_goes_the_fic'),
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
          title: Text(tr('screen.bulk.bulk.bar.download_these_fics')),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    tr('screen.bulk.bulk.bar.choose_the_file_types_the_queue'),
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
              child: Text(tr('common.cancel')),
            ),
            FilledButton(
              key: const ValueKey<String>('bulk2-download-go'),
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(chosen),
              child: Text(tr('screen.bulk.bulk.bar.start_the_download')),
            ),
          ],
        ),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) {
      return;
    }
    await _run(
      label: tr('screen.bulk.bulk.bar.start_the_download_of'),
      run: (List<Work> works) => _actions()
          .queueDownloads(works, queue: scope.downloadQueue, formats: picked),
    );
  }

  Future<void> _sendToEreader() async {
    final EreaderTarget? target = await _pickOne<EreaderTarget>(
      title: tr('screen.bulk.bulk.bar.send_to_reader'),
      now: tr('screen.bulk.bulk.bar.the_best_saved_file_of_each'),
      choices: <String, EreaderTarget>{
        for (final EreaderTarget device in kEreaderTargets)
          '${device.name} (${device.formats.map((DownloadFormat f) => f.label).join(', ')})':
              device,
      },
    );
    if (target == null || !mounted) {
      return;
    }
    final String? folder = await pickWritableFolder(
      context,
      title: tr('screen.bulk.bulk.bar.which_folder_belongs_to_your_reader'),
      refusal: tr('screen.bulk.bulk.bar.fic_tracker_cannot_write_in_that'),
    );
    if (folder == null || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await _run(
      label: tr('screen.bulk.bulk.bar.copy_to_my_value1',
          <String, String>{'value1': target.name}),
      detail: tr('screen.bulk.bulk.bar.the_copies_stay_in_that_folder'),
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
              child: Text(
                  tr('screen.bulk.bulk.bar.actions_for_value1_fics',
                      <String, String>{'value1': '$count'}),
                  style: theme.textTheme.titleMedium),
            ),
            header(tr('help.reading.topic')),
            item('reading-status', Icons.menu_book_outlined,
                tr('screen.bulk.bulk.bar.reading_status')),
            item('favourite', Icons.favorite_outline,
                tr('screen.bulk.bulk.bar.mark_as_favourite_97')),
            item('rating', Icons.star_outline,
                tr('screen.bulk.bulk.bar.my_rating')),
            item('started', Icons.event_available_outlined,
                tr('screen.bulk.bulk.bar.date_started')),
            item('finished', Icons.event_busy_outlined,
                tr('screen.bulk.bulk.bar.date_finished')),
            header(tr('screen.bulk.bulk.bar.lists')),
            item('shelf-add', Icons.collections_bookmark_outlined,
                tr('screen.bulk.bulk.bar.add_to_shelf')),
            item('shelf-remove', Icons.playlist_remove,
                tr('screen.bulk.bulk.bar.remove_from_shelf')),
            item('shelf-new', Icons.add,
                tr('screen.bulk.bulk.bar.make_new_shelf')),
            item('priority', Icons.low_priority,
                tr('screen.bulk.bulk.bar.tbr_priority')),
            item('recommended', Icons.person_outline,
                tr('screen.bulk.bulk.bar.who_recommended_it_103')),
            header(tr('screen.bulk.bulk.bar.my_own_tags')),
            item('label', Icons.sell_outlined,
                tr('screen.bulk.bulk.bar.add_or_remove_label')),
            item('mood', Icons.mood_outlined,
                tr('screen.bulk.bulk.bar.add_or_remove_mood')),
            item('trope', Icons.auto_awesome_outlined,
                tr('screen.bulk.bulk.bar.add_or_remove_trope')),
            if (hasColumns)
              item('column', Icons.view_column_outlined,
                  tr('screen.bulk.bulk.bar.set_one_of_my_columns')),
            header(tr('screen.bulk.bulk.bar.copies_and_safety')),
            if (count > 1)
              item('merge', Icons.merge_type, tr('help.copies.title')),
            item('picks', Icons.casino_outlined,
                tr('screen.bulk.bulk.bar.hide_from_the_random_pick_111')),
            item('gone', Icons.cloud_off_outlined,
                tr('screen.bulk.bulk.bar.clear_the_gone_from_ao3_mark_113')),
            item('block-authors', Icons.person_off_outlined,
                tr('screen.bulk.bulk.bar.block_the_authors')),
            item('block-tags', Icons.label_off_outlined,
                tr('screen.bulk.bulk.bar.block_the_tags')),
            item('trash', Icons.delete_outline,
                tr('screen.bulk.bulk.bar.move_to_the_trash_117')),
            header(tr('screen.bulk.bulk.bar.share_and_files')),
            item('share', Icons.ios_share,
                tr('screen.bulk.bulk.bar.share_as_recommendation_list')),
            if (count == 1)
              item('rec-card', Icons.card_giftcard_outlined,
                  tr('screen.bulk.bulk.bar.make_rec_card')),
            item('export', Icons.table_chart_outlined,
                tr('screen.bulk.bulk.bar.export_as_csv_or_excel')),
            item('download', Icons.download_outlined,
                tr('screen.bulk.bulk.bar.download_these_fics')),
            item('ereader', Icons.tablet_android_outlined,
                tr('screen.bulk.bulk.bar.send_to_reader')),
            if (count > 0)
              item('ao3-tags', Icons.cloud_upload_outlined,
                  tr('screen.bulk.bulk.bar.edit_my_ao3_bookmark_tags')),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
