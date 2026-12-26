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
import '../../core/i18n/strings.dart';
import '../common/problem_notice.dart';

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
          tr('screen.settings.backup.screen.saved_to_this_device_at_value1',
              <String, String>{'value1': _when.format(run.device.createdAt)})
        else
          tr(
              'screen.settings.backup.screen.the_device_copy_failed_value1',
              <String, String>{
                'value1': run.device.note ??
                    tr('screen.settings.backup.screen.unknown_problem')
              }),
        for (final BackupSavedTo place in run.places)
          place.ok
              ? tr(
                  'screen.settings.backup.screen.saved_to_value1_at_value2',
                  <String, String>{
                      'value1': place.locationName,
                      'value2': _when.format(place.savedAt ?? DateTime.now())
                    })
              : tr(
                  'screen.settings.backup.screen.not_saved_to_value1_the_device',
                  <String, String>{'value1': place.locationName}),
      ];
      setState(() {
        _busy = false;
        _savedLines
          ..clear()
          ..addAll(lines);
        _status = run.device.isVerified
            ? tr('screen.settings.backup.screen.backup_made_and_checked')
            : tr('screen.settings.backup.screen.the_backup_did_not_pass_its');
      });
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status =
            describeProblem(error, action: tr('error.action.backup')).message;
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
        throw BackupException(info.note ??
            tr('screen.settings.backup.screen.the_backup_did_not_pass_its'));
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
            ? tr('screen.settings.backup.screen.no_copy_was_saved_the_backup')
            : tr('screen.settings.backup.screen.copy_was_saved_the_app_folder');
      });
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = tr(
            'screen.settings.backup.screen.the_copy_could_not_be_saved',
            <String, String>{'value1': '$error'});
      });
    }
  }

  Future<void> _addFolder() async {
    if (Platform.isAndroid) {
      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(
              tr('screen.settings.backup.screen.saving_to_cloud_app_on_phone')),
          content: Text(
            tr('screen.settings.backup.screen.on_android_press_save_copy_the'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('common.close')),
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
        dialogTitle:
            tr('screen.settings.backup.screen.where_should_backup_copies_go'),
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
          title: Text(
              tr('screen.settings.backup.screen.save_backups_in_this_folder')),
          content: Text(
            tr('screen.settings.backup.screen.this_folder_is_outside_the_app'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('common.cancel')),
            ),
            TextButton(
              key: const ValueKey<String>('backup-first-save-lock'),
              onPressed: () {
                setState(() => _lockNew = true);
                Navigator.of(dialogContext).pop(true);
              },
              child:
                  Text(tr('screen.settings.backup.screen.lock_with_password')),
            ),
            FilledButton(
              key: const ValueKey<String>('backup-first-save-ok'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('screen.settings.backup.screen.save_here')),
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
        SnackBar(
            content: Text(
                describeProblem(error, action: tr('error.action.backup'))
                    .message)),
      );
    }
  }

  Future<void> _chooseFile() async {
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: tr('screen.settings.backup.screen.choose_backup_file'),
        type: FileType.any,
      );
      final String? path = picked?.path;
      if (path == null || !mounted) {
        return;
      }
      if (!path.endsWith(BackupService.fileSuffix)) {
        await _showMessage(
          tr('screen.settings.backup.screen.that_file_is_not_fic_tracker',
              <String, String>{'value1': BackupService.fileSuffix}),
        );
        return;
      }
      await _previewThenRestore(path);
    } on Object catch (error) {
      if (mounted) {
        await _showMessage(
            describeProblem(error, action: tr('error.action.restore_backup'))
                .message);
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
        title: tr('screen.settings.backup.screen.this_backup_is_locked'),
        message:
            tr('screen.settings.backup.screen.type_the_password_that_was_used'),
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
        title: Text(tr('screen.settings.backup.screen.restore_this_backup')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _PreviewRow(
                tr('screen.work.work.detail.screen.file'), preview.fileName),
            _PreviewRow(
              tr('screen.settings.backup.screen.date'),
              preview.createdAt == null
                  ? tr('screen.work.work.detail.screen.unknown')
                  : _when.format(preview.createdAt!.toLocal()),
            ),
            _PreviewRow(
              tr('screen.settings.backup.screen.app_version'),
              preview.appVersion.isEmpty
                  ? tr('screen.reading.currently.reading.screen.not_recorded')
                  : preview.appVersion,
            ),
            _PreviewRow(
              tr('screen.settings.backup.screen.library_version'),
              preview.schemaVersion == 0
                  ? tr('screen.work.work.detail.screen.unknown')
                  : '${preview.schemaVersion}',
            ),
            _PreviewRow(tr('screen.browse.tag.page.screen.fics'),
                '${preview.workCount}'),
            _PreviewRow(
                tr('screen.sync.sync.devices.screen.password'),
                preview.isEncrypted
                    ? tr('screen.work.work.review.card.yes')
                    : tr('screen.work.work.review.card.no')),
            if (!preview.canRestore) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                preview.problem ??
                    tr('screen.settings.backup.screen.this_file_cannot_be_restored'),
                key: const ValueKey<String>('backup-preview-problem'),
                style: TextStyle(
                  color: Theme.of(dialogContext).colorScheme.error,
                ),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  tr('screen.settings.backup.screen.your_current_library_is_saved_as'),
                ),
              ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('backup-preview-restore'),
            onPressed: preview.canRestore
                ? () => Navigator.of(dialogContext).pop(true)
                : null,
            child: Text(tr('screen.settings.backup.screen.restore')),
          ),
        ],
      ),
    );
    if (go != true) {
      return;
    }

    setState(() {
      _busy = true;
      _status = tr('screen.settings.backup.screen.restoring');
    });
    try {
      await scope.backupService.restore(path, password: password);
      scope.libraryRevision.value++;
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = tr(
            'screen.settings.backup.screen.library_restored_from_value1',
            <String, String>{'value1': p.basename(path)});
      });
      await _load();
    } on BackupException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      await _showMessage(
          describeProblem(error, action: tr('error.action.restore_backup'))
              .message);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      await _showMessage(
          describeProblem(error, action: tr('error.action.restore_backup'))
              .message);
    }
  }

  Future<void> _testRestore(BackupInfo info) async {
    if (_busy) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() => _busy = true);
    String? password;
    try {
      final BackupPreview preview =
          await scope.backupService.preview(info.path);
      if (!mounted) {
        return;
      }
      if (preview.isEncrypted && !preview.canRestore) {
        setState(() => _busy = false);
        password = await _askPassword(
          title: tr('screen.settings.backup.screen.this_backup_is_locked'),
          message: tr(
              'screen.settings.backup.screen.type_the_password_that_was_used'),
        );
        if (password == null || !mounted) {
          return;
        }
        setState(() => _busy = true);
      }
      final TestRestoreResult result =
          await scope.backupService.testRestore(info.path, password: password);
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) =>
            _TestRestoreDialog(result: result),
      );
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      await _showMessage(
          describeProblem(error, action: tr('error.action.test_restore'))
              .message);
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
        title: tr('screen.settings.backup.screen.this_backup_is_locked'),
        message:
            tr('screen.settings.backup.screen.type_the_password_that_was_used'),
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
                return tr(
                    'screen.sync.sync.devices.screen.weak_use_at_least_characters');
              case PasswordStrength.fair:
                return tr(
                    'screen.sync.sync.devices.screen.fair_longer_password_is_stronger');
              case PasswordStrength.strong:
                return tr('screen.settings.backup.screen.strong');
            }
          }

          return AlertDialog(
            title: Text(tr(
                'screen.settings.backup.screen.lock_this_backup_with_password')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr('screen.settings.backup.screen.if_you_lose_this_password_nobody'),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('backup-password-1'),
                  controller: first,
                  obscureText: true,
                  autofocus: true,
                  decoration: InputDecoration(
                      labelText:
                          tr('screen.sync.sync.devices.screen.password')),
                  onChanged: (String _) => setLocal(() {}),
                ),
                TextField(
                  key: const ValueKey<String>('backup-password-2'),
                  controller: second,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText:
                          tr('screen.sync.sync.devices.screen.type_it_again')),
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
                child: Text(tr('common.cancel')),
              ),
              FilledButton(
                key: const ValueKey<String>('backup-password-ok'),
                onPressed: () {
                  if (first.text.isEmpty || first.text != second.text) {
                    setLocal(() => hint = first.text.isEmpty
                        ? tr(
                            'screen.sync.sync.devices.screen.type_password_first')
                        : tr(
                            'screen.sync.sync.devices.screen.the_two_passwords_are_not_the'));
                    return;
                  }
                  Navigator.of(dialogContext).pop(first.text);
                },
                child:
                    Text(tr('screen.settings.backup.screen.lock_the_backup')),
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
              decoration: InputDecoration(
                  labelText: tr('screen.sync.sync.devices.screen.password')),
              onSubmitted: (String value) =>
                  Navigator.of(dialogContext).pop(value),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(field.text),
            child: Text(tr('common.open')),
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
        title: Text(tr('screen.settings.backup.screen.restore')),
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
        title: Text(tr('screen.settings.backup.screen.remove_value1',
            <String, String>{'value1': place.name})),
        content: Text(
          tr('screen.settings.backup.screen.this_only_removes_the_place_from'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('screen.settings.backup.screen.remove_the_place')),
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
      return tr('screen.settings.backup.screen.value1',
          <String, String>{'value1': '$bytes'});
    }
    if (bytes < 1024 * 1024) {
      return tr('screen.sync.sync.devices.screen.value1_kb',
          <String, String>{'value1': (bytes / 1024).toStringAsFixed(1)});
    }
    return tr('screen.export.export.screen.value1_mb',
        <String, String>{'value1': (bytes / (1024 * 1024)).toStringAsFixed(1)});
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('help.backups.topic')),
        actions: <Widget>[
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip:
                tr('screen.settings.backup.screen.read_the_backup_list_again'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: <Widget>[
          Text(
            tr('screen.settings.backup.screen.backup_holds_your_whole_fics_library'),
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
                label: Text(tr('settings.backups.now')),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('backup-save-copy'),
                onPressed: _busy ? null : _saveCopy,
                icon: const Icon(Icons.ios_share),
                label: Text(tr('screen.settings.backup.screen.save_copy')),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('backup-restore-file'),
                onPressed: _busy ? null : _chooseFile,
                icon: const Icon(Icons.restore),
                label:
                    Text(tr('screen.settings.backup.screen.restore_from_file')),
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
                  line.startsWith(tr('screen.work.work.detail.screen.saved'))
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  size: 18,
                  color: line.startsWith(
                          tr('screen.work.work.detail.screen.saved'))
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
            title: Text(tr(
                'screen.settings.backup.screen.lock_new_backups_with_password')),
            subtitle: Text(
              tr('screen.settings.backup.screen.applies_to_back_up_now_and'),
            ),
            onChanged: (bool value) => setState(() => _lockNew = value),
          ),
          const Divider(height: 28),
          Text(tr('screen.settings.backup.screen.where_backups_are_saved'),
              style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            tr('screen.settings.backup.screen.the_app_folder_always_gets_copy'),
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
                label: Text(tr('screen.settings.backup.screen.add_folder')),
              ),
            ],
          ),
          const Divider(height: 28),
          Text(
              tr('screen.settings.backup.screen.backup_files_in_the_app_folder'),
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
              tr('screen.settings.backup.screen.no_backups_yet_press_back_up'),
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
        ? tr('screen.settings.backup.screen.no_backup_has_reached_this_place')
        : tr('screen.settings.backup.screen.last_saved_value1',
            <String, String>{'value1': _when.format(place.lastSuccessAt!)});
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
                tr('screen.settings.backup.screen.last_problem_value1',
                    <String, String>{'value1': '${place.lastError}'}),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            Row(
              children: <Widget>[
                Text(
                    tr('screen.settings.backup.screen.keep_value1',
                        <String, String>{'value1': '${place.keepCount}'}),
                    style: theme.textTheme.bodySmall),
                IconButton(
                  key: ValueKey<String>('backup-place-less-${place.id}'),
                  onPressed:
                      place.keepCount > 1 ? () => _setKeep(place, -1) : null,
                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                  tooltip: tr(
                      'screen.settings.backup.screen.keep_fewer_backups_here'),
                ),
                IconButton(
                  key: ValueKey<String>('backup-place-more-${place.id}'),
                  onPressed:
                      place.keepCount < 50 ? () => _setKeep(place, 1) : null,
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  tooltip: tr(
                      'screen.settings.backup.screen.keep_more_backups_here'),
                ),
                if (!place.isDevice)
                  TextButton(
                    key: ValueKey<String>('backup-place-remove-${place.id}'),
                    onPressed: () => _removePlace(place),
                    child: Text(tr('screen.reader.quotes.screen.remove')),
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
              tr(
                  'screen.settings.activity.log.screen.value1_value2',
                  <String, String>{
                    'value1': _when.format(info.createdAt),
                    'value2': _size(info.sizeBytes)
                  }),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (checked != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                checked.isVerified
                    ? tr(
                        'screen.settings.backup.screen.checked_ok_value1',
                        <String, String>{
                            'value1': checked.workCount > 0
                                ? tr(
                                    'screen.settings.backup.screen.value1_fics',
                                    <String, String>{
                                        'value1': '${checked.workCount}'
                                      })
                                : ''
                          })
                    : tr(
                        'screen.settings.backup.screen.check_failed_value1',
                        <String, String>{
                            'value1': checked.note ??
                                tr('screen.settings.backup.screen.unknown_reason')
                          }),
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
                  label: Text(tr('screen.settings.backup.screen.check')),
                ),
                TextButton.icon(
                  key: ValueKey<String>('test-restore-${info.fileName}'),
                  onPressed: _busy ? null : () => _testRestore(info),
                  icon: const Icon(Icons.science_outlined, size: 18),
                  label: Text(tr('backup.test_restore.button')),
                ),
                TextButton.icon(
                  onPressed:
                      _busy ? null : () => _previewThenRestore(info.path),
                  icon: const Icon(Icons.restore, size: 18),
                  label: Text(tr('screen.settings.backup.screen.restore')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TestRestoreDialog extends StatelessWidget {
  const _TestRestoreDialog({required this.result});

  final TestRestoreResult result;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey<String>('test-restore-result'),
      title: Text(tr('backup.test_restore.title')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (result.ok) ...<Widget>[
                Text(
                  tr('backup.test_restore.passed'),
                  key: const ValueKey<String>('test-restore-summary'),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                _PreviewRow(
                  tr('backup.test_restore.fics'),
                  '${result.workCount}',
                ),
                _PreviewRow(
                  tr('backup.test_restore.tags'),
                  '${result.tagCount}',
                ),
                _PreviewRow(
                  tr('backup.test_restore.shelves'),
                  '${result.shelfCount}',
                ),
                _PreviewRow(
                  tr('backup.test_restore.authors'),
                  '${result.authorCount}',
                ),
                _PreviewRow(
                  tr('backup.test_restore.settings'),
                  '${result.settingsCount}',
                ),
                _PreviewRow(
                  tr('backup.test_restore.integrity'),
                  result.integrity.isEmpty
                      ? tr('backup.test_restore.integrity_ok')
                      : result.integrity,
                ),
              ] else ...<Widget>[
                ProblemNotice(
                  key: const ValueKey<String>('test-restore-problem'),
                  problem: PlainProblem(
                    whatHappened:
                        result.problem ?? tr('backup.test_restore.failed'),
                    whatIsSafe: tr('error.safe.library'),
                    whatToTry: tr('error.try.retry'),
                  ),
                  doing: tr('error.action.test_restore'),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                result.tempDeleted
                    ? tr('backup.test_restore.temp_deleted')
                    : tr('backup.test_restore.temp_left'),
                key: const ValueKey<String>('test-restore-temp'),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                tr('backup.test_restore.library_untouched'),
                key: const ValueKey<String>('test-restore-untouched'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        FilledButton(
          key: const ValueKey<String>('test-restore-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.close')),
        ),
      ],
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
