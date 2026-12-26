/// Import AO3 bookmarks pages that were saved from a regular browser.
///
/// The files stay on this device. The same parser as automatic import reads
/// them, so bookmark tags, notes and private/rec flags match.
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/saved_pages/saved_pages_import.dart';
import '../../core/errors/plain_problem.dart';
import '../../core/sync/import_page_math.dart';
import '../../core/sync/sync_models.dart';
import '../../core/sync/sync_service.dart';
import 'import_pages_widgets.dart';

class SavedPagesScreen extends StatefulWidget {
  const SavedPagesScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (BuildContext context) => const SavedPagesScreen()));

  @override
  State<SavedPagesScreen> createState() => _SavedPagesScreenState();
}

class _SavedPagesScreenState extends State<SavedPagesScreen> {
  SavedPagesPlan? _plan;
  bool _busy = false;
  bool _loadedImport = false;
  String? _message;
  bool _messageOk = true;
  SyncSettings _settings = const SyncSettings();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedImport) {
      _loadedImport = true;
      _settings =
          AppScope.of(context).syncService?.settings ?? const SyncSettings();
    }
  }

  Future<void> _savePagesSetting(SyncSettings next) async {
    setState(() => _settings = next);
    final SyncService? sync = AppScope.of(context).syncService;
    if (sync != null) {
      await sync.saveSettings(next);
    }
  }

  Future<void> _pickAndPreview() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final List<PlatformFile> picked = await FilePicker.pickFiles(
        dialogTitle: 'Choose saved AO3 bookmarks pages',
        type: FileType.custom,
        allowedExtensions: <String>['html', 'htm'],
      );
      if (picked.isEmpty) {
        if (mounted) {
          setState(() => _busy = false);
          _say('No files were chosen.', ok: false);
        }
        return;
      }
      final List<SavedPageInput> inputs = <SavedPageInput>[];
      for (final PlatformFile file in picked) {
        try {
          final List<int> bytes = await file.readAsBytes();
          inputs.add(SavedPageInput.fromBytes(name: file.name, bytes: bytes));
        } on Object {
          // One unreadable file does not stop the other files.
        }
      }
      if (inputs.isEmpty) {
        if (mounted) {
          setState(() => _busy = false);
          _say('The chosen files could not be read.', ok: false);
        }
        return;
      }
      final SavedPagesPlan plan = const SavedPagesImporter().inspect(inputs);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _plan = plan;
      });
      _say(
        '${plan.accepted.length} of ${inputs.length} files can be imported: '
        '${plan.totalBookmarksToImport} bookmarks, '
        '${plan.totalWithTags} with bookmark tags.',
      );
    } on Object catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _say(
            'The files could not be opened. '
            '${describeProblem(error).whatIsSafe} '
            '${describeProblem(error).whatToTry}',
            ok: false);
      }
    }
  }

  Future<void> _import() async {
    final SavedPagesPlan? plan = _plan;
    if (_busy || plan == null || !plan.hasAccepted) {
      return;
    }
    final SyncService? sync = AppScope.of(context).syncService;
    if (sync == null) {
      _say('Sync is not switched on in this profile.', ok: false);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final SyncOutcome outcome = await sync.importSavedPages(plan);
    if (!mounted) {
      return;
    }
    if (outcome.error == null && !outcome.needsSignIn) {
      AppScope.of(context).libraryRevision.value++;
    }
    setState(() => _busy = false);
    if (outcome.error != null) {
      _say(outcome.error!, ok: false);
      return;
    }
    final String compare = plan.totalBookmarks == null
        ? ''
        : ' AO3 says the list holds ${plan.totalBookmarks}.';
    _say(
      'Imported ${outcome.worksSeen} bookmarks from the saved pages: '
      '${outcome.worksNew} new, ${outcome.worksChanged} updated, '
      '${outcome.bookmarksWithTags} with bookmark tags.$compare',
    );
  }

  void _say(String text, {bool ok = true}) {
    if (!mounted) {
      return;
    }
    setState(() {
      _message = text;
      _messageOk = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SavedPagesPlan? plan = _plan;
    return Scaffold(
      appBar: AppBar(title: const Text('Import from saved pages')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('How to save your bookmarks pages',
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const Text(
                    '1. Open your bookmarks page in your regular browser '
                    '(for example: archiveofourown.org/users/<your name>/bookmarks).\n'
                    '2. If there are more pages, save each page you want.\n'
                    '3. Press Ctrl+S and choose "Webpage, HTML only".\n'
                    '4. Come back here and choose the saved .html files. On '
                    'Android you can pick them from storage.\n\n'
                    'Saved files stay on this device. They can contain your '
                    'private bookmarks, so do not share them.',
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const ValueKey<String>('saved-pages-pick'),
                    onPressed: _busy ? null : _pickAndPreview,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Choose saved pages'),
                  ),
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
          if (plan != null) ...<Widget>[
            const SizedBox(height: 12),
            if (plan.outOfOrder)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                      'The chosen files were out of order. They are imported in page order.'),
                ),
              ),
            if (plan.missingPages.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                      'Some pages are missing: ${plan.missingPages.join(', ')}. They can be imported later.'),
                ),
              ),
            if (plan.duplicates > 0)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child:
                      Text('${plan.duplicates} duplicate files were skipped.'),
                ),
              ),
            const SizedBox(height: 8),
            for (final SavedPagePreview preview in plan.previews)
              Card(
                key: ValueKey<String>('saved-preview-${preview.order}'),
                child: ListTile(
                  leading: Icon(preview.accepted
                      ? Icons.check_circle_outline
                      : Icons.info_outline),
                  title: Text(
                      '${preview.input.name} · page ${preview.pageNumber}'),
                  subtitle: Text(preview.accepted
                      ? '${preview.bookmarkCount} bookmarks, ${preview.withTags} with bookmark tags. ${preview.message}'
                      : preview.message),
                ),
              ),
            const SizedBox(height: 8),
            PagesPerImportControl(
              settings: _settings,
              onChanged: _savePagesSetting,
              keyPrefix: 'saved',
              totalPages: plan.accepted.length,
              lastPage: 0,
            ),
            Text(
              importEstimateText(
                _settings.pagesPerImport,
                totalPages: plan.accepted.length,
                lastPage: 0,
              ),
              key: const ValueKey<String>('saved-pages-estimate'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey<String>('saved-pages-import'),
              onPressed: _busy || !plan.hasAccepted ? null : _import,
              icon: const Icon(Icons.download),
              label: Text(
                  'Import ${plan.totalBookmarksToImport} bookmarks from ${plan.accepted.length} pages'),
            ),
          ],
        ],
      ),
    );
  }
}
