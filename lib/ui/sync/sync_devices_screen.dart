/// Syncing between my own devices with a `.ficsync` file.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ficsync/sync_file.dart';
import '../../core/ficsync/sync_service.dart';
import 'sync_preview_dialog.dart';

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
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}';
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
      _status = 'Writing the file...';
    });
    try {
      final SyncExportResult result = await service.export(password: password);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = 'Written: ${result.file.path} '
            '(${result.workCount} fics, ${_size(result.sizeBytes)}).';
      });
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sync file written: ${result.file.path}')),
        );
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = 'The file was not written: $error';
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
        dialogTitle: 'Where should sync files go?',
      );
      if (chosen == null) {
        return;
      }
      await service.setFolder(chosen);
      await _load();
    } on Object catch (error) {
      if (mounted) {
        setState(() => _status = 'The folder was not changed: $error');
      }
    }
  }

  Future<void> _pickAndPreview() async {
    if (_busy) {
      return;
    }
    final PlatformFile? picked = await FilePicker.pickFile(
      dialogTitle: 'Choose a Fic Tracker sync file',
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
      _status = 'Reading ${file.path}...';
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
        _status = 'Making a backup, then importing...';
      });
      final int written = await service.apply(plan, keepMine: keepMine);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = 'Imported. $written fics were added or brought up to date.';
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
        _status = '$error';
      });
    }
  }

  Future<String?> _askPassword() async {
    final TextEditingController field = TextEditingController();
    final String? typed = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('This sync file is locked'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text(
              'Type the password that was used when it was exported. It is '
              'not stored on either device.',
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('sync-password-open'),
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
          title: const Text('Lock this sync file?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'The other device asks for this password. If you lose it, the '
                'file cannot be opened, and Fic Tracker does not store it.',
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('sync-password-1'),
                controller: first,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Password'),
                onChanged: (String _) => setLocal(() {}),
              ),
              TextField(
                key: const ValueKey<String>('sync-password-2'),
                controller: second,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Type it again'),
                onChanged: (String _) => setLocal(() {}),
              ),
              const SizedBox(height: 6),
              Text(
                problem.isNotEmpty
                    ? problem
                    : first.text.length < 8
                        ? 'Weak. Use at least 8 characters.'
                        : first.text.length >= 12
                            ? 'A long password is a strong one.'
                            : 'Fair. A longer password is stronger.',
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
              key: const ValueKey<String>('sync-password-ok'),
              onPressed: () {
                if (first.text.isEmpty || first.text != second.text) {
                  setLocal(() => problem = first.text.isEmpty
                      ? 'Type a password first.'
                      : 'The two passwords are not the same.');
                  return;
                }
                Navigator.of(dialogContext).pop(first.text);
              },
              child: const Text('Lock the file'),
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
        title:
            Text('Both devices changed ${plan.conflictCount} pieces of text'),
        content: const Text(
          'Your words on this device can stay, or you can take the other '
          'device\'s words. Either way nothing is deleted and you can undo the '
          'import afterwards.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Use the other device\'s words'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Keep my words'),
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
        title: const Text('Undo the last import?'),
        content: const Text(
          'The library goes back to the copy that was made just before the '
          'last import. Fics you added since then are not kept. Nothing is '
          'sent to AO3.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Undo the import'),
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
        _status = 'The library was put back as it was before the import.';
      });
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = 'The import was not undone: $error';
      });
    }
  }

  String _size(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes bytes';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SyncFileService? service = _service;
    return Scaffold(
      appBar: AppBar(title: const Text('Between my devices')),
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
                    'One file carries your library to your other device. It '
                    'holds every fic, your notes, your tags and your reading '
                    'place. It never holds your AO3 password, your AO3 session, '
                    'a PIN or a folder path.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Text('Folder: ${_folder ?? '...'}',
                      style: theme.textTheme.bodyMedium),
                  SwitchListTile(
                    key: const ValueKey<String>('sync-lock'),
                    contentPadding: EdgeInsets.zero,
                    value: _lock,
                    title: const Text('Lock exported files with a password'),
                    subtitle: const Text(
                      'The file asks for this password on the other device. '
                      'A file written when the app closes stays unlocked, '
                      'because nobody is there to type one.',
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
                        label: const Text('Export Now'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey<String>('sync-import'),
                        onPressed: _busy ? null : _pickAndPreview,
                        icon: const Icon(Icons.download, size: 18),
                        label: const Text('Import a file'),
                      ),
                      OutlinedButton(
                        onPressed: _busy ? null : _chooseFolder,
                        child: const Text('Choose folder'),
                      ),
                      if (_hasUndo)
                        OutlinedButton(
                          key: const ValueKey<String>('sync-undo'),
                          onPressed: _busy ? null : _undo,
                          child: const Text('Undo last import'),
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
                    'Last export: ${_when(_lastExport)}   '
                    'Last import: ${_when(_lastImport)}',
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
                title: const Text('A newer file from another device is ready'),
                subtitle: Text(_newer!.path),
                trailing: TextButton(
                  onPressed: _busy ? null : () => _preview(_newer!),
                  child: const Text('Review'),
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
                  title: const Text('Write the file when the app closes'),
                  subtitle: const Text(
                    'A new file is written after every change too. The newest '
                    'five files are kept in the folder.',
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
                  title: const Text('Include downloaded story files'),
                  subtitle: const Text(
                    'Off by default, because the file gets much bigger. The '
                    'next export says how big it is.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'A cloud folder works too: choose the folder that Google Drive, '
            'OneDrive or Dropbox keeps on this device. Each device writes its '
            'own file with its own name, so a file is never overwritten. Open '
            'the other device\'s file here to bring in its changes.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
