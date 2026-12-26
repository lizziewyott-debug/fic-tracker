/// Remove sample or test bookmarks, undo an import batch, and find possible
/// old sample fics. Nothing here changes AO3. Every removal is previewed,
/// needs a clear confirmation, backs up the library first and goes to the
/// trash so Undo can put the fics back.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/errors/plain_problem.dart';
import '../../core/library/sample_removal.dart';
import '../../core/models/work.dart';
import '../../core/safety/activity_log.dart';

class SampleRemovalScreen extends StatefulWidget {
  const SampleRemovalScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (BuildContext context) => const SampleRemovalScreen()));

  @override
  State<SampleRemovalScreen> createState() => _SampleRemovalScreenState();
}

class _SampleRemovalScreenState extends State<SampleRemovalScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _message;
  bool _messageOk = true;
  List<RemovalPreviewItem> _sampleItems = const <RemovalPreviewItem>[];
  final Set<int> _sampleSelected = <int>{};
  List<ImportBatch> _batches = const <ImportBatch>[];
  int? _openBatch;
  List<RemovalPreviewItem> _batchItems = const <RemovalPreviewItem>[];
  final Set<int> _batchSelected = <int>{};
  List<SampleSuggestion> _suggestions = const <SampleSuggestion>[];
  final Set<int> _suggestionSelected = <int>{};
  List<int> _lastRemoved = const <int>[];

  AppScope get _scope => AppScope.of(context);

  SampleRemovalService get _service {
    final AppScope scope = _scope;
    return SampleRemovalService(
      database: scope.database.db,
      workDao: scope.workDao,
      backup: (String note) async =>
          (await scope.backupService.createBackup(note: note)).isVerified,
      activityLog: ActivityLog(rootFolder: scope.rootFolder),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) {
      return;
    }
    setState(() => _loading = true);
    try {
      final SampleRemovalService service = _service;
      final List<RemovalPreviewItem> samples = await service.previewSamples();
      final List<ImportBatch> batches = await service.listBatches();
      if (!mounted) {
        return;
      }
      setState(() {
        _sampleItems = samples;
        _sampleSelected
          ..clear()
          ..addAll(samples.map((RemovalPreviewItem i) => i.work.id!));
        _batches = batches;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _messageOk = false;
        _message = 'The sample list could not be read. '
            '${describeProblem(error).whatIsSafe} '
            '${describeProblem(error).whatToTry}';
      });
    }
  }

  void _say(String text, {bool ok = true}) {
    if (!mounted) {
      return;
    }
    setState(() {
      _message = text;
      _messageOk = ok;
    });
  }

  Future<bool> _confirm(int count, String action) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('$action $count ${count == 1 ? 'fic' : 'fics'}?'),
        content: Text(
          'Fic Tracker backs up the library first, then moves exactly these '
          '$count ${count == 1 ? 'fic' : 'fics'} to the trash. You can undo '
          'this. Nothing on AO3 changes.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('sample-remove-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Remove $count ${count == 1 ? 'fic' : 'fics'}'),
          ),
        ],
      ),
    );
    return yes == true;
  }

  Future<void> _removeSamples() async {
    if (_busy || _sampleSelected.isEmpty) {
      return;
    }
    final List<int> ids = _sampleSelected.toList();
    if (!await _confirm(ids.length, 'Remove sample')) {
      return;
    }
    await _runRemoval(
      () => _service.removeWorks(ids, confirmed: true),
      'sample bookmarks',
    );
  }

  Future<void> _removeSuggestions() async {
    if (_busy || _suggestionSelected.isEmpty) {
      return;
    }
    final List<int> ids = _suggestionSelected.toList();
    if (!await _confirm(ids.length, 'Remove chosen possible sample')) {
      return;
    }
    await _runRemoval(
      () => _service.removeSuggested(ids, confirmed: true),
      'possible sample bookmarks',
    );
    _suggestionSelected.clear();
  }

  Future<void> _removeBatch(int batchId) async {
    if (_busy || _batchSelected.isEmpty) {
      return;
    }
    final List<int> ids = _batchSelected.toList();
    if (!await _confirm(ids.length, 'Remove from this import')) {
      return;
    }
    await _runRemoval(
      () => _service.removeBatchWorks(ids, batchId, confirmed: true),
      'fics from the chosen import',
    );
    setState(() {
      _openBatch = null;
      _batchItems = const <RemovalPreviewItem>[];
      _batchSelected.clear();
    });
  }

  Future<void> _runRemoval(
    Future<RemovalResult> Function() action,
    String what,
  ) async {
    if (!mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final RemovalResult result = await action();
      if (!mounted) {
        return;
      }
      _scope.libraryRevision.value++;
      setState(() {
        _busy = false;
        _lastRemoved = result.removedIds;
      });
      _say('${result.count} ${result.count == 1 ? 'fic was' : 'fics were'} '
          'moved to the trash. Undo can put them back.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Removed ${result.count} $what.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _undo(),
          ),
        ),
      );
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      _say(
          'Nothing was removed. '
          '${describeProblem(error).whatIsSafe} '
          '${describeProblem(error).whatToTry}',
          ok: false);
    }
  }

  Future<void> _undo() async {
    if (_busy || _lastRemoved.isEmpty) {
      return;
    }
    setState(() => _busy = true);
    try {
      final int restored = await _service.restoreTrash(_lastRemoved);
      if (!mounted) {
        return;
      }
      _scope.libraryRevision.value++;
      setState(() {
        _busy = false;
        _lastRemoved = const <int>[];
      });
      _say('$restored ${restored == 1 ? 'fic was' : 'fics were'} put back.');
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      _say(
          'Undo did not finish. '
          '${describeProblem(error).whatIsSafe} '
          '${describeProblem(error).whatToTry}',
          ok: false);
    }
  }

  Future<void> _openBatchPreview(int batchId) async {
    setState(() {
      _openBatch = batchId;
      _batchItems = const <RemovalPreviewItem>[];
      _batchSelected.clear();
    });
    try {
      final List<RemovalPreviewItem> items =
          await _service.previewBatch(batchId);
      if (!mounted) {
        return;
      }
      setState(() {
        _batchItems = items;
        // A fic I changed is kept unless I tick it.
        _batchSelected.addAll(items
            .where((RemovalPreviewItem i) => !i.userChanged)
            .map((RemovalPreviewItem i) => i.work.id!));
      });
    } on Object catch (error) {
      _say(
          'The import batch could not be read. '
          '${describeProblem(error).whatIsSafe} '
          '${describeProblem(error).whatToTry}',
          ok: false);
    }
  }

  Future<void> _findSuggestions() async {
    setState(() {
      _busy = true;
      _suggestions = const <SampleSuggestion>[];
      _suggestionSelected.clear();
    });
    try {
      final List<SampleSuggestion> found =
          await _service.findPossibleSampleFics();
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _suggestions = found;
      });
      _say(found.isEmpty
          ? 'No possible old sample fics were found.'
          : 'Found ${found.length} suggestions. Nothing is ticked for you.');
    } on Object catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _say(
            'The search did not finish. '
            '${describeProblem(error).whatIsSafe} '
            '${describeProblem(error).whatToTry}',
            ok: false);
      }
    }
  }

  String _batchSource(ImportBatch batch) {
    final String source = switch (batch.source) {
      WorkSources.ao3Import => 'AO3 import',
      WorkSources.ao3Public => 'Public bookmarks (someone else)',
      WorkSources.savedPage => 'Saved pages',
      WorkSources.manual => 'Added by hand',
      WorkSources.demo => 'Demo',
      WorkSources.sample => 'Sample data',
      WorkSources.test => 'Test data',
      _ => 'Import',
    };
    return batch.label == null || batch.label!.trim().isEmpty
        ? source
        : '${batch.label} · $source';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Sample bookmarks and import undo')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: <Widget>[
                if (_message != null)
                  Card(
                    color: _messageOk
                        ? theme.colorScheme.surfaceContainerHighest
                        : theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(_message!,
                          style: TextStyle(
                              color: _messageOk
                                  ? null
                                  : theme.colorScheme.onErrorContainer)),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  'This is the only place Fic Tracker removes fics from its '
                  'library, and only for sample or test data or an import '
                  'batch you choose. It never changes or deletes anything on '
                  'AO3. Real fics, their notes, tags, shelves and reading '
                  'history stay as they are.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                if (_lastRemoved.isNotEmpty) ...<Widget>[
                  Card(
                    key: const ValueKey<String>('sample-undo-card'),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: <Widget>[
                          Text('${_lastRemoved.length} removed'),
                          OutlinedButton.icon(
                            key: const ValueKey<String>('sample-undo'),
                            onPressed: _busy ? null : _undo,
                            icon: const Icon(Icons.undo),
                            label: const Text('Undo'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Card(
                  key: const ValueKey<String>('sample-remove-card'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Remove sample bookmarks',
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text(
                          'Only fics marked as sample or test data in this '
                          'app are listed. Their sample notes, tags and '
                          'downloads go to the trash with them.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        if (_sampleItems.isEmpty)
                          const Text('No sample or test bookmarks were found.')
                        else
                          for (final RemovalPreviewItem item in _sampleItems)
                            CheckboxListTile(
                              key: ValueKey<String>(
                                  'sample-item-${item.work.id}'),
                              value: _sampleSelected.contains(item.work.id),
                              title: Text(item.work.title.isEmpty
                                  ? 'Untitled fic'
                                  : item.work.title),
                              subtitle: Text(
                                  '${item.reason} · ${item.work.authorLine}'),
                              onChanged: _busy
                                  ? null
                                  : (bool? on) => setState(() {
                                        if (on == true) {
                                          _sampleSelected.add(item.work.id!);
                                        } else {
                                          _sampleSelected.remove(item.work.id);
                                        }
                                      }),
                            ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          key: const ValueKey<String>('sample-remove-button'),
                          onPressed: _busy || _sampleSelected.isEmpty
                              ? null
                              : _removeSamples,
                          icon: const Icon(Icons.delete_sweep_outlined),
                          label:
                              Text('Remove ${_sampleSelected.length} selected'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  key: const ValueKey<String>('undo-import-card'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Undo an import',
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text(
                          'Pick an earlier import batch. Only fics that batch '
                          'added are shown. A fic you edited, tagged, rated, '
                          'put on a shelf or read since then is flagged "You '
                          'changed this" and kept unless you tick it. Fics '
                          'already in your library before the batch stay.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        if (_batches.isEmpty)
                          const Text('There are no import batches yet.')
                        else
                          for (final ImportBatch batch in _batches)
                            ListTile(
                              key: ValueKey<String>('batch-${batch.id}'),
                              leading: const Icon(Icons.history),
                              title: Text(_batchSource(batch)),
                              subtitle: Text(
                                '${DateFormat.yMMMd().add_Hm().format(batch.startedAt)} · '
                                '${batch.addedCount} ${batch.addedCount == 1 ? 'fic' : 'fics'} added',
                              ),
                              trailing: _openBatch == batch.id
                                  ? const Icon(Icons.expand_less)
                                  : const Icon(Icons.chevron_right),
                              onTap: _busy
                                  ? null
                                  : () => _openBatchPreview(batch.id),
                            ),
                        if (_openBatch != null) ...<Widget>[
                          const Divider(),
                          if (_batchItems.isEmpty)
                            const Text(
                                'This batch has no fics left in the library.')
                          else
                            for (final RemovalPreviewItem item in _batchItems)
                              CheckboxListTile(
                                key: ValueKey<String>(
                                    'batch-item-${item.work.id}'),
                                value: _batchSelected.contains(item.work.id),
                                title: Text(item.work.title.isEmpty
                                    ? 'Untitled fic'
                                    : item.work.title),
                                subtitle: Text(item.userChanged
                                    ? 'You changed this: ${item.changeReasons.join(', ')}'
                                    : item.reason),
                                onChanged: _busy
                                    ? null
                                    : (bool? on) => setState(() {
                                          if (on == true) {
                                            _batchSelected.add(item.work.id!);
                                          } else {
                                            _batchSelected.remove(item.work.id);
                                          }
                                        }),
                              ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            key: const ValueKey<String>('batch-remove-button'),
                            onPressed: _busy || _batchSelected.isEmpty
                                ? null
                                : () => _removeBatch(_openBatch!),
                            icon: const Icon(Icons.undo),
                            label: Text(
                                'Remove ${_batchSelected.length} selected from this import'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  key: const ValueKey<String>('find-sample-card'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Find possible sample fics',
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text(
                          'Looks for known sample titles, made-up author names, '
                          'sample IDs and test imports that were in the library '
                          'before sources were recorded. Suggestions show the '
                          'reason. Nothing is selected for you, and nothing is '
                          'removed until you tick fics and confirm.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          key: const ValueKey<String>('find-samples-button'),
                          onPressed: _busy ? null : _findSuggestions,
                          icon: const Icon(Icons.search),
                          label: const Text('Find possible sample fics'),
                        ),
                        if (_suggestions.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 8),
                          for (final SampleSuggestion suggestion
                              in _suggestions)
                            CheckboxListTile(
                              key: ValueKey<String>(
                                  'suggestion-item-${suggestion.work.id}'),
                              value: _suggestionSelected
                                  .contains(suggestion.work.id),
                              title: Text(suggestion.work.title.isEmpty
                                  ? 'Untitled fic'
                                  : suggestion.work.title),
                              subtitle: Text(suggestion.reasons.join(' · ')),
                              onChanged: _busy
                                  ? null
                                  : (bool? on) => setState(() {
                                        if (on == true) {
                                          _suggestionSelected
                                              .add(suggestion.work.id!);
                                        } else {
                                          _suggestionSelected
                                              .remove(suggestion.work.id);
                                        }
                                      }),
                            ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            key: const ValueKey<String>(
                                'suggestion-remove-button'),
                            onPressed: _busy || _suggestionSelected.isEmpty
                                ? null
                                : _removeSuggestions,
                            icon: const Icon(Icons.delete_outline),
                            label: Text(
                                'Remove ${_suggestionSelected.length} chosen'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
