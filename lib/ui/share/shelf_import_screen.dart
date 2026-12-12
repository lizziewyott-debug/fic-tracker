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
        dialogTitle: 'Choose the recommendation list',
        type: FileType.any,
      );
      final String? path = picked?.path;
      if (picked == null || path == null || !mounted) {
        return;
      }
      final File file = File(path);
      if (await file.length() > 5 * 1024 * 1024) {
        setState(() => _error =
            'The file is larger than 5 MB. Ask your friend for a smaller '
                'list.');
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
        _error = 'The file could not be read: $error';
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
        title: const Text('Add these fics to To Be Read?'),
        content: Text(
          '${preview.newOnes.length} fics are added and marked To Be Read. '
          'The app reads each fic on AO3 first, one at a time, at least 5 '
          'seconds apart, so this takes a while.\n\n'
          'A backup is made first. Fics you already have are left alone. '
          'Nothing on AO3 changes, and no notes or ratings are imported.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('shelf-add-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Add them'),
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
      final BackupInfo backup = await scope.backupService
          .createBackup(note: 'Before a shared shelf import');
      if (!backup.isVerified) {
        if (!mounted) {
          return;
        }
        setState(() {
          _adding = false;
          _error = 'The backup before the import did not pass its check, so '
              'nothing was added.';
        });
        return;
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _adding = false;
        _error = 'The backup before the import failed, so nothing was added: '
            '$error';
      });
      return;
    }
    final SyncService? sync = scope.syncService;
    if (sync == null) {
      setState(() {
        _adding = false;
        _error = 'Adding from AO3 is not switched on in this build.';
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
          _failures.add('${entry.title}: AO3 has no fic at this link.');
        } else {
          _added++;
        }
      } on Ao3NeedsSignIn {
        _failed++;
        _failures.add(
            '${entry.title}: AO3 needs you to sign in again. Import the rest '
            'another time.');
        _stop = true;
      } on Ao3RateLimited {
        _failed++;
        _failures.add('${entry.title}: AO3 asked the app to wait. Try the '
            'rest another time.');
        _stop = true;
      } on Ao3NotFound {
        _failed++;
        _failures.add('${entry.title}: AO3 no longer shows this fic.');
      } on Object catch (error) {
        _failed++;
        _failures.add('${entry.title}: $error');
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
      _report = 'Added $_added ${_added == 1 ? 'fic' : 'fics'} to To Be Read. '
          'Skipped $skipped you already have. $_failed could not be added.'
          '${_stop ? ' Import stopped.' : ''}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final ShelfPreview? preview = _preview;
    return Scaffold(
      appBar: AppBar(title: const Text('Import a shared shelf')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          Text(
            'Open the list a friend sent you. The app shows it first. Then it '
            'adds only the fics you do not have to To Be Read.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Nothing is imported from anyone\'s notes or ratings. Your '
            'library is never deleted or changed on AO3.',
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
                label: Text(_reading ? 'Reading the file...' : 'Open a file'),
              ),
            ],
          ),
          if (_fileName.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text('File: $_fileName',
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
                    Text('What the file holds',
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _Line(
                            'New fics',
                            '${preview.newOnes.length}',
                            valueKey: 'shelf-count-new',
                          ),
                          _Line(
                            'Already in your library',
                            '${preview.alreadyHave.length}',
                            valueKey: 'shelf-count-have',
                          ),
                          if (preview.gone.isNotEmpty)
                            _Line(
                              'In your library but gone from AO3',
                              '${preview.gone.length}',
                              valueKey: 'shelf-count-gone',
                            ),
                          _Line(
                            'Links that are not AO3 fics',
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
                            ? 'The new fic'
                            : 'The first new fics',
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
                                      : '${entry.title} by ${entry.author}',
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (preview.newOnes.length > 20)
                        Text(
                          'and ${preview.newOnes.length - 20} more.',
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
                        ? 'No new fics to add'
                        : 'Add ${preview.newOnes.length} '
                            '${preview.newOnes.length == 1 ? 'fic' : 'fics'} '
                            'to To Be Read',
                  ),
                ),
                if (_adding)
                  OutlinedButton.icon(
                    key: const ValueKey<String>('shelf-stop'),
                    onPressed: () => setState(() => _stop = true),
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: const Text('Stop'),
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
              'Adding $_done of $_total${_current.isEmpty ? '' : ': $_current'}',
              key: const ValueKey<String>('shelf-progress'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              'AO3 asks for at least 5 seconds between reads, so this takes a '
              'while. Stop keeps every fic already added.',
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
                      Text('Could not be added',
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
                          'and ${_failures.length - 50} more.',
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
