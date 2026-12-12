/// My private notes about what a fic contains, such as "Sad ending".
///
/// They stay on this device. Nothing is sent to AO3, and no fic is changed.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/reading/content_notes.dart';
import '../../theme/palettes.dart';

class ContentNotesCard extends StatefulWidget {
  const ContentNotesCard({super.key, required this.work});

  final Work work;

  @override
  State<ContentNotesCard> createState() => _ContentNotesCardState();
}

class _ContentNotesCardState extends State<ContentNotesCard> {
  ContentNotes? _store;
  List<String> _notes = const <String>[];
  bool _showOnLists = false;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = ContentNotes(AppScope.of(context).settingsDao);
      _load();
    }
  }

  Future<void> _load() async {
    final ContentNotes? store = _store;
    final int? id = widget.work.id;
    if (store == null || id == null) {
      setState(() => _loading = false);
      return;
    }
    final List<String> notes = await store.forWork(id);
    final bool show = await store.showOnLists();
    if (!mounted) {
      return;
    }
    setState(() {
      _notes = notes;
      _showOnLists = show;
      _loading = false;
    });
  }

  Future<void> _edit() async {
    final ContentNotes? store = _store;
    final int? id = widget.work.id;
    if (store == null || id == null) {
      return;
    }
    final List<String>? result = await showDialog<List<String>>(
      context: context,
      builder: (BuildContext context) => _NotesDialog(initial: _notes),
    );
    if (result == null || !mounted) {
      return;
    }
    await store.save(id, result);
    await _load();
  }

  Future<void> _clear() async {
    final ContentNotes? store = _store;
    final int? id = widget.work.id;
    if (store == null || id == null) {
      return;
    }
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Clear these notes?'),
        content: const Text(
          'The content notes for this fic are removed. The fic, its bookmark '
          'and its other notes stay as they are.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep them'),
          ),
          FilledButton(
            key: const ValueKey<String>('content-notes-clear-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) {
      return;
    }
    await store.clear(id);
    await _load();
  }

  Future<void> _setShowOnLists(bool value) async {
    final ContentNotes? store = _store;
    if (store == null) {
      return;
    }
    setState(() => _showOnLists = value);
    await store.setShowOnLists(value);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final TextStyle? hint =
        theme.textTheme.bodySmall?.copyWith(color: palette.mutedText);

    return Card(
      key: const ValueKey<String>('content-notes-card'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text('Content notes', style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 4),
            Text(
              'Private. These notes stay on this device and are never posted.',
              style: hint,
            ),
            const SizedBox(height: 10),
            if (_loading)
              const LinearProgressIndicator()
            else if (_notes.isEmpty)
              Text('No content notes yet.', style: hint)
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final String note in _notes) Chip(label: Text(note)),
                ],
              ),
            const SizedBox(height: 10),
            MergeSemantics(
              child: SwitchListTile(
                key: const ValueKey<String>('content-notes-switch'),
                contentPadding: EdgeInsets.zero,
                value: _showOnLists,
                title: const Text('Show on my reading lists'),
                subtitle: Text(
                  'A short line under the title, for example on To Be Read.',
                  style: hint,
                ),
                onChanged: _setShowOnLists,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.tonalIcon(
                  key: const ValueKey<String>('content-notes-open'),
                  onPressed: _loading ? null : _edit,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(_notes.isEmpty ? 'Add notes' : 'Add or change'),
                ),
                if (_notes.isNotEmpty)
                  TextButton(
                    key: const ValueKey<String>('content-notes-clear'),
                    onPressed: _clear,
                    child: const Text('Clear'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The editor: the preset notes as chips, and a field for my own words.
class _NotesDialog extends StatefulWidget {
  const _NotesDialog({required this.initial});

  final List<String> initial;

  @override
  State<_NotesDialog> createState() => _NotesDialogState();
}

class _NotesDialogState extends State<_NotesDialog> {
  late final List<String> _chosen = List<String>.from(widget.initial);
  final TextEditingController _custom = TextEditingController();

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  bool _has(String note) =>
      _chosen.any((String item) => item.toLowerCase() == note.toLowerCase());

  void _toggle(String note) {
    setState(() {
      if (_has(note)) {
        _chosen.removeWhere(
          (String item) => item.toLowerCase() == note.toLowerCase(),
        );
      } else if (_chosen.length < ContentNotes.maxNotes) {
        _chosen.add(note);
      }
    });
  }

  void _addCustom() {
    final String text = _custom.text.trim();
    if (text.isEmpty) {
      return;
    }
    setState(() {
      if (!_has(text) && _chosen.length < ContentNotes.maxNotes) {
        _chosen.add(text);
      }
      _custom.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Content notes'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'Pick a note, or type your own. These notes are private.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (int index = 0;
                      index < ContentNotes.presets.length;
                      index++)
                    FilterChip(
                      key: ValueKey<String>('content-note-preset-$index'),
                      label: Text(ContentNotes.presets[index]),
                      selected: _has(ContentNotes.presets[index]),
                      onSelected: (bool _) =>
                          _toggle(ContentNotes.presets[index]),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('content-note-custom-field'),
                      controller: _custom,
                      decoration: const InputDecoration(
                        labelText: 'My own note',
                        hintText: 'For example: takes place in winter',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (String _) => _addCustom(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const ValueKey<String>('content-note-add-custom'),
                    onPressed: _addCustom,
                    child: const Text('Add'),
                  ),
                ],
              ),
              if (_chosen.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text('Chosen', style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final String note in _chosen)
                      InputChip(
                        key: ValueKey<String>('content-note-chosen-$note'),
                        label: Text(note),
                        onDeleted: () => _toggle(note),
                      ),
                  ],
                ),
              ],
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
          key: const ValueKey<String>('content-notes-save'),
          onPressed: () => Navigator.of(context).pop(_chosen),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
