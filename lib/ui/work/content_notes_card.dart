/// My private notes about what a fic contains, such as "Sad ending".
///
/// They stay on this device. Nothing is sent to AO3, and no fic is changed.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/reading/content_notes.dart';
import '../../theme/palettes.dart';
import '../../core/i18n/strings.dart';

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
        title: Text(tr('screen.work.content.notes.card.clear_these_notes')),
        content: Text(
          tr('screen.work.content.notes.card.the_content_notes_for_this_fic'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.work.content.notes.card.keep_them')),
          ),
          FilledButton(
            key: const ValueKey<String>('content-notes-clear-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.bulk.bulk.bar.clear')),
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
              child: Text(tr('screen.work.content.notes.card.content_notes'),
                  style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 4),
            Text(
              tr('screen.work.content.notes.card.private_these_notes_stay_on_this'),
              style: hint,
            ),
            const SizedBox(height: 10),
            if (_loading)
              const LinearProgressIndicator()
            else if (_notes.isEmpty)
              Text(tr('screen.work.content.notes.card.no_content_notes_yet'),
                  style: hint)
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
                title: Text(tr(
                    'screen.work.content.notes.card.show_on_my_reading_lists')),
                subtitle: Text(
                  tr('screen.work.content.notes.card.short_line_under_the_title_for'),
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
                  label: Text(_notes.isEmpty
                      ? tr('screen.work.content.notes.card.add_notes')
                      : tr('screen.work.content.notes.card.add_or_change')),
                ),
                if (_notes.isNotEmpty)
                  TextButton(
                    key: const ValueKey<String>('content-notes-clear'),
                    onPressed: _clear,
                    child: Text(tr('screen.bulk.bulk.bar.clear')),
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
      title: Text(tr('screen.work.content.notes.card.content_notes')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                tr('screen.work.content.notes.card.pick_note_or_type_your_own'),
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
                      decoration: InputDecoration(
                        labelText:
                            tr('screen.work.content.notes.card.my_own_note'),
                        hintText: tr(
                            'screen.work.content.notes.card.for_example_takes_place_in_winter'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (String _) => _addCustom(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const ValueKey<String>('content-note-add-custom'),
                    onPressed: _addCustom,
                    child: Text(tr('screen.common.quick.add.dialog.add')),
                  ),
                ],
              ),
              if (_chosen.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text(tr('screen.work.content.notes.card.chosen'),
                    style: theme.textTheme.titleSmall),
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
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          key: const ValueKey<String>('content-notes-save'),
          onPressed: () => Navigator.of(context).pop(_chosen),
          child: Text(tr('common.save')),
        ),
      ],
    );
  }
}
