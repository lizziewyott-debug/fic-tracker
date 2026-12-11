/// Import an old tracker spreadsheet: see what each row would do, tick rows,
/// then import.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/import/spreadsheet_import.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';

class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
            builder: (BuildContext _) => const ImportScreen()),
      );

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  bool _busy = false;
  String? _error;
  String? _file;
  ImportPreview? _preview;
  Set<int> _chosen = <int>{};
  ImportOutcome? _outcome;

  Future<void> _pick() async {
    setState(() {
      _error = null;
      _outcome = null;
    });
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: 'Choose your spreadsheet',
        type: FileType.custom,
        allowedExtensions: <String>['xlsx'],
      );
      final String? path = picked?.path;
      if (picked == null || path == null || !mounted) {
        return;
      }
      setState(() => _busy = true);
      final AppScope scope = AppScope.of(context);
      final List<Work> existing = await scope.workDao.all();
      final ImportPreview preview = await SpreadsheetImporter(
        dao: scope.workDao,
      ).preview(await File(path).readAsBytes(), existing);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _file = path.split(RegExp(r'[/\\]')).last;
        _preview = preview;
        _chosen = <int>{
          for (final ImportCandidate row in preview.rows)
            if (row.canImport) row.line,
        };
        if (preview.rows.isEmpty) {
          _error =
              'No table was found. The first row must have a Title column.';
        }
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = 'The file could not be read: $error';
      });
    }
  }

  Future<void> _import() async {
    final ImportPreview? preview = _preview;
    if (preview == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Import these rows?'),
        content: Text(
          'A backup is made first. Then ${_chosen.length} rows are written. '
          'My notes are added to, never replaced. Nothing is sent to AO3.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await scope.backupService
          .createBackup(note: 'Before a spreadsheet import');
      final List<Work> existing = await scope.workDao.all();
      final ImportOutcome outcome = await SpreadsheetImporter(
        dao: scope.workDao,
      ).apply(preview, existing, chosenLines: _chosen);
      if (!mounted) {
        return;
      }
      scope.libraryRevision.value++;
      setState(() {
        _busy = false;
        _outcome = outcome;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = 'The import stopped: $error. The backup is there.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final ImportPreview? preview = _preview;
    return Scaffold(
      appBar: AppBar(title: const Text('Import a spreadsheet')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            'Choose an .xlsx file from your old tracker. You see every row '
            'before anything is written.',
            style:
                theme.textTheme.bodyMedium?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _pick,
            icon: const Icon(Icons.folder_open),
            label:
                Text(_file == null ? 'Choose a file' : 'Choose another file'),
          ),
          if (_file != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(_file!, style: theme.textTheme.bodySmall),
          ],
          if (_busy) ...<Widget>[
            const SizedBox(height: 12),
            const LinearProgressIndicator(semanticsLabel: 'Working'),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_error!,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.error)),
          ],
          if (_outcome != null) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              color: palette.surface,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${_outcome!.created} new works, ${_outcome!.updated} works '
                  'updated, ${_outcome!.problems.length} problems.',
                ),
              ),
            ),
          ],
          if (preview != null && preview.rows.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            Text(
              '${preview.createCount} new, ${preview.updateCount} to update, '
              '${preview.skipCount} skipped',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Columns found: ${preview.headers.keys.join(', ')}',
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
            const SizedBox(height: 8),
            for (final ImportCandidate row in preview.rows)
              CheckboxListTile(
                key: ValueKey<String>('import-row-${row.line}'),
                value: _chosen.contains(row.line),
                onChanged: row.canImport && _outcome == null
                    ? (bool? value) {
                        setState(() {
                          if (value ?? false) {
                            _chosen.add(row.line);
                          } else {
                            _chosen.remove(row.line);
                          }
                        });
                      }
                    : null,
                title: Text(row.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  row.problem ??
                      '${row.action == ImportAction.create ? 'New work' : 'Update'}'
                          '${row.author == null ? '' : ' · ${row.author}'}',
                ),
                secondary: Tooltip(
                  message: row.action == ImportAction.skip
                      ? 'Skipped'
                      : row.action == ImportAction.create
                          ? 'New'
                          : 'Update',
                  child: Icon(
                    row.action == ImportAction.skip
                        ? Icons.remove_circle_outline
                        : row.action == ImportAction.create
                            ? Icons.add_circle_outline
                            : Icons.sync,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed:
                  _busy || _chosen.isEmpty || _outcome != null ? null : _import,
              child: Text('Import ${_chosen.length} rows'),
            ),
          ],
        ],
      ),
    );
  }
}
