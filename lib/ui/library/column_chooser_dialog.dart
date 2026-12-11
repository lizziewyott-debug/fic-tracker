/// Choose which library columns show, their order, and my own extra columns.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/library/library_columns.dart';

/// Opens the chooser. Returns the new choice, or null when nothing changed.
Future<ColumnConfig?> showColumnChooser(
  BuildContext context, {
  required LibraryColumnStore store,
}) async {
  final ColumnConfig start = await store.load();
  if (!context.mounted) {
    return null;
  }
  final ColumnConfig? result = await showDialog<ColumnConfig>(
    context: context,
    builder: (BuildContext context) =>
        _ColumnChooserDialog(store: store, start: start),
  );
  return result;
}

class _ColumnChooserDialog extends StatefulWidget {
  const _ColumnChooserDialog({required this.store, required this.start});

  final LibraryColumnStore store;
  final ColumnConfig start;

  @override
  State<_ColumnChooserDialog> createState() => _ColumnChooserDialogState();
}

class _ColumnChooserDialogState extends State<_ColumnChooserDialog> {
  late ColumnConfig _config = widget.start;

  void _move(int from, int to) {
    if (to < 0 || to >= _config.order.length) {
      return;
    }
    setState(() {
      final List<String> order = List<String>.from(_config.order);
      final String key = order.removeAt(from);
      order.insert(to, key);
      _config = _config.copyWith(order: order);
    });
  }

  Future<void> _addColumn() async {
    final String? name = await _askName('Add a column', '');
    if (name == null || name.trim().isEmpty) {
      return;
    }
    final String clean = name.trim();
    if (_config.custom.contains(clean)) {
      return;
    }
    setState(() {
      _config = _config.copyWith(
        custom: <String>[..._config.custom, clean],
        order: <String>[..._config.order, '$kCustomPrefix$clean'],
        visible: <String>{..._config.visible, '$kCustomPrefix$clean'},
      );
    });
  }

  Future<void> _rename(String name) async {
    final String? next = await _askName('Rename the column', name);
    if (next == null || next.trim().isEmpty) {
      return;
    }
    await widget.store.renameColumn(_config, name, next.trim());
    final ColumnConfig saved = await widget.store.load();
    if (mounted) {
      setState(() => _config = saved);
    }
  }

  Future<void> _delete(String name) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Delete this column?'),
        content: Text(
          'The column "$name" and the words you typed in it will be removed. '
          'The works, their notes and their tags are not changed.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete the column'),
          ),
        ],
      ),
    );
    if (yes != true) {
      return;
    }
    await widget.store.deleteColumn(_config, name);
    final ColumnConfig saved = await widget.store.load();
    if (mounted) {
      setState(() => _config = saved);
    }
  }

  Future<String?> _askName(String title, String start) {
    final TextEditingController text = TextEditingController(text: start);
    return showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: text,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Column name',
            hintText: 'For example: Mood, Rec source, Owned',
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
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          title: const Text('Library columns'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Tick the columns you want. Use the arrows to move one up or '
                  'down. Your choice is kept on this device.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _config.order.length,
                    itemBuilder: (BuildContext context, int index) {
                      final String key = _config.order[index];
                      final LibraryColumn column = _config.allColumns[index];
                      final bool custom = key.startsWith(kCustomPrefix);
                      return Semantics(
                        container: true,
                        label:
                            '${column.label}, ${_config.visible.contains(key) ? 'shows' : 'hidden'}',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Checkbox(
                            value: _config.visible.contains(key),
                            onChanged: (bool? on) {
                              setState(() {
                                final Set<String> visible =
                                    Set<String>.from(_config.visible);
                                if (on == true) {
                                  visible.add(key);
                                } else {
                                  visible.remove(key);
                                }
                                _config = _config.copyWith(visible: visible);
                              });
                            },
                          ),
                          title: Text(column.label),
                          subtitle: custom
                              ? const Text('My own column')
                              : Text(column.key == 'title'
                                  ? 'Always useful'
                                  : 'From the library'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: 'Move ${column.label} up',
                                onPressed: index == 0
                                    ? null
                                    : () => _move(index, index - 1),
                                icon: const Icon(Icons.arrow_upward, size: 18),
                              ),
                              IconButton(
                                tooltip: 'Move ${column.label} down',
                                onPressed: index == _config.order.length - 1
                                    ? null
                                    : () => _move(index, index + 1),
                                icon:
                                    const Icon(Icons.arrow_downward, size: 18),
                              ),
                              if (custom) ...<Widget>[
                                IconButton(
                                  tooltip: 'Rename ${column.label}',
                                  onPressed: () => _rename(column.label),
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 18),
                                ),
                                IconButton(
                                  tooltip: 'Delete ${column.label}',
                                  onPressed: () => _delete(column.label),
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    TextButton.icon(
                      key: const ValueKey<String>('add-custom-column'),
                      onPressed: _addColumn,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add my own column'),
                    ),
                    TextButton(
                      key: const ValueKey<String>('reset-columns'),
                      onPressed: () {
                        setState(() => _config = ColumnConfig.defaults());
                      },
                      child: const Text('Reset to default'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey<String>('save-columns'),
              onPressed: () async {
                await widget.store.save(_config);
                if (context.mounted) {
                  Navigator.of(context).pop(_config);
                }
              },
              child: const Text('Use these columns'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for one value of my own column and saves it.
Future<void> editCustomColumnValue(
  BuildContext context, {
  required LibraryColumnStore store,
  required int workId,
  required String column,
  required String title,
}) async {
  final Map<String, String> values = await store.valuesFor(workId);
  if (!context.mounted) {
    return;
  }
  final TextEditingController text =
      TextEditingController(text: values[column] ?? '');
  final String? saved = await showDialog<String>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text('$column for “$title”'),
      content: TextField(
        controller: text,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Value'),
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
  if (saved != null) {
    await store.setValue(workId, column, saved);
  }
}
