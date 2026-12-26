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
import '../../core/i18n/strings.dart';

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
      await _say(tr(
          'screen.settings.activity.log.screen.that_change_cannot_be_put_back'));
      return;
    }
    await ActivityLog(rootFolder: scope.rootFolder).markUndone(entry.id);
    scope.libraryRevision.value++;
    await _load();
    if (mounted) {
      await _say(tr(
          'screen.settings.activity.log.screen.the_old_values_are_back_nothing'));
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
          ? tr('screen.export.notes.export.screen.no_file_was_saved')
          : tr(
              'screen.settings.activity.log.screen.the_log_was_saved_it_holds'));
    } on Object catch (error) {
      if (mounted) {
        await _say(tr(
            'screen.settings.activity.log.screen.the_log_could_not_be_saved',
            <String, String>{'value1': describeProblem(error).message}));
      }
    }
  }

  Future<void> _clear() async {
    final AppScope scope = AppScope.of(context);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(
            tr('screen.settings.activity.log.screen.clear_the_activity_log')),
        content: Text(
          tr('screen.settings.activity.log.screen.this_removes_the_list_of_changes'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('screen.settings.activity.log.screen.keep_the_log')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('screen.bulk.bulk.bar.clear')),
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
            child: Text(tr('common.close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final Widget searchField = TextField(
      key: const ValueKey<String>('activity-search'),
      controller: _search,
      decoration: InputDecoration(
        labelText: tr('screen.settings.activity.log.screen.search_the_log'),
        prefixIcon: const Icon(Icons.search),
        isDense: true,
      ),
      onChanged: (String _) => _load(),
    );
    final Widget kindPicker = DropdownButton<ActivityKind?>(
      key: const ValueKey<String>('activity-kind'),
      value: _kind,
      isExpanded: largeText,
      hint: Text(tr('screen.downloads.storage.screen.all')),
      items: <DropdownMenuItem<ActivityKind?>>[
        DropdownMenuItem<ActivityKind?>(
          value: null,
          child: Text(
            tr('screen.downloads.storage.screen.all'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        for (final ActivityKind kind in ActivityKind.values)
          DropdownMenuItem<ActivityKind?>(
            value: kind,
            child: Text(
              kind.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (ActivityKind? value) {
        setState(() => _kind = value);
        _load();
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('screen.settings.activity.log.screen.activity_log')),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('activity-export'),
            onPressed: _entries.isEmpty ? null : _export,
            icon: const Icon(Icons.file_download_outlined),
            tooltip: tr(
                'screen.settings.activity.log.screen.save_the_log_for_bug_report'),
          ),
          IconButton(
            key: const ValueKey<String>('activity-clear'),
            onPressed: _entries.isEmpty ? null : _clear,
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: tr('screen.settings.activity.log.screen.clear_the_log'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            tr('screen.settings.activity.log.screen.every_sync_import_bulk_change_bookmark'),
          ),
          const SizedBox(height: 10),
          if (largeText) ...<Widget>[
            searchField,
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: kindPicker),
          ] else
            Row(
              children: <Widget>[
                Expanded(child: searchField),
                const SizedBox(width: 8),
                kindPicker,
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
                  ? tr(
                      'screen.settings.activity.log.screen.nothing_has_been_logged_yet')
                  : tr(
                      'screen.settings.activity.log.screen.no_entry_matches_that_search'),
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
                      ? tr('screen.settings.activity.log.screen.undone')
                      : canUndo
                          ? tr(
                              'screen.settings.activity.log.screen.can_be_undone')
                          : tr(
                              'screen.settings.activity.log.screen.cannot_be_undone'),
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
                  tr(
                      'screen.settings.activity.log.screen.value1_value2',
                      <String, String>{
                        'value1': _when.format(entry.at),
                        'value2': entry.kind.label
                      }),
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
                    label: Text(tr('screen.bulk.bulk.bar.undo')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
