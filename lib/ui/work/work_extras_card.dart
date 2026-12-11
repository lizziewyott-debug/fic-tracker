/// The "AO3 extras" card: AO3's own numbers, and facts I add by hand.
///
/// Reading AO3 happens only when I press the button, one request at a time, at
/// least 5 seconds apart. Nothing here posts to AO3 or changes the work's tags,
/// notes or status.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/ao3/extras/work_extras.dart';
import '../../core/ao3/extras/work_extras_service.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import 'work_format.dart';

class WorkExtrasCard extends StatefulWidget {
  const WorkExtrasCard({super.key, required this.work});

  final Work work;

  @override
  State<WorkExtrasCard> createState() => _WorkExtrasCardState();
}

class _WorkExtrasCardState extends State<WorkExtrasCard> {
  WorkExtrasStore? _store;
  WorkExtras? _extras;
  List<MyFact> _facts = const <MyFact>[];
  bool _loading = true;
  bool _reading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = WorkExtrasStore(AppScope.of(context).settingsDao);
      _load();
    }
  }

  Future<void> _load() async {
    final WorkExtrasStore? store = _store;
    final int? id = widget.work.id;
    if (store == null || id == null) {
      setState(() => _loading = false);
      return;
    }
    try {
      final WorkExtras? extras = await store.statsFor(id);
      final List<MyFact> facts = await store.factsFor(id);
      if (!mounted) {
        return;
      }
      setState(() {
        _extras = extras;
        _facts = facts;
        _loading = false;
      });
    } on Object {
      if (!mounted) {
        return;
      }
      setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    final AppScope scope = AppScope.of(context);
    final WorkExtrasStore? store = _store;
    final String ao3Id = (widget.work.ao3Id ?? '').trim();
    final bool ready = scope.syncService != null && ao3Id.isNotEmpty;
    if (store == null || _reading || !ready) {
      return;
    }

    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Read this work\'s AO3 page once?'),
        content: const Text(
          'Fic Tracker reads one page from AO3 and keeps the numbers it shows. '
          'It waits at least 5 seconds between AO3 requests. Nothing is sent '
          'or changed on AO3.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Read once'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }

    setState(() => _reading = true);
    try {
      final WorkExtrasService service = WorkExtrasService(
        readPage: scope.syncService!.readWorkPage,
        store: store,
      );
      final WorkExtras extras = await service.refresh(widget.work);
      if (!mounted) {
        return;
      }
      setState(() {
        _extras = extras;
        _reading = false;
      });
      _say(extras.isEmpty
          ? 'The page came through, but it showed no numbers.'
          : 'The AO3 numbers are up to date.');
    } on WorkExtrasError catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _reading = false);
      _say(error.message);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _reading = false);
      _say('The AO3 numbers could not be read: $error');
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editFact({MyFact? fact}) async {
    final MyFact? result = await showDialog<MyFact>(
      context: context,
      builder: (BuildContext context) => _FactDialog(fact: fact),
    );
    if (result == null || !mounted) {
      return;
    }
    final WorkExtrasStore? store = _store;
    final int? id = widget.work.id;
    if (store == null || id == null) {
      return;
    }
    await store.setFact(id, result.label, result.value);
    await _load();
  }

  Future<void> _removeFact(MyFact fact) async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Remove this fact?'),
        content: Text('"${fact.label}: ${fact.value}" is removed from this '
            'work only. The work itself is not touched.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove the fact'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    final WorkExtrasStore? store = _store;
    final int? id = widget.work.id;
    if (store == null || id == null) {
      return;
    }
    await store.removeFact(id, fact.label);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final TextStyle? hint =
        theme.textTheme.bodySmall?.copyWith(color: palette.mutedText);
    final bool canRead = AppScope.of(context).syncService != null &&
        (widget.work.ao3Id ?? '').trim().isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text('AO3 extras', style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 10),
            if (_loading)
              Text('Reading what you saved…', style: hint)
            else ...<Widget>[
              if (_extras == null || _extras!.isEmpty)
                Text(
                  'No AO3 numbers read yet. Use the button below to read this '
                  'work\'s page once.',
                  style: theme.textTheme.bodyMedium,
                )
              else ...<Widget>[
                _numberRow('Kudos', _extras!.kudos),
                _numberRow('Hits', _extras!.hits),
                _numberRow('Bookmarks on AO3', _extras!.bookmarks),
                _numberRow('Comments', _extras!.comments),
                _numberRow('Collections', _extras!.collections),
                if (_extras!.chapterLabel.isNotEmpty)
                  _numberText('Chapters on AO3', _extras!.chapterLabel),
                if (_extras!.fetchedAt != null)
                  Text(
                    'Read from AO3 on '
                    '${DateFormat.yMMMd().add_Hm().format(_extras!.fetchedAt!)}',
                    style: hint,
                  ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('work-extras-refresh'),
                    onPressed: canRead && !_reading ? _refresh : null,
                    icon: const Icon(Icons.refresh),
                    label: Text(_reading ? 'Reading AO3…' : 'Refresh from AO3'),
                  ),
                ],
              ),
              if (!canRead)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    (widget.work.ao3Id ?? '').trim().isEmpty
                        ? 'This work has no AO3 link, so there are no AO3 '
                            'numbers to read.'
                        : 'Set up AO3 in Settings to read a work\'s page.',
                    style: hint,
                  ),
                ),
              const Divider(height: 24),
              Semantics(
                header: true,
                child: Text('My own facts', style: theme.textTheme.titleSmall),
              ),
              const SizedBox(height: 4),
              if (_facts.isEmpty)
                Text(
                  'No facts of your own yet. Add anything you want to remember, '
                  'for example "Mood" and "Slow and quiet".',
                  style: theme.textTheme.bodyMedium,
                )
              else
                Card(
                  margin: EdgeInsets.zero,
                  color: palette.surfaceAlt,
                  child: Column(
                    children: <Widget>[
                      for (final MyFact fact in _facts)
                        ListTile(
                          key: ValueKey<String>('work-fact-${fact.label}'),
                          dense: true,
                          title: Text(fact.value),
                          subtitle: Text(fact.label),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: 'Change ${fact.label}',
                                icon: const Icon(Icons.edit_outlined, size: 20),
                                onPressed: () => _editFact(fact: fact),
                              ),
                              IconButton(
                                tooltip: 'Remove ${fact.label}',
                                icon: const Icon(Icons.close, size: 20),
                                onPressed: () => _removeFact(fact),
                              ),
                            ],
                          ),
                          onTap: () => _editFact(fact: fact),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('work-extras-add-fact'),
                onPressed: () => _editFact(),
                icon: const Icon(Icons.add),
                label: const Text('Add a fact'),
              ),
              const SizedBox(height: 6),
              Text(
                'These facts stay on this device. Nothing here is sent to AO3.',
                style: hint,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _numberRow(String label, int? value) =>
      _numberText(label, value == null ? null : formatNumber(value));

  Widget _numberText(String label, String? value) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 150,
            child: Text(
              label,
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
          ),
          Expanded(
            child: Text(
              value ?? 'Not shown',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _FactDialog extends StatefulWidget {
  const _FactDialog({this.fact});

  final MyFact? fact;

  @override
  State<_FactDialog> createState() => _FactDialogState();
}

class _FactDialogState extends State<_FactDialog> {
  late final TextEditingController _label =
      TextEditingController(text: widget.fact?.label ?? '');
  late final TextEditingController _value =
      TextEditingController(text: widget.fact?.value ?? '');

  @override
  void dispose() {
    _label.dispose();
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool canSave = _label.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(widget.fact == null ? 'Add a fact' : 'Change the fact'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('fact-label'),
            controller: _label,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Name',
              helperText: 'For example: Mood',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('fact-value'),
            controller: _value,
            decoration: const InputDecoration(
              labelText: 'Value',
              helperText: 'For example: Slow and quiet',
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: canSave
              ? () => Navigator.of(context).pop(
                    MyFact(_label.text.trim(), _value.text.trim()),
                  )
              : null,
          child: const Text('Save the fact'),
        ),
      ],
    );
  }
}
