/// What the app changed, when, and what can be put back.
///
/// The log stays on this device. A bug report leaves out fic titles, notes and
/// folder paths, because the export writes only the time, the kind and the
/// action.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/safety/activity_log.dart';

class ActivityLogScreen extends StatefulWidget {
  const ActivityLogScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const ActivityLogScreen()));

  @override
  State<ActivityLogScreen> createState() => _ActivityLogScreenState();
}

class _ActivityLogScreenState extends State<ActivityLogScreen> {
  final TextEditingController _search = TextEditingController();
  List<ActivityEntry> _entries = <ActivityEntry>[];
  ActivityKind? _kind;
  bool _loading = true;

  static final DateFormat _when = DateFormat.yMMMd().add_Hm();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final ActivityLog log = ActivityLog(rootFolder: scope.rootFolder);
    final List<ActivityEntry> found =
        await log.list(search: _search.text, kind: _kind);
    if (!mounted) {
      return;
    }
    setState(() {
      _entries = found;
      _loading = false;
    });
  }

  Future<void> _undo(ActivityEntry entry) async {
    final AppScope scope = AppScope.of(context);
    final bool ok = await ActivityUndo(scope.workDao).apply(entry);
    if (!mounted) {
      return;
    }
    if (!ok) {
      await _say('That change cannot be put back automatically.');
      return;
    }
    await ActivityLog(rootFolder: scope.rootFolder).markUndone(entry.id);
    scope.libraryRevision.value++;
    await _load();
    if (mounted) {
      await _say('The old values are back. Nothing was sent to AO3.');
    }
  }

  Future<void> _export() async {
    final AppScope scope = AppScope.of(context);
    final ActivityLog log = ActivityLog(rootFolder: scope.rootFolder);
    final List<ActivityEntry> all = await log.list();
    final List<int> bytes = utf8.encode(log.reportText(all));
    try {
      final Uri? chosen = await FilePicker.saveFile(
        fileName: 'fic-tracker-activity-log.txt',
        mimeType: 'text/plain',
        bytes: Uint8List.fromList(bytes),
      );
      if (!mounted) {
        return;
      }
      await _say(chosen == null
          ? 'No file was saved.'
          : 'The log was saved. It holds no fic titles and no notes.');
    } on Object catch (error) {
      if (mounted) {
        await _say('The log could not be saved: $error');
      }
    }
  }

  Future<void> _clear() async {
    final AppScope scope = AppScope.of(context);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Clear the activity log?'),
        content: const Text(
          'This removes the list of changes on this device. Your fics, notes '
          'and backups do not change.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep the log'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (go != true) {
      return;
    }
    await ActivityLog(rootFolder: scope.rootFolder).clear();
    await _load();
  }

  Future<void> _say(String message) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity log'),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('activity-export'),
            onPressed: _entries.isEmpty ? null : _export,
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Save the log for a bug report',
          ),
          IconButton(
            key: const ValueKey<String>('activity-clear'),
            onPressed: _entries.isEmpty ? null : _clear,
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Clear the log',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          const Text(
            'Every sync, import, bulk change, bookmark tag edit and flag is '
            'listed here, with the time. The log stays on this device. It '
            'never goes into a backup or a sync file.',
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('activity-search'),
                  controller: _search,
                  decoration: const InputDecoration(
                    labelText: 'Search the log',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (String _) => _load(),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<ActivityKind?>(
                key: const ValueKey<String>('activity-kind'),
                value: _kind,
                hint: const Text('All'),
                items: <DropdownMenuItem<ActivityKind?>>[
                  const DropdownMenuItem<ActivityKind?>(
                    value: null,
                    child: Text('All'),
                  ),
                  for (final ActivityKind kind in ActivityKind.values)
                    DropdownMenuItem<ActivityKind?>(
                      value: kind,
                      child: Text(kind.label),
                    ),
                ],
                onChanged: (ActivityKind? value) {
                  setState(() => _kind = value);
                  _load();
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_entries.isEmpty)
            Text(
              _search.text.isEmpty && _kind == null
                  ? 'Nothing has been logged yet.'
                  : 'No entry matches that search.',
              style: theme.textTheme.bodyMedium,
            )
          else
            for (final ActivityEntry entry in _entries)
              _entryCard(entry, theme),
        ],
      ),
    );
  }

  Widget _entryCard(ActivityEntry entry, ThemeData theme) {
    final bool canUndo = ActivityUndo.canUndo(entry);
    return Card(
      key: ValueKey<String>('activity-${entry.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    entry.action,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  entry.undone
                      ? 'Undone'
                      : canUndo
                          ? 'Can be undone'
                          : 'Cannot be undone',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: entry.undone || canUndo
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.error,
                  ),
                ),
              ],
            ),
            if (entry.summary.isNotEmpty) ...<Widget>[
              const SizedBox(height: 2),
              Text(entry.summary, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                Text(
                  '${_when.format(entry.at)}  •  ${entry.kind.label}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                if (canUndo)
                  TextButton.icon(
                    key: ValueKey<String>('activity-undo-${entry.id}'),
                    onPressed: () => _undo(entry),
                    icon: const Icon(Icons.undo, size: 18),
                    label: const Text('Undo'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
