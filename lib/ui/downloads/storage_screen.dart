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
        ? 'This deletes ${sizeLabel(bytes)} from this device.'
        : 'This deletes ${sizeLabel(bytes)} from this device. The $linked '
            'linked file${linked == 1 ? '' : 's'} you picked stay in your own '
            'folder; Fic Tracker only forgets them.';
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(
          'Remove ${chosen.length} file${chosen.length == 1 ? '' : 's'}?',
        ),
        content: Text(
          '$aboutFiles The works stay in your library, with their place, marks '
          'and notes. Nothing changes on AO3.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep them'),
          ),
          FilledButton(
            key: const ValueKey<String>('storage-confirm-clear'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove the files'),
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
        : ' $linked linked file${linked == 1 ? '' : 's'} stay in your own '
            'folder.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text('Removed $removed file${removed == 1 ? '' : 's'}.'
              '$kept')),
    );
    await _load();
  }

  Future<void> _clearOldCopies() async {
    final List<DownloadCheck> old = _checks
        .where((DownloadCheck check) => !check.record.isCurrent)
        .toList();
    if (old.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('There are no older copies to remove.')),
      );
      return;
    }
    final int bytes = _deletableBytes(old);
    final int linked = _linkedCount(old);
    final String aboutFiles = linked == 0
        ? 'This deletes ${sizeLabel(bytes)}.'
        : 'This deletes ${sizeLabel(bytes)}. The $linked linked '
            'file${linked == 1 ? '' : 's'} stay in your own folder; Fic Tracker '
            'only forgets them.';
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('Remove ${old.length} older copies?'),
        content: Text(
          '$aboutFiles The newest file of each work stays, and nothing changes '
          'in your library. Fic Tracker keeps older copies unless you ask it '
          'to clear them.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep them'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove the older copies'),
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
          content:
              Text('Removed $removed older cop${removed == 1 ? 'y' : 'ies'}.')),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final StorageSummary? summary = _summary;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Storage'),
        actions: <Widget>[
          if (_selected.isNotEmpty)
            IconButton(
              key: const ValueKey<String>('storage-clear'),
              tooltip: 'Remove the chosen files',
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
                              ? 'Count the files...'
                              : '${sizeLabel(summary.totalBytes)} in '
                                  '${summary.fileCount} files across '
                                  '${summary.worksWithFiles} works',
                          style: theme.textTheme.titleMedium,
                        ),
                        if (summary != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            '${summary.oldCopyCount} of them are older copies, '
                            'kept on purpose.',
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
                              label: const Text('Check again'),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey<String>('storage-old-copies'),
                              onPressed: _clearOldCopies,
                              icon: const Icon(Icons.auto_delete_outlined),
                              label: const Text('Clear older copies'),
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
                      label: const Text('All'),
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
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                        'No files here. Use Mass download to save stories.'),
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
                          '${check.record.format.label} · '
                          '${sizeLabel(check.record.sizeBytes)} · '
                          '${DateFormat.yMMMd().format(check.record.downloadedAt)}'
                          '${check.record.isCurrent ? '' : ' · older copy'}',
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
