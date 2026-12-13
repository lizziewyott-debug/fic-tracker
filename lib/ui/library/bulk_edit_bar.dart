/// The bar that appears when works are selected: change many at once and undo.
///
/// It never deletes a work, a bookmark or a note. Every action asks first.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/library/bulk_edit.dart';
import '../../core/library/library_columns.dart';
import '../../core/org/org_store.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import '../share/share_screen.dart';
import '../../core/i18n/strings.dart';

/// The line that keeps the last bulk change undoable, after the works are
/// unticked. It stays until I undo it, dismiss it, or make another change.
class BulkUndoBar extends StatelessWidget {
  const BulkUndoBar({
    super.key,
    required this.undo,
    required this.onUndo,
    required this.onDismiss,
  });

  final BulkUndo undo;
  final Future<void> Function() onUndo;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Semantics(
      container: true,
      label: tr('screen.library.bulk.edit.bar.last_change_value1_you_can_undo',
          <String, String>{'value1': undo.label}),
      child: Material(
        color: palette.surfaceAlt,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: <Widget>[
              Icon(Icons.history, size: 18, color: palette.mutedText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('screen.library.bulk.edit.bar.last_change_value1',
                      <String, String>{'value1': undo.label}),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(color: palette.mutedText),
                ),
              ),
              TextButton.icon(
                key: const ValueKey<String>('bulk-undo'),
                onPressed: () => onUndo(),
                icon: const Icon(Icons.undo, size: 18),
                label: Text(tr('screen.bulk.bulk.bar.undo')),
              ),
              IconButton(
                key: const ValueKey<String>('bulk-undo-dismiss'),
                tooltip: tr('screen.library.bulk.edit.bar.keep_this_change'),
                onPressed: onDismiss,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BulkEditBar extends StatelessWidget {
  const BulkEditBar({
    super.key,
    required this.works,
    required this.onChanged,
    required this.onClear,
    required this.columnNames,
  });

  /// The works I ticked.
  final List<Work> works;

  /// Called with what changed, so the screen can offer Undo and read again.
  final void Function(BulkUndo? undo) onChanged;
  final VoidCallback onClear;

  /// The names of my own columns, for the "set a value" action.
  final List<String> columnNames;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final int count = BulkEditor.count(works);

    return Semantics(
      container: true,
      label: tr(
          'screen.library.bulk.edit.bar.value1_fics_selected_bulk_actions',
          <String, String>{'value1': '$count'}),
      child: Material(
        color: palette.surfaceAlt,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                tr('screen.library.bulk.edit.bar.value1_selected',
                    <String, String>{'value1': '$count'}),
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('bulk-reading-status'),
                onPressed: () => _pickReadingStatus(context),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: Text(tr('screen.bulk.bulk.bar.reading_status')),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('bulk-work-status'),
                onPressed: () => _pickWorkStatus(context),
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: Text(tr('screen.work.work.detail.screen.fic_status')),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('bulk-priority'),
                onPressed: () => _pickPriority(context),
                icon: const Icon(Icons.low_priority, size: 18),
                label: Text(tr('screen.library.bulk.edit.bar.priority')),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('bulk-rating'),
                onPressed: () => _pickRating(context),
                icon: const Icon(Icons.star_outline, size: 18),
                label: Text(tr('screen.bulk.bulk.bar.my_rating')),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('bulk-favourite'),
                onPressed: () => _run(
                  context,
                  action: tr('screen.bulk.bulk.bar.mark_as_favourite'),
                  build: (BulkEditor editor) =>
                      editor.setFavourite(works, true),
                ),
                icon: const Icon(Icons.favorite_outline, size: 18),
                label: Text(tr('screen.bulk.bulk.bar.favourite')),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('bulk-label'),
                onPressed: () => _label(context),
                icon: const Icon(Icons.sell_outlined, size: 18),
                label: Text(tr('screen.library.bulk.edit.bar.label')),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('bulk-shelf'),
                onPressed: () => _shelf(context),
                icon: const Icon(Icons.collections_bookmark_outlined, size: 18),
                label: Text(tr('screen.export.notes.export.screen.shelf')),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('bulk-share'),
                onPressed: () => ShareScreen.open(
                  context,
                  preselected: <int>{
                    for (final Work work in works)
                      if (work.id != null) work.id!,
                  },
                ),
                icon: const Icon(Icons.ios_share, size: 18),
                label: Text(tr('screen.library.bulk.edit.bar.share')),
              ),
              if (columnNames.isNotEmpty)
                OutlinedButton.icon(
                  key: const ValueKey<String>('bulk-custom'),
                  onPressed: () => _custom(context),
                  icon: const Icon(Icons.edit_note, size: 18),
                  label: Text(tr('screen.library.bulk.edit.bar.my_column')),
                ),
              TextButton.icon(
                key: const ValueKey<String>('bulk-clear'),
                onPressed: onClear,
                icon: const Icon(Icons.close, size: 18),
                label: Text(tr('screen.bulk.bulk.bar.done')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _confirm(BuildContext context, String action,
      {String? detail}) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr(
            'screen.bulk.bulk.confirm.value1_value2_fics', <String, String>{
          'value1': action,
          'value2': '${BulkEditor.count(works)}'
        })),
        content: Text(
          detail ??
              tr('screen.library.bulk.edit.bar.this_changes_value1_fics_on_this',
                  <String, String>{'value1': '${BulkEditor.count(works)}'}),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.bulk.bulk.confirm.change_them')),
          ),
        ],
      ),
    );
    return yes == true;
  }

  Future<void> _run(
    BuildContext context, {
    required String action,
    required Future<BulkUndo?> Function(BulkEditor editor) build,
    String? detail,
  }) async {
    // Taken before the dialog so no context is used after the wait.
    final AppScope scope = AppScope.of(context);
    if (!await _confirm(context, action, detail: detail)) {
      return;
    }
    final BulkEditor editor = BulkEditor(
        scope.database, scope.workDao, LibraryColumnStore(scope.settingsDao));
    final BulkUndo? undo = await build(editor);
    onChanged(undo);
  }

  Future<void> _pickReadingStatus(BuildContext context) async {
    final ReadingStatus? value = await showDialog<ReadingStatus>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(tr('screen.bulk.bulk.bar.set_the_reading_status')),
        children: <Widget>[
          for (final ReadingStatus status in ReadingStatus.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(status),
              child: Text(status.label),
            ),
        ],
      ),
    );
    if (value == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: tr('screen.bulk.bulk.bar.set_the_reading_status_to_value1',
          <String, String>{'value1': value.label}),
      build: (BulkEditor editor) => editor.setReadingStatus(works, value),
    );
  }

