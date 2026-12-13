/// Reread history: every time I read a story again, with the dates, my rating
/// and what I thought.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/looking/reread_store.dart';
import '../../core/models/work.dart';
import 'work_picker.dart';
import '../../core/i18n/strings.dart';

class RereadsScreen extends StatefulWidget {
  const RereadsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const RereadsScreen(),
      ),
    );
  }

  @override
  State<RereadsScreen> createState() => _RereadsScreenState();
}

class _RereadsScreenState extends State<RereadsScreen> {
  List<Reread> _rereads = const <Reread>[];
  bool _loading = true;
  late RereadStore _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = RereadStore.fromAppDatabase(AppScope.of(context).database);
    _load();
  }

  Future<void> _load() async {
    final List<Reread> rereads = await _store.all();
    if (!mounted) {
      return;
    }
    setState(() {
      _rereads = rereads;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final Work? work = await pickWork(context,
        title:
            tr('screen.looking.rereads.screen.which_fic_did_you_read_again'));
    if (work == null || work.id == null || !mounted) {
      return;
    }
    final Reread? entry = await showDialog<Reread>(
      context: context,
      builder: (BuildContext context) =>
          _RereadDialog(workId: work.id!, workTitle: work.title),
    );
    if (entry == null) {
      return;
    }
    await _store.add(entry);
    await _load();
  }

  Future<void> _edit(Reread reread) async {
    final Reread? changed = await showDialog<Reread>(
      context: context,
      builder: (BuildContext context) => _RereadDialog(
        workId: reread.workId,
        workTitle: reread.workTitle,
        existing: reread,
      ),
    );
    if (changed == null) {
      return;
    }
    await _store.update(changed);
    await _load();
  }

  Future<void> _remove(Reread reread) async {
    final int? id = reread.id;
    if (id == null) {
      return;
    }
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title:
            Text(tr('screen.looking.rereads.screen.remove_this_reread_note')),
        content: Text(
          tr('screen.looking.rereads.screen.this_removes_only_your_note_about',
              <String, String>{'value1': reread.workTitle}),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.looking.rereads.screen.remove_the_note')),
          ),
        ],
      ),
    );
    if (go != true) {
      return;
    }
    await _store.remove(id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final NumberFormat number = NumberFormat.decimalPattern();
    return Scaffold(
      appBar:
          AppBar(title: Text(tr('screen.looking.rereads.screen.my_rereads'))),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey<String>('add-reread'),
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(tr('screen.looking.rereads.screen.add_reread')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rereads.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      tr('screen.looking.rereads.screen.no_rereads_yet_read_story_again'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      itemCount: _rereads.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const SizedBox(height: 8),
                      itemBuilder: (BuildContext context, int index) {
                        final Reread reread = _rereads[index];
                        return Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            title: Text(reread.workTitle),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(_dates(reread)),
                                if (reread.rating != null)
                                  Text(
                                    tr(
                                        'screen.looking.rereads.screen.my_rating_value1_of',
                                        <String, String>{
                                          'value1': '${reread.rating}'
                                        }),
                                  ),
                                if ((reread.thoughts ?? '').trim().isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(reread.thoughts!),
                                  ),
                              ],
                            ),
                            isThreeLine: true,
                            trailing: PopupMenuButton<String>(
                              onSelected: (String value) {
                                if (value == 'edit') {
                                  _edit(reread);
                                } else {
                                  _remove(reread);
                                }
                              },
                              itemBuilder: (BuildContext context) =>
                                  <PopupMenuEntry<String>>[
                                PopupMenuItem<String>(
                                  value: 'edit',
                                  child: Text(
                                      tr('screen.looking.rereads.screen.edit')),
                                ),
                                PopupMenuItem<String>(
                                  value: 'remove',
                                  child: Text(tr(
                                      'screen.looking.rereads.screen.remove_the_note')),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
      bottomNavigationBar: _rereads.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  tr('screen.looking.rereads.screen.value1_rereads_kept_on_this_device',
                      <String,
                          String>{'value1': number.format(_rereads.length)}),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
    );
  }

  static String _dates(Reread reread) {
    final DateFormat format = DateFormat.yMMMd();
    final String start =
        reread.startedAt == null ? '' : format.format(reread.startedAt!);
    final String end =
        reread.finishedAt == null ? '' : format.format(reread.finishedAt!);
    if (start.isEmpty && end.isEmpty) {
      return tr('screen.looking.looking.back.screen.no_dates');
    }
    if (end.isEmpty) {
      return tr('screen.looking.rereads.screen.started_value1',
          <String, String>{'value1': start});
    }
    if (start.isEmpty) {
      return tr('screen.looking.rereads.screen.finished_value1',
          <String, String>{'value1': end});
    }
    return tr('screen.looking.rereads.screen.value1_to_value2',
        <String, String>{'value1': start, 'value2': end});
  }
}

class _RereadDialog extends StatefulWidget {
  const _RereadDialog({
    required this.workId,
    required this.workTitle,
    this.existing,
  });

  final int workId;
  final String workTitle;
  final Reread? existing;

  @override
  State<_RereadDialog> createState() => _RereadDialogState();
}

class _RereadDialogState extends State<_RereadDialog> {
  late final TextEditingController _thoughts;
  DateTime? _started;
  DateTime? _finished;
  int? _rating;

  @override
  void initState() {
    super.initState();
    _thoughts = TextEditingController(text: widget.existing?.thoughts ?? '');
    _started = widget.existing?.startedAt;
    _finished = widget.existing?.finishedAt;
    _rating = widget.existing?.rating;
  }

  @override
  void dispose() {
    _thoughts.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool start}) async {
    final DateTime now = DateTime.now();
    final DateTime? chosen = await showDatePicker(
      context: context,
      initialDate: (start ? _started : _finished) ?? now,
      firstDate: DateTime(1990),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (chosen == null || !mounted) {
      return;
    }
    setState(() {
      if (start) {
        _started = chosen;
      } else {
        _finished = chosen;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final DateFormat format = DateFormat.yMMMd();
    return AlertDialog(
      title: Text(widget.workTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 8,
              children: <Widget>[
                OutlinedButton(
                  onPressed: () => _pickDate(start: true),
                  child: Text(
                    _started == null
                        ? tr('screen.looking.rereads.screen.started_not_set')
                        : tr(
                            'screen.looking.rereads.screen.started_value1',
                            <String, String>{
                                'value1': format.format(_started!)
                              }),
                  ),
                ),
                OutlinedButton(
                  onPressed: () => _pickDate(start: false),
                  child: Text(
                    _finished == null
                        ? tr('screen.looking.rereads.screen.finished_not_set')
                        : tr(
                            'screen.looking.rereads.screen.finished_value1',
                            <String, String>{
                                'value1': format.format(_finished!)
                              }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(tr('screen.bulk.bulk.bar.my_rating'),
                style: Theme.of(context).textTheme.titleSmall),
            Row(
              children: <Widget>[
                for (int star = 1; star <= 5; star++)
                  IconButton(
                    tooltip: tr('screen.looking.rereads.screen.value1_of',
                        <String, String>{'value1': '$star'}),
                    onPressed: () => setState(
                      () => _rating = _rating == star ? null : star,
                    ),
                    icon: Icon(
                      (_rating ?? 0) >= star ? Icons.star : Icons.star_border,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _thoughts,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: tr('screen.looking.rereads.screen.what_thought'),
                border: const OutlineInputBorder(),
              ),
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
          key: const ValueKey<String>('save-reread'),
          onPressed: () {
            Navigator.of(context).pop(
              Reread(
                id: widget.existing?.id,
                workId: widget.workId,
                workTitle: widget.workTitle,
                startedAt: _started,
                finishedAt: _finished,
                rating: _rating,
                thoughts: _thoughts.text.trim().isEmpty
                    ? null
                    : _thoughts.text.trim(),
              ),
            );
          },
          child: Text(tr('common.save')),
        ),
      ],
    );
  }
}
