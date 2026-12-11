/// What Fic Tracker keeps on this device, and the one action that erases it.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/backup/backup_service.dart';
import '../../core/safety/wipe.dart';
import '../../theme/palettes.dart';

class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const PrivacyScreen()));

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  int _dbBytes = 0;
  int _downloadBytes = 0;
  int _backupCount = 0;
  int _works = 0;
  bool _busy = false;
  String? _note;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measure();
  }

  Future<void> _measure() async {
    final AppScope scope = AppScope.of(context);
    try {
      final File db = File(scope.database.filePath);
      final List<BackupInfo> backups = await scope.backupService.listBackups();
      final Directory downloads =
          Directory(p.join(p.dirname(scope.database.filePath), 'downloads'));
      int downloadBytes = 0;
      if (downloads.existsSync()) {
        for (final FileSystemEntity entity
            in downloads.listSync(recursive: true)) {
          if (entity is File) {
            downloadBytes += entity.lengthSync();
          }
        }
      }
      final int works =
          (await scope.database.db.rawQuery('SELECT COUNT(*) AS n FROM works'))
                  .first['n'] as int? ??
              0;
      if (!mounted) {
        return;
      }
      setState(() {
        _dbBytes = db.existsSync() ? db.lengthSync() : 0;
        _downloadBytes = downloadBytes;
        _backupCount = backups.length;
        _works = works;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() => _note = 'The sizes could not be read: $error');
      }
    }
  }

  String _size(int bytes) {
    if (bytes < 1024) {
      return '$bytes bytes';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _wipe() async {
    final AppScope scope = AppScope.of(context);
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Erase everything on this device?'),
        content: const Text(
          'This removes your library, your downloads and your sync files from '
          'this device. It makes one backup first and keeps it.\n\n'
          'Your AO3 bookmarks are NOT touched. Nothing is deleted on AO3.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep my data'),
          ),
          FilledButton(
            key: const ValueKey<String>('wipe-confirm-1'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) {
      return;
    }
    final TextEditingController typed = TextEditingController();
    final bool? again = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Type ERASE to be sure'),
        content: TextField(
          key: const ValueKey<String>('wipe-typed'),
          controller: typed,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'ERASE'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('wipe-confirm-2'),
            onPressed: () =>
                Navigator.of(context).pop(typed.text.trim() == 'ERASE'),
            child: const Text('Erase this device'),
          ),
        ],
      ),
    );
    if (again != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final WipeResult result = await WipeService(
        database: scope.database,
        backups: scope.backupService,
        rootFolder: scope.rootFolder,
      ).wipe();
      scope.libraryRevision.value++;
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _note = 'Done. ${result.removedFiles} file(s) removed. '
            'The backup is kept at ${result.backupPath}. '
            'Close and open the app once to start clean.';
      });
      await _measure();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _note = 'The erase did not finish: $error. Nothing on AO3 changed.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppScope scope = AppScope.of(context);
    final AppPalette palette = scope.themes.paletteFor(theme.brightness);
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text('Kept on this device',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _Row('Works in your library', '$_works'),
          _Row('Library file', _size(_dbBytes)),
          _Row('Downloaded stories', _size(_downloadBytes)),
          _Row('Backups', '$_backupCount'),
          _Row('App version', scope.appVersion),
          const SizedBox(height: 16),
          Text('What leaves this device',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'AO3 requests, when you sync or save a bookmark tag edit you '
            'confirmed. The sync file, only if you choose to export one.',
          ),
          const SizedBox(height: 12),
          Text('What never leaves this device',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'Your AO3 password is never stored. There are no ads, no analytics '
            'and no hidden sending. Fic Tracker never posts kudos or comments, '
            'and never deletes a bookmark.',
          ),
          const SizedBox(height: 20),
          Text('Erase everything on this device',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'Removes the library, the downloads and the sync files from this '
            'device. It makes one backup first and keeps it. Your AO3 '
            'bookmarks are not touched.',
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              OutlinedButton.icon(
                key: const ValueKey<String>('wipe-start'),
                onPressed: _busy ? null : _wipe,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.delete_forever_outlined, size: 18),
                label: Text(_busy ? 'Working…' : 'Erase this device'),
              ),
            ],
          ),
          if (_note != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_note!, key: const ValueKey<String>('privacy-note')),
          ],
          const SizedBox(height: 20),
          Text(
            'Fic Tracker is unofficial and not affiliated with AO3.',
            style:
                theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(label)),
            Text(value,
                key: ValueKey<String>('privacy-$label'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      );
}
