/// Import a friend's recommendation list into To Be Read.
///
/// The file is read and shown first. Only the fics I do not have are added,
/// one AO3 read at a time, with the app's usual 5 second gap. Nothing is sent
/// to AO3, nothing is deleted, and no note, rating or review from the file is
/// ever read.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/backup/backup_service.dart';
import '../../core/models/work.dart';
import '../../core/share/shelf_list.dart';
import '../../core/sync/sync_service.dart';
import '../../theme/palettes.dart';
import '../../core/i18n/strings.dart';

class ShelfImportScreen extends StatefulWidget {
  const ShelfImportScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const ShelfImportScreen(),
        ),
      );

  @override
  State<ShelfImportScreen> createState() => _ShelfImportScreenState();
}

class _ShelfImportScreenState extends State<ShelfImportScreen> {
  ShelfPreview? _preview;
  String _fileName = '';
  String? _error;
  bool _reading = false;
  bool _adding = false;
  bool _stop = false;
  int _added = 0;
  int _failed = 0;
  int _done = 0;
  int _total = 0;
  String _current = '';
  final List<String> _failures = <String>[];
  String? _report;

  Future<void> _pick() async {
    if (_reading || _adding) {
      return;
    }
    setState(() {
      _error = null;
      _preview = null;
      _report = null;
      _failures.clear();
      _added = 0;
      _failed = 0;
      _done = 0;
      _total = 0;
    });
    final AppScope scope = AppScope.of(context);
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: tr(
            'screen.share.shelf.import.screen.choose_the_recommendation_list'),
        type: FileType.any,
      );
      final String? path = picked?.path;
      if (picked == null || path == null || !mounted) {
        return;
      }
      final File file = File(path);
      if (await file.length() > 5 * 1024 * 1024) {
        setState(() => _error =
            tr('screen.share.shelf.import.screen.the_file_is_larger_than_mb'));
        return;
      }
      setState(() {
        _reading = true;
        _fileName = p.basename(path);
      });
      final String text = await file.readAsString();
      final ShelfList list = ShelfList.fromText(text, fileName: _fileName);
      if (list.problems.isNotEmpty) {
        if (!mounted) {
          return;
        }
        setState(() {
          _reading = false;
          _error = list.problems.first;
        });
        return;
      }
      final ShelfPreview preview = await previewShelf(list, scope.workDao);
      if (!mounted) {
        return;
      }
      setState(() {
        _reading = false;
        _preview = preview;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _reading = false;
        _error = tr('screen.export.import.screen.the_file_could_not_be_read',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  Future<void> _add() async {
    final ShelfPreview? preview = _preview;
    if (preview == null || preview.newOnes.isEmpty || _adding) {
      return;
    }
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(
            tr('screen.share.shelf.import.screen.add_these_fics_to_to_be')),
        content: Text(
          tr('screen.share.shelf.import.screen.value1_fics_are_added_and_marked',
              <String, String>{'value1': '${preview.newOnes.length}'}),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('shelf-add-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('screen.share.share.screen.add_them')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() {
      _adding = true;
      _stop = false;
      _error = null;
      _report = null;
      _failures.clear();
      _added = 0;
      _failed = 0;
      _done = 0;
      _total = preview.newOnes.length;
      _current = '';
    });
    try {
      final BackupInfo backup = await scope.backupService.createBackup(
          note: tr(
              'screen.share.shelf.import.screen.before_shared_shelf_import'));
      if (!backup.isVerified) {
        if (!mounted) {
          return;
        }
        setState(() {
          _adding = false;
          _error = tr(
              'screen.share.shelf.import.screen.the_backup_before_the_import_did');
        });
        return;
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _adding = false;
        _error = tr(
            'screen.share.shelf.import.screen.the_backup_before_the_import_failed',
            <String, String>{'value1': describeProblem(error).message});
      });
      return;
    }
    final SyncService? sync = scope.syncService;
    if (sync == null) {
      setState(() {
        _adding = false;
        _error = tr(
            'screen.share.shelf.import.screen.adding_from_ao3_is_not_switched');
      });
      return;
    }
    for (final ShelfEntry entry in preview.newOnes) {
      if (_stop || !mounted) {
        break;
      }
      setState(() => _current = entry.title);
      try {
        final Work? added = await sync.addByLink(entry.url);
        if (!mounted) {
          return;
        }
        if (added == null) {
          _failed++;
          _failures.add(tr(
              'screen.share.shelf.import.screen.value1_ao3_has_no_fic_at',
              <String, String>{'value1': entry.title}));
        } else {
          _added++;
        }
      } on Ao3NeedsSignIn {
        _failed++;
        _failures.add(tr(
            'screen.share.shelf.import.screen.value1_ao3_needs_you_to_sign',
            <String, String>{'value1': entry.title}));
        _stop = true;
      } on Ao3RateLimited {
        _failed++;
        _failures.add(tr(
            'screen.share.shelf.import.screen.value1_ao3_asked_the_app_to',
            <String, String>{'value1': entry.title}));
        _stop = true;
      } on Ao3NotFound {
        _failed++;
        _failures.add(tr(
            'screen.share.shelf.import.screen.value1_ao3_no_longer_shows_this',
            <String, String>{'value1': entry.title}));
      } on Object catch (error) {
        _failed++;
        _failures.add(tr(
            'screen.common.report.widgets.value1_value2', <String, String>{
          'value1': entry.title,
          'value2': describeProblem(error).message
        }));
      }
      if (!mounted) {
        return;
      }
      setState(() => _done++);
    }
    scope.libraryRevision.value++;
    if (!mounted) {
      return;
    }
    final int skipped = preview.alreadyHave.length + preview.gone.length;
    setState(() {
      _adding = false;
      _current = '';
      _report = tr(
          'screen.share.shelf.import.screen.added_value1_value2_to_to_be',
          <String, String>{
            'value1': '$_added',
            'value2': _added == 1 ? 'fic' : 'fics',
            'value3': '$skipped',
            'value4': '$_failed',
            'value5': _stop
                ? tr('screen.share.shelf.import.screen.import_stopped')
                : ''
          });
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final ShelfPreview? preview = _preview;
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.find.shelf'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          Text(
            tr('screen.share.shelf.import.screen.open_the_list_friend_sent_you'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 6),
          Text(
            tr('screen.share.shelf.import.screen.nothing_is_imported_from_anyone_notes'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.mutedText,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.icon(
                key: const ValueKey<String>('shelf-open'),
                onPressed: _reading || _adding ? null : _pick,
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: Text(_reading
                    ? tr('screen.share.shelf.import.screen.reading_the_file')
                    : tr('screen.share.shelf.import.screen.open_file')),
              ),
            ],
          ),
          if (_fileName.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
                tr('screen.share.shelf.import.screen.file_value1',
                    <String, String>{'value1': _fileName}),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText)),
          ],
          if (_reading) ...<Widget>[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  key: const ValueKey<String>('shelf-error'),
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
            ),
          ],
          if (preview != null) ...<Widget>[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(tr('screen.share.share.screen.what_the_file_holds'),
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _Line(
                            tr('screen.share.shelf.import.screen.new_fics'),
                            '${preview.newOnes.length}',
                            valueKey: 'shelf-count-new',
                          ),
                          _Line(
                            tr('screen.share.shelf.import.screen.already_in_your_library'),
                            '${preview.alreadyHave.length}',
                            valueKey: 'shelf-count-have',
                          ),
                          if (preview.gone.isNotEmpty)
                            _Line(
                              tr('screen.share.shelf.import.screen.in_your_library_but_gone_from'),
                              '${preview.gone.length}',
                              valueKey: 'shelf-count-gone',
                            ),
                          _Line(
                            tr('screen.share.shelf.import.screen.links_that_are_not_ao3_fics'),
                            '${preview.notAo3}',
                            valueKey: 'shelf-count-bad',
                          ),
                        ],
                      ),
                    ),
                    if (preview.newOnes.isNotEmpty) ...<Widget>[
                      const Divider(height: 24),
                      Text(
                        preview.newOnes.length == 1
                            ? tr('screen.share.shelf.import.screen.the_new_fic')
                            : tr(
                                'screen.share.shelf.import.screen.the_first_new_fics'),
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      for (final ShelfEntry entry in preview.newOnes.take(20))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Icon(Icons.menu_book_outlined, size: 16),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  entry.author.isEmpty
                                      ? entry.title
                                      : tr(
                                          'screen.share.shelf.import.screen.value1_by_value2',
                                          <String, String>{
                                              'value1': entry.title,
                                              'value2': entry.author
                                            }),
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (preview.newOnes.length > 20)
                        Text(
                          tr(
                              'screen.share.shelf.import.screen.and_value1_more',
                              <String, String>{
                                'value1': '${preview.newOnes.length - 20}'
                              }),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: palette.mutedText),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.icon(
                  key: const ValueKey<String>('shelf-add'),
                  onPressed: preview.newOnes.isEmpty || _adding ? null : _add,
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: Text(
                    preview.newOnes.isEmpty
                        ? tr(
                            'screen.share.shelf.import.screen.no_new_fics_to_add')
                        : tr(
                            'screen.share.shelf.import.screen.add_value1_value2_to_to_be',
                            <String, String>{
                                'value1': '${preview.newOnes.length}',
                                'value2':
                                    preview.newOnes.length == 1 ? 'fic' : 'fics'
                              }),
                  ),
                ),
                if (_adding)
                  OutlinedButton.icon(
                    key: const ValueKey<String>('shelf-stop'),
                    onPressed: () => setState(() => _stop = true),
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: Text(tr('screen.author.author.catalog.screen.stop')),
                  ),
              ],
            ),
          ],
          if (_adding) ...<Widget>[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: _total == 0 ? null : _done / _total,
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                  'screen.share.shelf.import.screen.adding_value1_of_value2_value3',
                  <String, String>{
                    'value1': '$_done',
                    'value2': '$_total',
                    'value3': _current.isEmpty
                        ? ''
                        : tr('screen.share.shelf.import.screen.value1',
                            <String, String>{'value1': _current})
                  }),
              key: const ValueKey<String>('shelf-progress'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              tr('screen.share.shelf.import.screen.ao3_asks_for_at_least_seconds'),
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
          ],
          if (_report != null) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _report!,
                        key: const ValueKey<String>('shelf-report'),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    if (_failures.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                          tr('screen.share.shelf.import.screen.could_not_be_added'),
                          style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      for (final String failure in _failures.take(50))
                        Text(
                          failure,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      if (_failures.length > 50)
                        Text(
                          tr(
                              'screen.share.shelf.import.screen.and_value1_more',
                              <String, String>{
                                'value1': '${_failures.length - 50}'
                              }),
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {required this.valueKey});

  final String label;
  final String value;
  final String valueKey;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(label)),
            Text(
              value,
              key: ValueKey<String>(valueKey),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
}
