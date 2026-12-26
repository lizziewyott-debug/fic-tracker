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
import '../../core/i18n/strings.dart';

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
        dialogTitle: tr('screen.export.import.screen.choose_your_spreadsheet'),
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
              tr('screen.export.import.screen.no_table_was_found_the_first');
        }
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = tr('screen.export.import.screen.the_file_could_not_be_read',
            <String, String>{'value1': describeProblem(error).message});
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
        title: Text(tr('screen.export.import.screen.import_these_rows')),
        content: Text(
          tr('screen.export.import.screen.backup_is_made_first_then_value1',
              <String, String>{'value1': '${_chosen.length}'}),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('help.import.topic')),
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
      await scope.backupService.createBackup(
          note: tr('screen.export.import.screen.before_spreadsheet_import'));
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
        _error = tr(
            'screen.export.import.screen.the_import_stopped_value1_the_backup',
            <String, String>{'value1': describeProblem(error).message});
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
      appBar: AppBar(
          title: Text(tr('screen.export.data.file.screen.import_spreadsheet'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            tr('screen.export.import.screen.choose_an_xlsx_file_from_your'),
            style:
                theme.textTheme.bodyMedium?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _pick,
            icon: const Icon(Icons.folder_open),
            label: Text(_file == null
                ? tr('screen.export.import.screen.choose_file')
                : tr('screen.export.import.screen.choose_another_file')),
          ),
          if (_file != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(_file!, style: theme.textTheme.bodySmall),
          ],
          if (_busy) ...<Widget>[
            const SizedBox(height: 12),
            LinearProgressIndicator(
                semanticsLabel: tr('screen.export.import.screen.working')),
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
                  tr(
                      'screen.export.import.screen.value1_new_fics_value2_fics_updated',
                      <String, String>{
                        'value1': '${_outcome!.created}',
                        'value2': '${_outcome!.updated}',
                        'value3': '${_outcome!.problems.length}'
                      }),
                ),
              ),
            ),
          ],
          if (preview != null && preview.rows.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            Text(
              tr(
                  'screen.export.import.screen.value1_new_value2_to_update_value3',
                  <String, String>{
                    'value1': '${preview.createCount}',
                    'value2': '${preview.updateCount}',
                    'value3': '${preview.skipCount}'
                  }),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              tr('screen.export.import.screen.columns_found_value1',
                  <String, String>{'value1': preview.headers.keys.join(', ')}),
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
                      tr(
                          'screen.export.import.screen.value1_value2',
                          <String, String>{
                            'value1': row.action == ImportAction.create
                                ? tr('screen.export.import.screen.new_fic')
                                : tr('screen.export.import.screen.update'),
                            'value2': row.author == null
                                ? ''
                                : tr('screen.export.import.screen.value1',
                                    <String, String>{'value1': '${row.author}'})
                          }),
                ),
                secondary: Tooltip(
                  message: row.action == ImportAction.skip
                      ? tr('screen.export.import.screen.skipped')
                      : row.action == ImportAction.create
                          ? tr('screen.export.import.screen.new')
                          : tr('screen.export.import.screen.update'),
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
              child: Text(tr('screen.export.import.screen.import_value1_rows',
                  <String, String>{'value1': '${_chosen.length}'})),
            ),
          ],
        ],
      ),
    );
  }
}
