/// Choose which library columns show, their order, and my own extra columns.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/library/library_columns.dart';
import '../../core/i18n/strings.dart';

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
    final String? name = await _askName(
        tr('screen.library.column.chooser.dialog.add_column'), '');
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
        order: <String>[
          ..._config.order,
          tr('screen.export.import.screen.value1_value2',
              <String, String>{'value1': kCustomPrefix, 'value2': clean})
        ],
        visible: <String>{
          ..._config.visible,
          tr('screen.export.import.screen.value1_value2',
              <String, String>{'value1': kCustomPrefix, 'value2': clean})
        },
      );
    });
  }

  Future<void> _rename(String name) async {
    final String? next = await _askName(
        tr('screen.library.column.chooser.dialog.rename_the_column'), name);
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
        title:
            Text(tr('screen.library.column.chooser.dialog.delete_this_column')),
        content: Text(
          tr('screen.library.column.chooser.dialog.the_column_value1_and_the_words',
              <String, String>{'value1': name}),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
                tr('screen.library.column.chooser.dialog.delete_the_column')),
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
          decoration: InputDecoration(
            labelText: tr('screen.library.column.chooser.dialog.column_name'),
            hintText: tr(
                'screen.library.column.chooser.dialog.for_example_mood_rec_source_owned'),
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
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          title:
              Text(tr('screen.library.column.chooser.dialog.library_columns')),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr('screen.library.column.chooser.dialog.tick_the_columns_you_want_use'),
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
                        label: tr(
                            'screen.library.column.chooser.dialog.value1_value2',
                            <String, String>{
                              'value1': column.label,
                              'value2': _config.visible.contains(key)
                                  ? 'shows'
                                  : 'hidden'
                            }),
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
                              ? Text(tr(
                                  'screen.library.column.chooser.dialog.my_own_column'))
                              : Text(column.key == 'title'
                                  ? tr(
                                      'screen.library.column.chooser.dialog.always_useful')
                                  : tr(
                                      'screen.library.column.chooser.dialog.from_the_library')),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: tr(
                                    'screen.library.column.chooser.dialog.move_value1_up',
                                    <String, String>{'value1': column.label}),
                                onPressed: index == 0
                                    ? null
                                    : () => _move(index, index - 1),
                                icon: const Icon(Icons.arrow_upward, size: 18),
                              ),
                              IconButton(
                                tooltip: tr(
                                    'screen.library.column.chooser.dialog.move_value1_down',
                                    <String, String>{'value1': column.label}),
                                onPressed: index == _config.order.length - 1
                                    ? null
                                    : () => _move(index, index + 1),
                                icon:
                                    const Icon(Icons.arrow_downward, size: 18),
                              ),
                              if (custom) ...<Widget>[
                                IconButton(
                                  tooltip: tr(
                                      'screen.library.column.chooser.dialog.rename_value1',
                                      <String, String>{'value1': column.label}),
                                  onPressed: () => _rename(column.label),
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 18),
                                ),
                                IconButton(
                                  tooltip: tr(
                                      'screen.library.column.chooser.dialog.delete_value1',
                                      <String, String>{'value1': column.label}),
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
                if (largeText)
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextButton.icon(
                          key: const ValueKey<String>('add-custom-column'),
                          onPressed: _addColumn,
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(
                            tr('screen.library.column.chooser.dialog.add_my_own_column'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextButton(
                          key: const ValueKey<String>('reset-columns'),
                          onPressed: () {
                            setState(() => _config = ColumnConfig.defaults());
                          },
                          child: Text(
                            tr('screen.library.column.chooser.dialog.reset_to_default'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: <Widget>[
                      TextButton.icon(
                        key: const ValueKey<String>('add-custom-column'),
                        onPressed: _addColumn,
                        icon: const Icon(Icons.add, size: 18),
                        label: Text(tr(
                            'screen.library.column.chooser.dialog.add_my_own_column')),
                      ),
                      TextButton(
                        key: const ValueKey<String>('reset-columns'),
                        onPressed: () {
                          setState(() => _config = ColumnConfig.defaults());
                        },
                        child: Text(tr(
                            'screen.library.column.chooser.dialog.reset_to_default')),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('common.cancel')),
            ),
            FilledButton(
              key: const ValueKey<String>('save-columns'),
              onPressed: () async {
                await widget.store.save(_config);
                if (context.mounted) {
                  Navigator.of(context).pop(_config);
                }
              },
              child: Text(
                  tr('screen.library.column.chooser.dialog.use_these_columns')),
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
      title: Text(tr('screen.library.column.chooser.dialog.value1_for_value2',
          <String, String>{'value1': column, 'value2': title})),
      content: TextField(
        controller: text,
        autofocus: true,
        decoration:
            InputDecoration(labelText: tr('screen.bulk.bulk.bar.value')),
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
  if (saved != null) {
    await store.setValue(workId, column, saved);
  }
}
