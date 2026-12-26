/// Syncing between my own devices with a `.ficsync` file.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ficsync/sync_file.dart';
import '../../core/ficsync/sync_service.dart';
import 'sync_preview_dialog.dart';
import '../../core/i18n/strings.dart';

class SyncDevicesScreen extends StatefulWidget {
  const SyncDevicesScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const SyncDevicesScreen(),
      ),
    );
  }

  @override
  State<SyncDevicesScreen> createState() => _SyncDevicesScreenState();
}

class _SyncDevicesScreenState extends State<SyncDevicesScreen> {
  SyncFileService? _service;
  String? _folder;
  bool _auto = false;
  bool _files = false;
  DateTime? _lastExport;
  DateTime? _lastImport;
  File? _newer;
  bool _busy = false;
  String? _status;
  bool _hasUndo = false;

  /// Lock the next exported file with a password. The password is asked for
  /// each time and is never stored.
  bool _lock = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  SyncFileService _build(AppScope scope) {
    return SyncFileService(
      database: scope.database,
      workDao: scope.workDao,
      backups: scope.backupService,
      rootFolder: scope.rootFolder,
      appVersion: scope.appVersion,
    );
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final SyncFileService service = _service ?? _build(scope);
    final Directory folder = await service.folder();
    final bool auto = await service.autoExport();
    final bool files = await service.includeFiles();
    final String? lastExport = await service.readState(SyncKeys.lastExportAt);
    final String? lastImport = await service.readState(SyncKeys.lastImportAt);
    final String? undo = await service.readState(SyncKeys.undoBackup);
    final File? newer = await service.newerFile();
    if (!mounted) {
      return;
    }
    setState(() {
      _service = service;
      _folder = folder.path;
      _auto = auto;
      _files = files;
      _lastExport = lastExport == null ? null : DateTime.tryParse(lastExport);
      _lastImport = lastImport == null ? null : DateTime.tryParse(lastImport);
      _newer = newer;
      _hasUndo = undo != null && File(undo).existsSync();
    });
  }

  String _when(DateTime? value) {
    if (value == null) {
      return 'never';
    }
    String two(int number) => number.toString().padLeft(2, '0');
    return tr(
        'screen.sync.sync.devices.screen.value1_value2_value3_value4_value5',
        <String, String>{
          'value1': '${value.year}',
          'value2': two(value.month),
          'value3': two(value.day),
          'value4': two(value.hour),
          'value5': two(value.minute)
        });
  }