  Future<void> _pickWorkStatus(BuildContext context) async {
    final WorkStatus? value = await showDialog<WorkStatus>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(tr('screen.library.bulk.edit.bar.set_the_fic_status')),
        children: <Widget>[
          for (final WorkStatus status in WorkStatus.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(status),
              child: Text(status.label),
            ),
        ],
      ),
    );
    if (value == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: tr('screen.library.bulk.edit.bar.set_the_fic_status_to_value1',
          <String, String>{'value1': value.label}),
      build: (BulkEditor editor) => editor.setWorkStatus(works, value),
    );
  }

  Future<void> _pickPriority(BuildContext context) async {
    final Priority? value = await showDialog<Priority>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(tr('screen.library.bulk.edit.bar.set_the_priority')),
        children: <Widget>[
          for (final Priority priority in Priority.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(priority),
              child: Text(priority.label),
            ),
        ],
      ),
    );
    if (value == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: tr('screen.library.bulk.edit.bar.set_the_priority_to_value1_for',
          <String, String>{'value1': value.label}),
      build: (BulkEditor editor) => editor.setPriority(works, value),
    );
  }

  Future<void> _pickRating(BuildContext context) async {
    final int? value = await showDialog<int>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(tr('screen.bulk.bulk.bar.set_my_rating')),
        children: <Widget>[
          for (int stars = 5; stars >= 1; stars--)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(stars),
              child: Text(tr('screen.library.bulk.edit.bar.value1_stars',
                  <String, String>{'value1': '$stars'})),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(0),
            child: Text(tr('screen.bulk.bulk.bar.no_rating')),
          ),
        ],
      ),
    );
    if (value == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: value == 0
          ? tr('screen.bulk.bulk.bar.clear_my_rating_for')
          : tr('screen.bulk.bulk.bar.set_value1_stars_for',
              <String, String>{'value1': '$value'}),
      build: (BulkEditor editor) =>
          editor.setRating(works, value == 0 ? null : value),
    );
  }

  Future<void> _label(BuildContext context) async {
    final TextEditingController text = TextEditingController();
    final String? add = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.library.bulk.edit.bar.my_label')),
        content: TextField(
          controller: text,
          autofocus: true,
          decoration: InputDecoration(
            labelText:
                tr('screen.library.bulk.edit.bar.label_to_add_or_remove'),
            hintText:
                tr('screen.library.bulk.edit.bar.for_example_rec_to_friends'),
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
    if (add == null || add.length < 5 || !context.mounted) {
      return;
    }
    final bool removing = add.startsWith('remove:');
    final String name = add.substring(add.indexOf(':') + 1).trim();
    if (name.isEmpty) {
      return;
    }
    await _run(
      context,
      action: removing
          ? tr('screen.library.bulk.edit.bar.remove_the_label_value1_from',
              <String, String>{'value1': name})
          : tr('screen.library.bulk.edit.bar.add_the_label_value1_to',
              <String, String>{'value1': name}),
      build: (BulkEditor editor) => removing
          ? editor.removeLabel(works, name)
          : editor.addLabel(works, name),
    );
  }

  Future<void> _shelf(BuildContext context) async {
    final AppScope scope = AppScope.of(context);
    final List<Shelf> shelves =
        await OrgStore(scope.database, scope.workDao).shelves();
    if (!context.mounted) {
      return;
    }
    if (shelves.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            tr('screen.library.bulk.edit.bar.you_have_no_shelves_yet_make')),
      ));
      return;
    }
    final Shelf? shelf = await showDialog<Shelf>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(tr('screen.library.bulk.edit.bar.put_them_on_shelf')),
        children: <Widget>[
          for (final Shelf shelf in shelves)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(shelf),
              child: Text(tr(
                  'screen.export.notes.export.screen.value1_value2',
                  <String, String>{
                    'value1': shelf.name,
                    'value2': '${shelf.count}'
                  })),
            ),
        ],
      ),
    );
    if (shelf == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: tr('screen.library.bulk.edit.bar.put_on_the_shelf_value1',
          <String, String>{'value1': shelf.name}),
      build: (BulkEditor editor) => editor.addToShelf(shelf.id, works),
    );
  }

  Future<void> _custom(BuildContext context) async {
    final String? column = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(tr('screen.bulk.bulk.bar.which_column')),
        children: <Widget>[
          for (final String name in columnNames)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(name),
              child: Text(name),
            ),
        ],
      ),
    );
    if (column == null || !context.mounted) {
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
    if (value == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: tr('screen.bulk.bulk.bar.set_value1_for',
          <String, String>{'value1': column}),
      build: (BulkEditor editor) => editor.setCustomValue(works, column, value),
    );
  }
}
