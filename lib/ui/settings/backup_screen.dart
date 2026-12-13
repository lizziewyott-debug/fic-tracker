/// Backups: make one, choose where copies go, lock them, check one, restore one.
///
/// This screen keeps the difference plain: a backup restores one device, while
/// a .ficsync file merges two. Nothing here reads a place unless I choose a
/// file to restore.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/backup/backup_crypto.dart';
import '../../core/backup/backup_locations.dart';
import '../../core/backup/backup_service.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  List<BackupInfo> _backups = <BackupInfo>[];
  List<BackupLocation> _places = <BackupLocation>[];
  final Map<String, BackupInfo> _checked = <String, BackupInfo>{};
  final List<String> _savedLines = <String>[];
  bool _loading = true;
  bool _busy = false;
  bool _lockNew = false;
  String? _status;

  static final DateFormat _when = DateFormat.yMMMd().add_Hm();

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
    final List<BackupLocation> places = await scope.backupService.places();
    if (!mounted) {
      return;
    }
    setState(() {
      _backups = found;
      _places = places;
      _loading = false;
    });
  }

  Future<void> _backUpNow() async {
    if (_busy) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    String? password;
    if (_lockNew) {
      password = await _askNewPassword();
      if (password == null) {
        return;
      }
    }
    setState(() {
      _busy = true;
      _status = null;
      _savedLines.clear();
    });
    try {
      final BackupRun run =
          await scope.backupService.backUpEverywhere(password: password);
      if (!mounted) {
        return;
      }
      final List<String> lines = <String>[
        if (run.device.isVerified)
          'Saved to This device at ${_when.format(run.device.createdAt)}'
        else
          'The device copy failed: ${run.device.note ?? 'unknown problem'}',
        for (final BackupSavedTo place in run.places)
          place.ok
              ? 'Saved to ${place.locationName} at '
                  '${_when.format(place.savedAt ?? DateTime.now())}'
              : 'Not saved to ${place.locationName}. The device copy is kept. '
                  'The app will try again.',
      ];
      setState(() {
        _busy = false;
        _savedLines
          ..clear()
          ..addAll(lines);
        _status = run.device.isVerified
            ? 'Backup made and checked.'
            : 'The backup did not pass its check.';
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

  /// One off copy, through the system dialog. On Android this is the way to
  /// put a backup in Google Drive, OneDrive or Dropbox: the picker talks to
  /// those apps, and Fic Tracker needs no sign-in of its own.
  Future<void> _saveCopy() async {
    if (_busy) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    String? password;
    if (_lockNew) {
      password = await _askNewPassword();
      if (password == null) {
        return;
      }
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final BackupInfo info =
          await scope.backupService.createBackup(password: password);
      if (!info.isVerified) {
        throw BackupException(
            info.note ?? 'The backup did not pass its check.');
      }
      final List<int> bytes = await File(info.path).readAsBytes();
      final Uri? chosen = await FilePicker.saveFile(
        fileName: info.fileName,
        mimeType: 'application/octet-stream',
        bytes: Uint8List.fromList(bytes),
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = chosen == null
            ? 'No copy was saved. The backup in the app folder is still '
                'there.'
            : 'A copy was saved. The app folder keeps the checked backup.';
      });
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = 'The copy could not be saved: $error';
      });
    }
  }

  Future<void> _addFolder() async {
    if (Platform.isAndroid) {
      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('Saving to a cloud app on a phone'),
          content: const Text(
            'On Android, press "Save a copy". The system file picker opens, '
            'and you can choose Google Drive, OneDrive, Dropbox or another '
            'storage app there. Fic Tracker needs no sign-in of its own.\n\n'
            'A backup on a schedule is saved in the app folder on this phone. '
            'Use "Save a copy" when you want another place as well.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    final AppScope scope = AppScope.of(context);
    try {
      // ignore: deprecated_member_use
      final String? chosen = await FilePicker.getDirectoryPath(
        dialogTitle: 'Where should backup copies go?',
      );
      if (chosen == null || !mounted) {
        return;
      }
      // Try the folder before the list keeps it, so a read-only place cannot
      // become a place that fails every night.
      final File probe = File(p.join(chosen, '.fic-tracker-write-test'));
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      if (!mounted) {
        return;
      }
      // The first save to a place outside the app is explained before it
      // happens, because the file holds my notes and reading history.
      final bool? go = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('Save backups in this folder?'),
          content: const Text(
            'This folder is outside the app. Every backup saved there holds '
            'your fics, your notes, your tags and your reading history.\n\n'
            'If the folder is kept in step with a cloud service, that service '
            'will hold a copy too. Nothing is merged, and the app reads the '
            'folder only when you choose a file to restore.\n\n'
            'You can turn on "Lock new backups with a password" first.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const ValueKey<String>('backup-first-save-lock'),
              onPressed: () {
                setState(() => _lockNew = true);
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Lock with a password'),
            ),
            FilledButton(
              key: const ValueKey<String>('backup-first-save-ok'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Save here'),
            ),
          ],
        ),
      );
      if (go != true || !mounted) {
        return;
      }
      await scope.backupService.locations.add(
        name: p.basename(chosen).isEmpty ? chosen : p.basename(chosen),
        kind: BackupPlace.folder,
        path: chosen,
      );
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('The folder cannot be used: $error')),
      );
    }
  }

  Future<void> _chooseFile() async {
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: 'Choose a backup file',
        type: FileType.any,
      );
      final String? path = picked?.path;
      if (path == null || !mounted) {
        return;
      }
      if (!path.endsWith(BackupService.fileSuffix)) {
        await _showMessage(
          'That file is not a Fic Tracker backup. Choose a file that ends in '
          '${BackupService.fileSuffix}. Nothing was changed.',
        );
        return;
      }
      await _previewThenRestore(path);
    } on Object catch (error) {
      if (mounted) {
        await _showMessage('The file could not be read: $error');
      }
    }
  }

  Future<void> _previewThenRestore(String path) async {
    final AppScope scope = AppScope.of(context);
    setState(() => _busy = true);
    BackupPreview preview = await scope.backupService.preview(path);
    if (!mounted) {
      return;
    }
    String? password;
    if (preview.isEncrypted && !preview.canRestore) {
      setState(() => _busy = false);
      password = await _askPassword(
        title: 'This backup is locked',
        message: 'Type the password that was used when it was saved.',
      );
      if (password == null || !mounted) {
        setState(() => _busy = false);
        return;
      }
      setState(() => _busy = true);
      preview = await scope.backupService.preview(path, password: password);
      if (!mounted) {
        return;
      }
    }
    setState(() => _busy = false);

    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _PreviewRow('File', preview.fileName),
            _PreviewRow(
              'Date',
              preview.createdAt == null
                  ? 'Unknown'
                  : _when.format(preview.createdAt!.toLocal()),
            ),
            _PreviewRow(
              'App version',
              preview.appVersion.isEmpty ? 'Not recorded' : preview.appVersion,
            ),
            _PreviewRow(
              'Library version',
              preview.schemaVersion == 0
                  ? 'Unknown'
                  : '${preview.schemaVersion}',
            ),
            _PreviewRow('Fics', '${preview.workCount}'),
            _PreviewRow('Password', preview.isEncrypted ? 'Yes' : 'No'),
            if (!preview.canRestore) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                preview.problem ?? 'This file cannot be restored.',
                key: const ValueKey<String>('backup-preview-problem'),
                style: TextStyle(
                  color: Theme.of(dialogContext).colorScheme.error,
                ),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'Your current library is saved as a new backup first, so '
                  'nothing is lost. Nothing is sent to AO3.',
                ),
              ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('backup-preview-restore'),
            onPressed: preview.canRestore
                ? () => Navigator.of(dialogContext).pop(true)
                : null,
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (go != true) {
      return;
    }

    setState(() {
      _busy = true;
      _status = 'Restoring...';
    });
    try {
      await scope.backupService.restore(path, password: password);
      scope.libraryRevision.value++;
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = 'Library restored from ${p.basename(path)}.';
      });
      await _load();
    } on BackupException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      await _showMessage(error.message);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      await _showMessage('The backup could not be restored: $error');
    }
  }

  Future<void> _check(BackupInfo info) async {
    final AppScope scope = AppScope.of(context);
    setState(() => _busy = true);
    String? password;
    if (looksEncrypted(await File(info.path).readAsBytes())) {
      if (!mounted) {
        return;
      }
      password = await _askPassword(
        title: 'This backup is locked',
        message: 'Type the password that was used when it was saved.',
      );
      if (password == null) {
        setState(() => _busy = false);
        return;
      }
    }
    final BackupInfo result =
        await scope.backupService.verify(info.path, password: password);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _checked[info.path] = result;
    });
  }

  Future<String?> _askNewPassword() async {
    final TextEditingController first = TextEditingController();
    final TextEditingController second = TextEditingController();
    String hint = '';
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) {
          String strengthText() {
            switch (passwordStrength(first.text)) {
              case PasswordStrength.weak:
                return 'Weak. Use at least 8 characters.';
              case PasswordStrength.fair:
                return 'Fair. A longer password is stronger.';
              case PasswordStrength.strong:
                return 'Strong.';
            }
          }

          return AlertDialog(
            title: const Text('Lock this backup with a password?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'If you lose this password, nobody can open the backup. '
                  'Fic Tracker does not store it anywhere.',
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('backup-password-1'),
                  controller: first,
                  obscureText: true,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                  onChanged: (String _) => setLocal(() {}),
                ),
                TextField(
                  key: const ValueKey<String>('backup-password-2'),
                  controller: second,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Type it again'),
                  onChanged: (String _) => setLocal(() {}),
                ),
                const SizedBox(height: 6),
                Text(
                  hint.isEmpty ? strengthText() : hint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey<String>('backup-password-ok'),
                onPressed: () {
                  if (first.text.isEmpty || first.text != second.text) {
                    setLocal(() => hint = first.text.isEmpty
                        ? 'Type a password first.'
                        : 'The two passwords are not the same.');
                    return;
                  }
                  Navigator.of(dialogContext).pop(first.text);
                },
                child: const Text('Lock the backup'),
              ),
            ],
          );
        },
      ),
    );
    first.dispose();
    second.dispose();
    return result;
  }

  Future<String?> _askPassword({
    required String title,
    required String message,
  }) async {
    final TextEditingController field = TextEditingController();
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(message),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('backup-password-open'),
              controller: field,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Password'),
              onSubmitted: (String value) =>
                  Navigator.of(dialogContext).pop(value),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(field.text),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    field.dispose();
    return result == null || result.isEmpty ? null : result;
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

  Future<void> _setKeep(BackupLocation place, int delta) async {
    final AppScope scope = AppScope.of(context);
    final int next = (place.keepCount + delta).clamp(1, 50);
    if (next == place.keepCount) {
      return;
    }
    await scope.backupService.locations.update(place.copyWith(keepCount: next));
    await _load();
  }

  Future<void> _setEnabled(BackupLocation place, bool value) async {
    final AppScope scope = AppScope.of(context);
    await scope.backupService.locations.update(place.copyWith(enabled: value));
    await _load();
  }

  Future<void> _removePlace(BackupLocation place) async {
    final AppScope scope = AppScope.of(context);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('Remove "${place.name}"?'),
        content: const Text(
          'This only removes the place from the list. No backup file is '
          'deleted, and the app folder copy keeps working.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove the place'),
          ),
        ],
      ),
    );
    if (go != true) {
      return;
    }
    await scope.backupService.locations.remove(place.id);
    await _load();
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
            'A backup holds your whole fics library and your settings. It '
            'restores one device. A .ficsync file is different: it merges two '
            'devices. Fic Tracker checks each backup by opening it again.',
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
              OutlinedButton.icon(
                key: const ValueKey<String>('backup-save-copy'),
                onPressed: _busy ? null : _saveCopy,
                icon: const Icon(Icons.ios_share),
                label: const Text('Save a copy'),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('backup-restore-file'),
                onPressed: _busy ? null : _chooseFile,
                icon: const Icon(Icons.restore),
                label: const Text('Restore from a file'),
              ),
            ],
          ),
          if (_status != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(_status!, style: theme.textTheme.bodySmall),
          ],
          for (final String line in _savedLines) ...<Widget>[
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                Icon(
                  line.startsWith('Saved')
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  size: 18,
                  color: line.startsWith('Saved')
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    line,
                    key: ValueKey<String>('backup-saved-${line.hashCode}'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          SwitchListTile(
            key: const ValueKey<String>('backup-lock-new'),
            contentPadding: EdgeInsets.zero,
            value: _lockNew,
            title: const Text('Lock new backups with a password'),
            subtitle: const Text(
              'Applies to "Back up now" and "Save a copy". A backup on a '
              'schedule is saved without a password, because nobody is there '
              'to type one. If you lose the password, the backup cannot be '
              'opened.',
            ),
            onChanged: (bool value) => setState(() => _lockNew = value),
          ),
          const Divider(height: 28),
          Text('Where backups are saved', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'The app folder always gets a copy. A cloud folder is only '
            'storage: nothing is merged, and the app reads a place only when '
            'you choose a file to restore. Before the first save to a place, '
            'remember that the file holds your fics, notes and reading '
            'history.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final BackupLocation place in _places) _placeCard(place, theme),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                key: const ValueKey<String>('backup-add-place'),
                onPressed: _busy ? null : _addFolder,
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('Add a folder'),
              ),
            ],
          ),
          const Divider(height: 28),
          Text('Backup files in the app folder',
              style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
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

  Widget _placeCard(BackupLocation place, ThemeData theme) {
    final String last = place.lastSuccessAt == null
        ? 'No backup has reached this place yet.'
        : 'Last saved: ${_when.format(place.lastSuccessAt!)}';
    return Card(
      key: ValueKey<String>('backup-place-${place.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  place.isDevice ? Icons.phone_android : Icons.cloud_outlined,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    place.name,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (!place.isDevice)
                  Switch(
                    key: ValueKey<String>('backup-place-on-${place.id}'),
                    value: place.enabled,
                    onChanged: (bool value) => _setEnabled(place, value),
                  ),
              ],
            ),
            Text(
              place.where,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(last, style: theme.textTheme.bodySmall),
            if (place.lastError != null && place.failures > 0)
              Text(
                'Last problem: ${place.lastError}',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            Row(
              children: <Widget>[
                Text('Keep: ${place.keepCount}',
                    style: theme.textTheme.bodySmall),
                IconButton(
                  key: ValueKey<String>('backup-place-less-${place.id}'),
                  onPressed:
                      place.keepCount > 1 ? () => _setKeep(place, -1) : null,
                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                  tooltip: 'Keep fewer backups here',
                ),
                IconButton(
                  key: ValueKey<String>('backup-place-more-${place.id}'),
                  onPressed:
                      place.keepCount < 50 ? () => _setKeep(place, 1) : null,
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  tooltip: 'Keep more backups here',
                ),
                if (!place.isDevice)
                  TextButton(
                    key: ValueKey<String>('backup-place-remove-${place.id}'),
                    onPressed: () => _removePlace(place),
                    child: const Text('Remove'),
                  ),
              ],
            ),
          ],
        ),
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
              '${_when.format(info.createdAt)}  •  '
              '${_size(info.sizeBytes)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (checked != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                checked.isVerified
                    ? 'Checked: OK${checked.workCount > 0 ? ' (${checked.workCount} fics)' : ''}'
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
                  onPressed:
                      _busy ? null : () => _previewThenRestore(info.path),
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

class _PreviewRow extends StatelessWidget {
  const _PreviewRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 108,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}