  Future<void> _export() async {
    final SyncFileService? service = _service;
    if (service == null || _busy) {
      return;
    }
    String? password;
    if (_lock) {
      password = await _askNewPassword();
      if (password == null) {
        return;
      }
    }
    setState(() {
      _busy = true;
      _status = tr('screen.sync.sync.devices.screen.writing_the_file');
    });
    try {
      final SyncExportResult result = await service.export(password: password);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = tr(
            'screen.sync.sync.devices.screen.written_value1_value2_fics_value3',
            <String, String>{
              'value1': result.file.path,
              'value2': '${result.workCount}',
              'value3': _size(result.sizeBytes)
            });
      });
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(tr(
                  'screen.sync.sync.devices.screen.sync_file_written_value1',
                  <String, String>{'value1': result.file.path}))),
        );
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = tr(
            'screen.sync.sync.devices.screen.the_file_was_not_written_value1',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  Future<void> _chooseFolder() async {
    final SyncFileService? service = _service;
    if (service == null) {
      return;
    }
    try {
      // ignore: deprecated_member_use
      final String? chosen = await FilePicker.getDirectoryPath(
        dialogTitle:
            tr('screen.sync.sync.devices.screen.where_should_sync_files_go'),
      );
      if (chosen == null) {
        return;
      }
      await service.setFolder(chosen);
      await _load();
    } on Object catch (error) {
      if (mounted) {
        setState(() => _status = tr(
            'screen.sync.sync.devices.screen.the_folder_was_not_changed_value1',
            <String, String>{'value1': describeProblem(error).message}));
      }
    }
  }

  Future<void> _pickAndPreview() async {
    if (_busy) {
      return;
    }
    final PlatformFile? picked = await FilePicker.pickFile(
      dialogTitle:
          tr('screen.sync.sync.devices.screen.choose_fic_tracker_sync_file'),
      type: FileType.any,
    );
    final String? path = picked?.path;
    if (path == null) {
      return;
    }
    await _preview(File(path));
  }

  Future<void> _preview(File file, {String? password}) async {
    final SyncFileService? service = _service;
    if (service == null) {
      return;
    }
    setState(() {
      _busy = true;
      _status = tr('screen.sync.sync.devices.screen.reading_value1',
          <String, String>{'value1': file.path});
    });
    try {
      final SyncPlan plan = await service.preview(file, password: password);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = null;
      });
      final bool? go = await showSyncPreviewDialog(context, plan);
      if (go != true || !mounted) {
        return;
      }
      final bool keepMine = (await _askKeepMine(plan)) ?? true;
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = true;
        _status =
            tr('screen.sync.sync.devices.screen.making_backup_then_importing');
      });
      final int written = await service.apply(plan, keepMine: keepMine);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = tr(
            'screen.sync.sync.devices.screen.imported_value1_fics_were_added_or',
            <String, String>{'value1': '$written'});
      });
      AppScope.of(context).libraryRevision.value++;
      await _load();
    } on SyncFilePasswordRequired {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = null;
      });
      final String? typed = await _askPassword();
      if (typed != null) {
        await _preview(file, password: typed);
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = describeProblem(error).message;
      });
    }
  }

  Future<String?> _askPassword() async {
    final TextEditingController field = TextEditingController();
    final String? typed = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(
            tr('screen.sync.sync.devices.screen.this_sync_file_is_locked')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              tr('screen.sync.sync.devices.screen.type_the_password_that_was_used'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('sync-password-open'),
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
    return typed == null || typed.isEmpty ? null : typed;
  }

  Future<String?> _askNewPassword() async {
    final TextEditingController first = TextEditingController();
    final TextEditingController second = TextEditingController();
    String problem = '';
    final String? typed = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) => AlertDialog(
          title:
              Text(tr('screen.sync.sync.devices.screen.lock_this_sync_file')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                tr('screen.sync.sync.devices.screen.the_other_device_asks_for_this'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('sync-password-1'),
                controller: first,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: tr('screen.sync.sync.devices.screen.password')),
                onChanged: (String _) => setLocal(() {}),
              ),
              TextField(
                key: const ValueKey<String>('sync-password-2'),
                controller: second,
                obscureText: true,
                decoration: InputDecoration(
                    labelText:
                        tr('screen.sync.sync.devices.screen.type_it_again')),
                onChanged: (String _) => setLocal(() {}),
              ),
              const SizedBox(height: 6),
              Text(
                problem.isNotEmpty
                    ? problem
                    : first.text.length < 8
                        ? tr(
                            'screen.sync.sync.devices.screen.weak_use_at_least_characters')
                        : first.text.length >= 12
                            ? tr(
                                'screen.sync.sync.devices.screen.long_password_is_strong_one')
                            : tr(
                                'screen.sync.sync.devices.screen.fair_longer_password_is_stronger'),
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
              key: const ValueKey<String>('sync-password-ok'),
              onPressed: () {
                if (first.text.isEmpty || first.text != second.text) {
                  setLocal(() => problem = first.text.isEmpty
                      ? tr(
                          'screen.sync.sync.devices.screen.type_password_first')
                      : tr(
                          'screen.sync.sync.devices.screen.the_two_passwords_are_not_the'));
                  return;
                }
                Navigator.of(dialogContext).pop(first.text);
              },
              child: Text(tr('screen.sync.sync.devices.screen.lock_the_file')),
            ),
          ],
        ),
      ),
    );
    first.dispose();
    second.dispose();
    return typed;
  }

  Future<bool?> _askKeepMine(SyncPlan plan) async {
    if (plan.conflictCount == 0) {
      return true;
    }
    return showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr(
            'screen.sync.sync.devices.screen.both_devices_changed_value1_pieces_of',
            <String, String>{'value1': '${plan.conflictCount}'})),
        content: Text(
          tr('screen.sync.sync.devices.screen.your_words_on_this_device_can'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr(
                'screen.sync.sync.devices.screen.use_the_other_device_words')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.sync.sync.devices.screen.keep_my_words')),
          ),
        ],
      ),
    );
  }

  Future<void> _undo() async {
    final SyncFileService? service = _service;
    if (service == null || _busy) {
      return;
    }
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.sync.sync.devices.screen.undo_the_last_import')),
        content: Text(
          tr('screen.sync.sync.devices.screen.the_library_goes_back_to_the'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.sync.sync.devices.screen.undo_the_import')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await service.undoLastImport();
      if (!mounted) {
        return;
      }
      AppScope.of(context).libraryRevision.value++;
      setState(() {
        _busy = false;
        _status =
            tr('screen.sync.sync.devices.screen.the_library_was_put_back_as');
      });
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = tr(
            'screen.sync.sync.devices.screen.the_import_was_not_undone_value1',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  String _size(int bytes) {
    if (bytes >= 1024 * 1024) {
      return tr('screen.export.export.screen.value1_mb', <String, String>{
        'value1': (bytes / (1024 * 1024)).toStringAsFixed(1)
      });
    }
    if (bytes >= 1024) {
      return tr('screen.sync.sync.devices.screen.value1_kb',
          <String, String>{'value1': (bytes / 1024).toStringAsFixed(0)});
    }
    return tr('screen.export.export.screen.value1_bytes',
        <String, String>{'value1': '$bytes'});
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SyncFileService? service = _service;
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.devices.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    tr('screen.sync.sync.devices.screen.one_file_carries_your_library_to'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Text(
                      tr('screen.sync.sync.devices.screen.folder_value1',
                          <String, String>{'value1': _folder ?? '...'}),
                      style: theme.textTheme.bodyMedium),
                  SwitchListTile(
                    key: const ValueKey<String>('sync-lock'),
                    contentPadding: EdgeInsets.zero,
                    value: _lock,
                    title: Text(tr(
                        'screen.sync.sync.devices.screen.lock_exported_files_with_password')),
                    subtitle: Text(
                      tr('screen.sync.sync.devices.screen.the_file_asks_for_this_password'),
                    ),
                    onChanged: (bool value) => setState(() => _lock = value),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      FilledButton.icon(
                        key: const ValueKey<String>('sync-export'),
                        onPressed: _busy ? null : _export,
                        icon: const Icon(Icons.upload_file, size: 18),
                        label: Text(
                            tr('screen.sync.sync.devices.screen.export_now')),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey<String>('sync-import'),
                        onPressed: _busy ? null : _pickAndPreview,
                        icon: const Icon(Icons.download, size: 18),
                        label: Text(
                            tr('screen.sync.sync.devices.screen.import_file')),
                      ),
                      OutlinedButton(
                        onPressed: _busy ? null : _chooseFolder,
                        child: Text(tr('settings.backups.folder')),
                      ),
                      if (_hasUndo)
                        OutlinedButton(
                          key: const ValueKey<String>('sync-undo'),
                          onPressed: _busy ? null : _undo,
                          child: Text(tr(
                              'screen.sync.sync.devices.screen.undo_last_import')),
                        ),
                    ],
                  ),
                  if (_busy) ...<Widget>[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                  if (_status != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(_status!, style: theme.textTheme.bodySmall),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    tr(
                        'screen.sync.sync.devices.screen.last_export_value1_last_import_value2',
                        <String, String>{
                          'value1': _when(_lastExport),
                          'value2': _when(_lastImport)
                        }),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          if (_newer != null) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: ListTile(
                leading: const Icon(Icons.compare_arrows),
                title: Text(tr(
                    'screen.sync.sync.devices.screen.newer_file_from_another_device_is')),
                subtitle: Text(_newer!.path),
                trailing: TextButton(
                  onPressed: _busy ? null : () => _preview(_newer!),
                  child: Text(tr('screen.sync.sync.devices.screen.review')),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  value: _auto,
                  onChanged: service == null
                      ? null
                      : (bool value) async {
                          await service.setAutoExport(value);
                          if (mounted) {
                            setState(() => _auto = value);
                          }
                        },
                  title: Text(tr(
                      'screen.sync.sync.devices.screen.write_the_file_when_the_app')),
                  subtitle: Text(
                    tr('screen.sync.sync.devices.screen.new_file_is_written_after_every'),
                  ),
                ),
                SwitchListTile(
                  value: _files,
                  onChanged: service == null
                      ? null
                      : (bool value) async {
                          await service.setIncludeFiles(value);
                          if (mounted) {
                            setState(() => _files = value);
                          }
                        },
                  title: Text(tr(
                      'screen.sync.sync.devices.screen.include_downloaded_story_files')),
                  subtitle: Text(
                    tr('screen.sync.sync.devices.screen.off_by_default_because_the_file'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            tr('screen.sync.sync.devices.screen.cloud_folder_works_too_choose_the'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
