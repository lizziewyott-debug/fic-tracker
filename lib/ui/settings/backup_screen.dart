/// Backups: make one, check one, restore one.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/backup/backup_service.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  List<BackupInfo> _backups = <BackupInfo>[];
  bool _loading = true;
  bool _busy = false;
  String? _status;
  final Map<String, BackupInfo> _checked = <String, BackupInfo>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() => _loading = true);
    final List<BackupInfo> found = await scope.backupService.listBackups();
    if (!mounted) {
      return;
    }
    setState(() {
      _backups = found;
      _loading = false;
    });
  }

  Future<void> _backUpNow() async {
    if (_busy) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final BackupInfo info = await scope.backupService
          .createBackup(note: 'Backup from Backups screen');
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = info.isVerified
            ? 'Backup made and checked: ${info.fileName}'
            : 'Backup made, but the check failed: ${info.note ?? 'unknown reason'}';
      });
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = 'The backup failed: $error';
      });
    }
  }

  Future<void> _check(BackupInfo info) async {
    final AppScope scope = AppScope.of(context);
    setState(() => _busy = true);
    final BackupInfo result = await scope.backupService.verify(info.path);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _checked[info.path] = result;
    });
  }

  Future<void> _restore(BackupInfo info) async {
    final AppScope scope = AppScope.of(context);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(
          'The library will be replaced with the one in:\n\n${info.fileName}\n\n'
          'Your current library is saved as a new backup first, so nothing is lost. '
          'Nothing is sent to AO3.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }

    setState(() {
      _busy = true;
      _status = 'Restoring...';
    });
    try {
      await scope.backupService.restore(info.path);
      scope.libraryRevision.value++;
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      // The message belongs to the screen below, so it is taken before the pop.
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Library restored from ${info.fileName}.'),
        ),
      );
    } on BackupException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = null;
      });
      await _showMessage(error.message);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = null;
      });
      await _showMessage('The backup could not be restored: $error');
    }
  }

  Future<void> _showMessage(String message) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Restore'),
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

  static String _size(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Backups'),
        actions: <Widget>[
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'Read the backup list again',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: <Widget>[
          Text(
            'A backup holds your whole library and your settings. Fic Tracker '
            'checks each backup by opening it again, so you know it can be '
            'restored.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.icon(
                key: const ValueKey<String>('backup-now-list'),
                onPressed: _busy ? null : _backUpNow,
                icon: const Icon(Icons.save_alt),
                label: const Text('Back up now'),
              ),
            ],
          ),
          if (_status != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(_status!, style: theme.textTheme.bodySmall),
          ],
          const Divider(height: 28),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_backups.isEmpty)
            Text(
              'No backups yet. Press "Back up now" to make the first one.',
              style: theme.textTheme.bodyMedium,
            )
          else
            ..._backups.map((BackupInfo info) => _backupCard(info, theme)),
        ],
      ),
    );
  }

  Widget _backupCard(BackupInfo info, ThemeData theme) {
    final BackupInfo? checked = _checked[info.path];
    final bool? ok = checked?.isVerified;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  ok == null
                      ? Icons.insert_drive_file_outlined
                      : ok
                          ? Icons.verified_outlined
                          : Icons.error_outline,
                  size: 20,
                  color: ok == false ? theme.colorScheme.error : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    info.fileName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${DateFormat.yMMMd().add_Hm().format(info.createdAt)}  •  '
              '${_size(info.sizeBytes)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (checked != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                checked.isVerified
                    ? 'Checked: OK${checked.workCount > 0 ? ' (${checked.workCount} works)' : ''}'
                    : 'Check failed: ${checked.note ?? 'unknown reason'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: checked.isVerified ? null : theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: <Widget>[
                TextButton.icon(
                  onPressed: _busy ? null : () => _check(info),
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('Check'),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : () => _restore(info),
                  icon: const Icon(Icons.restore, size: 18),
                  label: const Text('Restore'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
