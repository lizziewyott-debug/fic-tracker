/// View and import the public bookmarks of another AO3 user, or choose a
/// pseud bookmark page. The user name is typed here, not taken from a setting.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/sync/import_page_math.dart';
import '../../core/sync/page_import_position.dart';
import '../../core/sync/sync_models.dart';
import '../../core/sync/sync_service.dart';
import 'import_pages_widgets.dart';

class PublicBookmarksScreen extends StatefulWidget {
  const PublicBookmarksScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (BuildContext context) => const PublicBookmarksScreen()));

  @override
  State<PublicBookmarksScreen> createState() => _PublicBookmarksScreenState();
}

class _PublicBookmarksScreenState extends State<PublicBookmarksScreen> {
  final TextEditingController _user = TextEditingController();
  final TextEditingController _pseud = TextEditingController();
  bool _busy = false;
  bool _loadedImport = false;
  String? _message;
  bool _messageOk = true;
  SyncSettings _settings = const SyncSettings();
  ImportPosition? _position;
  int _libraryCount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedImport) {
      _loadedImport = true;
      final SyncService? sync = AppScope.of(context).syncService;
      _settings = sync?.settings ?? const SyncSettings();
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadImportState(''));
    }
  }

  Future<void> _loadImportState(String user, {String? pseud}) async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final SyncService? sync = scope.syncService;
    if (sync == null) {
      return;
    }
    ImportPosition? position;
    int count = 0;
    try {
      if (user.trim().isNotEmpty) {
        final String key = pseud == null || pseud.trim().isEmpty
            ? 'user:${user.trim().toLowerCase()}'
            : 'pseud:${user.trim().toLowerCase()}/${pseud.trim().toLowerCase()}';
        position = await ImportPositionStore(scope.settingsDao).load(key);
      }
      count = (await scope.workDao.all()).length;
    } on Object {
      position = null;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _position = position;
      _libraryCount = count;
    });
  }

  Future<void> _savePagesSetting(SyncSettings next) async {
    setState(() => _settings = next);
    final SyncService? sync = AppScope.of(context).syncService;
    if (sync != null) {
      await sync.saveSettings(next);
    }
  }

  @override
  void dispose() {
    _user.dispose();
    _pseud.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy) {
      return;
    }
    final String user = _user.text.trim();
    final String pseud = _pseud.text.trim();
    if (user.isEmpty) {
      _say('Type an AO3 user name first.', ok: false);
      return;
    }
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Import public bookmarks?'),
        content: Text(
          'These are someone else\'s public bookmarks${pseud.isEmpty ? '' : ' ($pseud)'}. '
          'Fic Tracker will not try to see their private bookmarks. The fics '
          'will be added to this library and marked as someone else\'s '
          'bookmarks in the import list. AO3 spacing and check rules still '
          'apply. Continue?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('public-bookmarks-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Import public bookmarks'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    final SyncService? sync = AppScope.of(context).syncService;
    if (sync == null) {
      _say('Sync is not switched on in this profile.', ok: false);
      return;
    }
    if (AppScope.of(context).demoMode) {
      _say('Demo mode is on, so AO3 is not used.', ok: false);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final SyncOutcome outcome = await sync.importPublicBookmarks(
      user,
      pseud: pseud.isEmpty ? null : pseud,
    );
    if (!mounted) {
      return;
    }
    if (outcome.error == null && !outcome.needsSignIn) {
      AppScope.of(context).libraryRevision.value++;
    }
    setState(() {
      _busy = false;
      _messageOk = outcome.error == null && !outcome.needsSignIn;
      _message = outcome.error ?? outcome.summary;
    });
    await _loadImportState(user, pseud: pseud.isEmpty ? null : pseud);
  }

  void _say(String text, {bool ok = true}) {
    if (mounted) {
      setState(() {
        _message = text;
        _messageOk = ok;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Another user\'s public bookmarks')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Someone else\'s bookmarks',
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  const Text(
                    'Enter any AO3 user name to view and import their public '
                    'bookmarks. Leave the pseud box empty for the main '
                    'bookmarks page. Private bookmarks of other users cannot '
                    'be seen. The imported fics are labelled as someone else\'s '
                    'in the import list.',
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey<String>('public-bookmarks-user'),
                    controller: _user,
                    decoration: const InputDecoration(
                      labelText: 'AO3 user name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey<String>('public-bookmarks-pseud'),
                    controller: _pseud,
                    decoration: const InputDecoration(
                      labelText: 'Pseud (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  PagesPerImportControl(
                    settings: _settings,
                    onChanged: _savePagesSetting,
                    keyPrefix: 'public',
                    position: _position,
                  ),
                  const SizedBox(height: 6),
                  if (_position != null && _position!.started)
                    Text(
                      importProgressText(_position!,
                          libraryCount: _libraryCount),
                      key: const ValueKey<String>('public-progress-text'),
                    ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const ValueKey<String>('public-bookmarks-start'),
                    onPressed: _busy ? null : _start,
                    icon: const Icon(Icons.download),
                    label: const Text('Import public bookmarks'),
                  ),
                  if (_busy) ...<Widget>[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                    const SizedBox(height: 6),
                    const Text(
                        'Reading pages one at a time. This can take a while.'),
                  ],
                ],
              ),
            ),
          ),
          if (_message != null) ...<Widget>[
            const SizedBox(height: 10),
            Card(
              color: _messageOk ? null : theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_message!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
