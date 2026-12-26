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
import '../../core/i18n/strings.dart';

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
        title: Text(
            tr('screen.work.work.extras.card.read_this_fic_ao3_page_once')),
        content: Text(
          tr('screen.work.work.extras.card.fic_tracker_reads_one_page_from'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.work.work.extras.card.read_once')),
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
          ? tr('screen.work.work.extras.card.the_page_came_through_but_it')
          : tr('screen.work.work.extras.card.the_ao3_numbers_are_up_to'));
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
      _say(tr('screen.work.work.extras.card.the_ao3_numbers_could_not_be',
          <String, String>{'value1': describeProblem(error).message}));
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
        title: Text(tr('screen.work.work.extras.card.remove_this_fact')),
        content: Text(tr(
            'screen.work.work.extras.card.value1_value2_is_removed_from_this',
            <String, String>{'value1': fact.label, 'value2': fact.value})),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.work.work.extras.card.remove_the_fact')),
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
              child: Text(tr('screen.work.work.extras.card.ao3_extras'),
                  style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 10),
            if (_loading)
              Text(tr('screen.work.work.extras.card.reading_what_you_saved'),
                  style: hint)
            else ...<Widget>[
              if (_extras == null || _extras!.isEmpty)
                Text(
                  tr('screen.work.work.extras.card.no_ao3_numbers_read_yet_use'),
                  style: theme.textTheme.bodyMedium,
                )
              else ...<Widget>[
                _numberRow(
                    tr('screen.work.work.extras.card.kudos'), _extras!.kudos),
                _numberRow(
                    tr('screen.work.work.extras.card.hits'), _extras!.hits),
                _numberRow(tr('screen.work.work.extras.card.bookmarks_on_ao3'),
                    _extras!.bookmarks),
                _numberRow(tr('screen.work.work.extras.card.comments'),
                    _extras!.comments),
                _numberRow(tr('screen.work.work.extras.card.collections'),
                    _extras!.collections),
                if (_extras!.chapterLabel.isNotEmpty)
                  _numberText(
                      tr('screen.work.work.extras.card.chapters_on_ao3'),
                      _extras!.chapterLabel),
                if (_extras!.fetchedAt != null)
                  Text(
                    tr(
                        'screen.work.work.extras.card.read_from_ao3_on_value1',
                        <String, String>{
                          'value1': DateFormat.yMMMd()
                              .add_Hm()
                              .format(_extras!.fetchedAt!)
                        }),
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
                    label: Text(_reading
                        ? tr('screen.work.work.extras.card.reading_ao3')
                        : tr('screen.work.work.extras.card.refresh_from_ao3')),
                  ),
                ],
              ),
              if (!canRead)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    (widget.work.ao3Id ?? '').trim().isEmpty
                        ? tr(
                            'screen.work.work.extras.card.this_fic_has_no_ao3_link')
                        : tr(
                            'screen.work.work.extras.card.set_up_ao3_in_settings_to'),
                    style: hint,
                  ),
                ),
              const Divider(height: 24),
              Semantics(
                header: true,
                child: Text(tr('screen.work.work.extras.card.my_own_facts'),
                    style: theme.textTheme.titleSmall),
              ),
              const SizedBox(height: 4),
              if (_facts.isEmpty)
                Text(
                  tr('screen.work.work.extras.card.no_facts_of_your_own_yet'),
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
                                tooltip: tr(
                                    'screen.work.work.extras.card.change_value1',
                                    <String, String>{'value1': fact.label}),
                                icon: const Icon(Icons.edit_outlined, size: 20),
                                onPressed: () => _editFact(fact: fact),
                              ),
                              IconButton(
                                tooltip: tr(
                                    'screen.work.work.edit.screen.remove_value1',
                                    <String, String>{'value1': fact.label}),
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
                label: Text(tr('screen.work.work.extras.card.add_fact')),
              ),
              const SizedBox(height: 6),
              Text(
                tr('screen.work.work.extras.card.these_facts_stay_on_this_device'),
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
              value ?? tr('screen.work.work.extras.card.not_shown'),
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
      title: Text(widget.fact == null
          ? tr('screen.work.work.extras.card.add_fact')
          : tr('screen.work.work.extras.card.change_the_fact')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('fact-label'),
            controller: _label,
            autofocus: true,
            decoration: InputDecoration(
              labelText: tr('screen.bulk.bulk.bar.name'),
              helperText: tr('screen.work.work.extras.card.for_example_mood'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('fact-value'),
            controller: _value,
            decoration: InputDecoration(
              labelText: tr('screen.bulk.bulk.bar.value'),
              helperText:
                  tr('screen.work.work.extras.card.for_example_slow_and_quiet'),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          onPressed: canSave
              ? () => Navigator.of(context).pop(
                    MyFact(_label.text.trim(), _value.text.trim()),
                  )
              : null,
          child: Text(tr('screen.work.work.extras.card.save_the_fact')),
        ),
      ],
    );
  }
}
