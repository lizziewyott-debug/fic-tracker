/// What Fic Tracker keeps on this device, and the one action that erases it.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/backup/backup_service.dart';
import '../../core/safety/wipe.dart';
import '../../theme/palettes.dart';
import '../../core/i18n/strings.dart';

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
        setState(() => _note = tr(
            'screen.settings.privacy.screen.the_sizes_could_not_be_read',
            <String, String>{'value1': describeProblem(error).message}));
      }
    }
  }

  String _size(int bytes) {
    if (bytes < 1024) {
      return tr('screen.export.export.screen.value1_bytes',
          <String, String>{'value1': '$bytes'});
    }
    if (bytes < 1024 * 1024) {
      return tr('screen.sync.sync.devices.screen.value1_kb',
          <String, String>{'value1': (bytes / 1024).toStringAsFixed(1)});
    }
    return tr('screen.export.export.screen.value1_mb',
        <String, String>{'value1': (bytes / (1024 * 1024)).toStringAsFixed(1)});
  }

  Future<void> _wipe() async {
    final AppScope scope = AppScope.of(context);
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr(
            'screen.settings.privacy.screen.erase_everything_on_this_device')),
        content: Text(
          tr('screen.settings.privacy.screen.this_removes_your_library_your_downloads'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.settings.privacy.screen.keep_my_data')),
          ),
          FilledButton(
            key: const ValueKey<String>('wipe-confirm-1'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.settings.privacy.screen.continue')),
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
        title: Text(tr('screen.settings.privacy.screen.type_erase_to_be_sure')),
        content: TextField(
          key: const ValueKey<String>('wipe-typed'),
          controller: typed,
          autofocus: true,
          decoration: InputDecoration(
              hintText: tr('screen.settings.privacy.screen.erase')),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('wipe-confirm-2'),
            onPressed: () =>
                Navigator.of(context).pop(typed.text.trim() == 'ERASE'),
            child: Text(tr('screen.settings.privacy.screen.erase_this_device')),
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
        _note = tr(
            'screen.settings.privacy.screen.done_value1_file_removed_the_backup',
            <String, String>{
              'value1': '${result.removedFiles}',
              'value2': result.backupPath
            });
      });
      await _measure();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _note = tr(
            'screen.settings.privacy.screen.the_erase_did_not_finish_value1',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppScope scope = AppScope.of(context);
    final AppPalette palette = scope.themes.paletteFor(theme.brightness);
    return Scaffold(
      appBar: AppBar(title: Text(tr('help.privacy.topic'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(tr('screen.settings.privacy.screen.kept_on_this_device'),
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _Row(tr('screen.settings.privacy.screen.fics_in_your_library'),
              '$_works'),
          _Row(tr('screen.settings.privacy.screen.library_file'),
              _size(_dbBytes)),
          _Row(tr('screen.settings.privacy.screen.downloaded_stories'),
              _size(_downloadBytes)),
          _Row(tr('help.backups.topic'), '$_backupCount'),
          _Row(tr('screen.settings.backup.screen.app_version'),
              scope.appVersion),
          const SizedBox(height: 16),
          Text(tr('screen.settings.privacy.screen.what_leaves_this_device'),
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            tr('screen.settings.privacy.screen.ao3_requests_when_you_sync_or'),
          ),
          const SizedBox(height: 12),
          Text(tr('screen.settings.privacy.screen.what_never_leaves_this_device'),
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            tr('screen.settings.privacy.screen.your_ao3_password_is_never_stored'),
          ),
          const SizedBox(height: 20),
          Text(tr('screen.settings.privacy.screen.erase_everything_on_this_device_20'),
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            tr('screen.settings.privacy.screen.removes_the_library_the_downloads_and'),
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
                label: Text(_busy
                    ? tr('screen.bulk.bulk.bar.working')
                    : tr('screen.settings.privacy.screen.erase_this_device')),
              ),
            ],
          ),
          if (_note != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_note!, key: const ValueKey<String>('privacy-note')),
          ],
          const SizedBox(height: 20),
          Text(
            tr('screen.settings.privacy.screen.fic_tracker_is_unofficial_and_not'),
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
