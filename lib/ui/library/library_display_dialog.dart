/// The Library display dialog: row size, grouping and saved layouts.
library;

import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../../core/library/library_columns.dart';
import '../../core/library/library_display.dart';
import '../tags/tag_actions.dart';

class LibraryDisplayChange {
  const LibraryDisplayChange({required this.display, this.columns});

  final LibraryDisplay display;
  final ColumnConfig? columns;
}

Future<LibraryDisplayChange?> showLibraryDisplayDialog(
  BuildContext context, {
  required LibraryDisplayStore displayStore,
  required LibraryColumnStore columnStore,
  required LibraryDisplay display,
  required ColumnConfig columns,
}) {
  return showDialog<LibraryDisplayChange>(
    context: context,
    builder: (BuildContext context) => _LibraryDisplayDialog(
      displayStore: displayStore,
      columnStore: columnStore,
      startDisplay: display,
      columns: columns,
    ),
  );
}

class _LibraryDisplayDialog extends StatefulWidget {
  const _LibraryDisplayDialog({
    required this.displayStore,
    required this.columnStore,
    required this.startDisplay,
    required this.columns,
  });

  final LibraryDisplayStore displayStore;
  final LibraryColumnStore columnStore;
  final LibraryDisplay startDisplay;
  final ColumnConfig columns;

  @override
  State<_LibraryDisplayDialog> createState() => _LibraryDisplayDialogState();
}

class _LibraryDisplayDialogState extends State<_LibraryDisplayDialog> {
  late LibraryDisplay _display = widget.startDisplay;
  List<SavedLibraryLayout> _layouts = const <SavedLibraryLayout>[];

  @override
  void initState() {
    super.initState();
    _loadLayouts();
  }

  Future<void> _loadLayouts() async {
    final List<SavedLibraryLayout> list =
        await widget.displayStore.loadLayouts();
    if (!mounted) {
      return;
    }
    setState(() => _layouts = list);
  }

  Future<void> _saveCurrentLayout() async {
    final String? name = await askText(
      context,
      tr('library.display.name_layout'),
      '',
    );
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    final List<SavedLibraryLayout> next = <SavedLibraryLayout>[
      ..._layouts,
      SavedLibraryLayout(
        id: 'layout-${DateTime.now().microsecondsSinceEpoch}',
        name: name.trim(),
        columns: widget.columns,
        view: _display.view,
        rowSize: _display.rowSize,
        groupBy: _display.groupBy,
      ),
    ];
    await widget.displayStore.saveLayouts(next);
    if (!mounted) {
      return;
    }
    setState(() => _layouts = next);
  }

  Future<void> _deleteLayout(String id) async {
    final List<SavedLibraryLayout> next = <SavedLibraryLayout>[
      for (final SavedLibraryLayout layout in _layouts)
        if (layout.id != id) layout,
    ];
    await widget.displayStore.saveLayouts(next);
    if (!mounted) {
      return;
    }
    setState(() => _layouts = next);
  }

  Future<void> _applyLayout(SavedLibraryLayout layout) async {
    final LibraryDisplay next = LibraryDisplay(
      view: layout.view,
      rowSize: layout.rowSize,
      groupBy: layout.groupBy,
    );
    await widget.columnStore.save(layout.columns);
    await widget.displayStore.saveDisplay(next);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(
      LibraryDisplayChange(display: next, columns: layout.columns),
    );
  }

  Future<void> _done() async {
    await widget.displayStore.saveDisplay(_display);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(LibraryDisplayChange(display: _display));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('library.display.title')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(tr('library.display.layout'),
                  style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  ChoiceChip(
                    key: const ValueKey<String>('view-list'),
                    label: Text(tr('library.display.list')),
                    selected: _display.view == LibraryView.list,
                    onSelected: (bool _) => setState(() =>
                        _display = _display.copyWith(view: LibraryView.list)),
                  ),
                  ChoiceChip(
                    key: const ValueKey<String>('view-grid'),
                    label: Text(tr('library.display.grid')),
                    selected: _display.view == LibraryView.grid,
                    onSelected: (bool _) => setState(() =>
                        _display = _display.copyWith(view: LibraryView.grid)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(tr('library.display.row_size'),
                  style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  ChoiceChip(
                    key: const ValueKey<String>('row-size-compact'),
                    label: Text(tr('library.display.compact')),
                    selected: _display.rowSize == LibraryRowSize.compact,
                    onSelected: (bool _) => setState(() => _display =
                        _display.copyWith(rowSize: LibraryRowSize.compact)),
                  ),
                  ChoiceChip(
                    key: const ValueKey<String>('row-size-roomy'),
                    label: Text(tr('library.display.roomy')),
                    selected: _display.rowSize == LibraryRowSize.roomy,
                    onSelected: (bool _) => setState(() => _display =
                        _display.copyWith(rowSize: LibraryRowSize.roomy)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(tr('library.display.group_by'),
                  style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  for (final LibraryGroupBy group in LibraryGroupBy.values)
                    ChoiceChip(
                      key: ValueKey<String>('group-by-${group.key}'),
                      label: Text(_groupLabel(group)),
                      selected: _display.groupBy == group,
                      onSelected: (bool _) => setState(
                          () => _display = _display.copyWith(groupBy: group)),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(tr('library.display.saved_layouts'),
                  style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              if (_layouts.isEmpty)
                Text(tr('library.display.no_saved_layouts'),
                    style: Theme.of(context).textTheme.bodySmall)
              else
                for (final SavedLibraryLayout layout in _layouts)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(layout.name),
                    subtitle: Text(
                      '${_viewLabel(layout.view)} · ${_rowLabel(layout.rowSize)} · ${_groupLabel(layout.groupBy)}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        TextButton(
                          key: ValueKey<String>('apply-layout-${layout.id}'),
                          onPressed: () => _applyLayout(layout),
                          child: Text(tr('common.open')),
                        ),
                        IconButton(
                          key: ValueKey<String>('delete-layout-${layout.id}'),
                          tooltip: tr('library.display.delete_layout'),
                          onPressed: () => _deleteLayout(layout.id),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('save-layout'),
                onPressed: _saveCurrentLayout,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: Text(tr('library.display.save_current_layout')),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('library-display-done'),
          onPressed: _done,
          child: Text(tr('common.done')),
        ),
      ],
    );
  }

  String _viewLabel(LibraryView view) => view == LibraryView.grid
      ? tr('library.display.grid')
      : tr('library.display.list');

  String _rowLabel(LibraryRowSize size) => size == LibraryRowSize.compact
      ? tr('library.display.compact')
      : tr('library.display.roomy');

  String _groupLabel(LibraryGroupBy group) {
    switch (group) {
      case LibraryGroupBy.none:
        return tr('library.display.group_none');
      case LibraryGroupBy.fandom:
        return tr('library.display.group_fandom');
      case LibraryGroupBy.author:
        return tr('library.display.group_author');
      case LibraryGroupBy.series:
        return tr('library.display.group_series');
    }
  }
}
