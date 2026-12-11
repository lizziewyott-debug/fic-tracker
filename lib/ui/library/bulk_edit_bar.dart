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
      label: 'Last change. ${undo.label}. You can undo it.',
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
                  'Last change: ${undo.label}',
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
                label: const Text('Undo'),
              ),
              IconButton(
                key: const ValueKey<String>('bulk-undo-dismiss'),
                tooltip: 'Keep this change',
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
      label: '$count works selected. Bulk actions.',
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
                '$count selected',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('bulk-reading-status'),
                onPressed: () => _pickReadingStatus(context),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('Reading status'),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('bulk-work-status'),
                onPressed: () => _pickWorkStatus(context),
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Work status'),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('bulk-priority'),
                onPressed: () => _pickPriority(context),
                icon: const Icon(Icons.low_priority, size: 18),
                label: const Text('Priority'),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('bulk-rating'),
                onPressed: () => _pickRating(context),
                icon: const Icon(Icons.star_outline, size: 18),
                label: const Text('My rating'),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('bulk-favourite'),
                onPressed: () => _run(
                  context,
                  action: 'mark as favourite',
                  build: (BulkEditor editor) =>
                      editor.setFavourite(works, true),
                ),
                icon: const Icon(Icons.favorite_outline, size: 18),
                label: const Text('Favourite'),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('bulk-label'),
                onPressed: () => _label(context),
                icon: const Icon(Icons.sell_outlined, size: 18),
                label: const Text('Label'),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('bulk-shelf'),
                onPressed: () => _shelf(context),
                icon: const Icon(Icons.collections_bookmark_outlined, size: 18),
                label: const Text('Shelf'),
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
                label: const Text('Share'),
              ),
              if (columnNames.isNotEmpty)
                OutlinedButton.icon(
                  key: const ValueKey<String>('bulk-custom'),
                  onPressed: () => _custom(context),
                  icon: const Icon(Icons.edit_note, size: 18),
                  label: const Text('My column'),
                ),
              TextButton.icon(
                key: const ValueKey<String>('bulk-clear'),
                onPressed: onClear,
                icon: const Icon(Icons.close, size: 18),
                label: const Text('Done'),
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
        title: Text('$action ${BulkEditor.count(works)} works?'),
        content: Text(
          detail ??
              'This changes ${BulkEditor.count(works)} works on this device. '
                  'You can press Undo afterwards. No work, bookmark or note is '
                  'deleted.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Change them'),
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
        title: const Text('Set the reading status'),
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
      action: 'set the reading status to ${value.label} for',
      build: (BulkEditor editor) => editor.setReadingStatus(works, value),
    );
  }

  Future<void> _pickWorkStatus(BuildContext context) async {
    final WorkStatus? value = await showDialog<WorkStatus>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('Set the work status'),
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
      action: 'set the work status to ${value.label} for',
      build: (BulkEditor editor) => editor.setWorkStatus(works, value),
    );
  }

  Future<void> _pickPriority(BuildContext context) async {
    final Priority? value = await showDialog<Priority>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('Set the priority'),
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
      action: 'set the priority to ${value.label} for',
      build: (BulkEditor editor) => editor.setPriority(works, value),
    );
  }

  Future<void> _pickRating(BuildContext context) async {
    final int? value = await showDialog<int>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('Set my rating'),
        children: <Widget>[
          for (int stars = 5; stars >= 1; stars--)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(stars),
              child: Text('$stars stars'),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(0),
            child: const Text('No rating'),
          ),
        ],
      ),
    );
    if (value == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: value == 0 ? 'clear my rating for' : 'set $value stars for',
      build: (BulkEditor editor) =>
          editor.setRating(works, value == 0 ? null : value),
    );
  }

  Future<void> _label(BuildContext context) async {
    final TextEditingController text = TextEditingController();
    final String? add = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('My label'),
        content: TextField(
          controller: text,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Label to add or remove',
            hintText: 'For example: Rec to friends',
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
          ? 'remove the label "$name" from'
          : 'add the label "$name" to',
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('You have no shelves yet. Make one in Settings → '
            'Organize and look back.'),
      ));
      return;
    }
    final Shelf? shelf = await showDialog<Shelf>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('Put them on a shelf'),
        children: <Widget>[
          for (final Shelf shelf in shelves)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(shelf),
              child: Text('${shelf.name} (${shelf.count})'),
            ),
        ],
      ),
    );
    if (shelf == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: 'put on the shelf "${shelf.name}"',
      build: (BulkEditor editor) => editor.addToShelf(shelf.id, works),
    );
  }

  Future<void> _custom(BuildContext context) async {
    final String? column = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('Which column?'),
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
        title: Text('$column for these works'),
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
    if (value == null || !context.mounted) {
      return;
    }
    await _run(
      context,
      action: 'set "$column" for',
      build: (BulkEditor editor) => editor.setCustomValue(works, column, value),
    );
  }
}
