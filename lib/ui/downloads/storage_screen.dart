/// My saved files: what they are, how much space they use, and clearing them.
///
/// The app itself never removes a file. Only this screen can, and only after I
/// tick the files I no longer want and confirm.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/downloads/download_models.dart';
import '../common/status_chip.dart';
import '../../core/i18n/strings.dart';

class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  List<DownloadCheck> _checks = const <DownloadCheck>[];
  final Set<int> _selected = <int>{};
  StorageSummary? _summary;
  bool _loading = true;
  FileState? _filter;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _checks.isEmpty) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    setState(() => _loading = true);
    final List<DownloadCheck> checks = await scope.downloads.checkFiles();
    final StorageSummary summary = await scope.downloads.storage();
    if (!mounted) {
      return;
    }
    setState(() {
      _checks = checks;
      _summary = summary;
      _loading = false;
      _selected.removeWhere((int id) =>
          !checks.any((DownloadCheck check) => check.record.id == id));
    });
  }

  List<DownloadCheck> get _shown => _filter == null
      ? _checks
      : _checks.where((DownloadCheck c) => c.state == _filter).toList();

  /// Bytes that removing these rows really frees: a linked file stays.
  int _deletableBytes(List<DownloadCheck> checks) => checks
      .where((DownloadCheck check) => !check.record.isLinkedFromMyFolder)
      .fold<int>(
          0, (int sum, DownloadCheck check) => sum + check.record.sizeBytes);

  int _linkedCount(List<DownloadCheck> checks) => checks
      .where((DownloadCheck check) => check.record.isLinkedFromMyFolder)
      .length;

  Future<void> _clearSelected() async {
    final List<DownloadCheck> chosen = _checks
        .where((DownloadCheck check) =>
            check.record.id != null && _selected.contains(check.record.id))
        .toList();
    if (chosen.isEmpty) {
      return;
    }
    final int bytes = _deletableBytes(chosen);
    final int linked = _linkedCount(chosen);
    final String aboutFiles = linked == 0
        ? tr(
            'screen.downloads.storage.screen.this_deletes_value1_from_this_device',
            <String, String>{
                'value1': sizeLabel(bytes)
              })
        : tr(
            'screen.downloads.storage.screen.this_deletes_value1_from_this_device_3',
            <String, String>{
                'value1': sizeLabel(bytes),
                'value2': '$linked',
                'value3': linked == 1 ? '' : 's'
              });
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(
          tr(
              'screen.downloads.storage.screen.remove_value1_file_value2',
              <String, String>{
                'value1': '${chosen.length}',
                'value2': chosen.length == 1 ? '' : 's'
              }),
        ),
        content: Text(
          tr('screen.downloads.storage.screen.value1_the_fics_stay_in_your',
              <String, String>{'value1': aboutFiles}),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.work.content.notes.card.keep_them')),
          ),
          FilledButton(
            key: const ValueKey<String>('storage-confirm-clear'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.downloads.storage.screen.remove_the_files')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final int removed = await scope.downloads
        .clearFiles(chosen.map((DownloadCheck check) => check.record).toList());
    if (!mounted) {
      return;
    }
    setState(() => _selected.clear());
    final String kept = linked == 0
        ? ''
        : tr(
            'screen.downloads.storage.screen.value1_linked_file_value2_stay_in',
            <String, String>{
                'value1': '$linked',
                'value2': linked == 1 ? '' : 's'
              });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(tr(
              'screen.downloads.storage.screen.removed_value1_file_value2_value3',
              <String, String>{
            'value1': '$removed',
            'value2': removed == 1 ? '' : 's',
            'value3': kept
          }))),
    );
    await _load();
  }

  Future<void> _clearOldCopies() async {
    final List<DownloadCheck> old = _checks
        .where((DownloadCheck check) => !check.record.isCurrent)
        .toList();
    if (old.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(tr(
                'screen.downloads.storage.screen.there_are_no_older_copies_to'))),
      );
      return;
    }
    final int bytes = _deletableBytes(old);
    final int linked = _linkedCount(old);
    final String aboutFiles = linked == 0
        ? tr('screen.downloads.storage.screen.this_deletes_value1',
            <String, String>{'value1': sizeLabel(bytes)})
        : tr(
            'screen.downloads.storage.screen.this_deletes_value1_the_value2_linked',
            <String, String>{
                'value1': sizeLabel(bytes),
                'value2': '$linked',
                'value3': linked == 1 ? '' : 's'
              });
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr(
            'screen.downloads.storage.screen.remove_value1_older_copies',
            <String, String>{'value1': '${old.length}'})),
        content: Text(
          tr('screen.downloads.storage.screen.value1_the_newest_file_of_each',
              <String, String>{'value1': aboutFiles}),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.work.content.notes.card.keep_them')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
                tr('screen.downloads.storage.screen.remove_the_older_copies')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final int removed = await scope.downloads
        .clearFiles(old.map((DownloadCheck check) => check.record).toList());
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(tr(
              'screen.downloads.storage.screen.removed_value1_older_cop_value2',
              <String, String>{
            'value1': '$removed',
            'value2': removed == 1 ? 'y' : 'ies'
          }))),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final StorageSummary? summary = _summary;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('screen.downloads.storage.screen.storage')),
        actions: <Widget>[
          if (_selected.isNotEmpty)
            IconButton(
              key: const ValueKey<String>('storage-clear'),
              tooltip:
                  tr('screen.downloads.storage.screen.remove_the_chosen_files'),
              onPressed: _clearSelected,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: <Widget>[
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          summary == null
                              ? tr(
                                  'screen.downloads.storage.screen.count_the_files')
                              : tr(
                                  'screen.downloads.storage.screen.value1_in_value2_files_across_value3',
                                  <String, String>{
                                      'value1': sizeLabel(summary.totalBytes),
                                      'value2': '${summary.fileCount}',
                                      'value3': '${summary.worksWithFiles}'
                                    }),
                          style: theme.textTheme.titleMedium,
                        ),
                        if (summary != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            tr(
                                'screen.downloads.storage.screen.value1_of_them_are_older_copies',
                                <String, String>{
                                  'value1': '${summary.oldCopyCount}'
                                }),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            OutlinedButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh),
                              label: Text(tr(
                                  'screen.downloads.storage.screen.check_again')),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey<String>('storage-old-copies'),
                              onPressed: _clearOldCopies,
                              icon: const Icon(Icons.auto_delete_outlined),
                              label: Text(tr(
                                  'screen.downloads.storage.screen.clear_older_copies')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      label: Text(tr('screen.downloads.storage.screen.all')),
                      selected: _filter == null,
                      onSelected: (bool _) => setState(() => _filter = null),
                    ),
                    for (final FileState state in <FileState>[
                      FileState.current,
                      FileState.outdated,
                      FileState.missing,
                    ])
                      ChoiceChip(
                        label: Text(state.label),
                        selected: _filter == state,
                        onSelected: (bool _) => setState(() => _filter = state),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(tr(
                        'screen.downloads.storage.screen.no_files_here_use_mass_download')),
                  ),
                for (final DownloadCheck check in _shown)
                  CheckboxListTile(
                    value: check.record.id != null &&
                        _selected.contains(check.record.id),
                    onChanged: (bool? value) {
                      final int? id = check.record.id;
                      if (id == null) {
                        return;
                      }
                      setState(() {
                        if (value == true) {
                          _selected.add(id);
                        } else {
                          _selected.remove(id);
                        }
                      });
                    },
                    title: Text(
                      check.workTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr(
                              'screen.downloads.storage.screen.value1_value2_value3_value4',
                              <String, String>{
                                'value1': check.record.format.label,
                                'value2': sizeLabel(check.record.sizeBytes),
                                'value3': DateFormat.yMMMd()
                                    .format(check.record.downloadedAt),
                                'value4': check.record.isCurrent
                                    ? ''
                                    : tr(
                                        'screen.downloads.storage.screen.older_copy')
                              }),
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          check.record.filePath,
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        StatusChip(
                          label: check.state.label,
                          color: switch (check.state) {
                            FileState.missing => theme.colorScheme.error,
                            FileState.outdated => theme.colorScheme.tertiary,
                            _ => theme.colorScheme.primary,
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
