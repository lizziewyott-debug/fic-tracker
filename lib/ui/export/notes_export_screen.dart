/// My highlights, quotes, notes and reviews as a Markdown or CSV file.
///
/// The file is made on this device. I choose where it goes, and nothing is
/// sent anywhere. Private notes and reviews are off until I include them.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/export/notes_export.dart';
import '../../core/org/org_store.dart';
import '../../core/reader/reader_store.dart';

class NotesExportScreen extends StatefulWidget {
  const NotesExportScreen({super.key, this.workId, this.workTitle});

  /// When opened from one fic, the scope starts as that fic.
  final int? workId;
  final String? workTitle;

  static Future<void> open(BuildContext context,
          {int? workId, String? workTitle}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (BuildContext _) => NotesExportScreen(
          workId: workId,
          workTitle: workTitle,
        ),
      ));

  @override
  State<NotesExportScreen> createState() => _NotesExportScreenState();
}

class _NotesExportScreenState extends State<NotesExportScreen> {
  NotesExportFormat _format = NotesExportFormat.markdown;
  late NotesExportScope _scope = widget.workId == null
      ? NotesExportScope.everything
      : NotesExportScope.fic;
  int? _shelfId;
  bool _privateNotes = false;
  bool _reviews = false;

  List<Shelf> _shelves = const <Shelf>[];
  bool _loading = true;
  bool _busy = false;
  NotesExportResult? _result;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Shelf> shelves =
        await OrgStore(scope.database, scope.workDao).shelves();
    if (!mounted) {
      return;
    }
    setState(() {
      _shelves = shelves.where((Shelf shelf) => !shelf.isSmart).toList();
      _shelfId = _shelves.isEmpty ? null : _shelves.first.id;
      if (_scope == NotesExportScope.shelf && _shelfId == null) {
        _scope = NotesExportScope.everything;
      }
      _loading = false;
    });
  }

  NotesExportRequest get _request => NotesExportRequest(
        format: _format,
        scope: _scope,
        shelfId: _scope == NotesExportScope.shelf ? _shelfId : null,
        workId: _scope == NotesExportScope.fic ? widget.workId : null,
        includePrivateNotes: _privateNotes,
        includeReviews: _reviews,
      );

  Future<NotesExportResult?> _build() async {
    final AppScope scope = AppScope.of(context);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final NotesExportResult result = await NotesExporter(
        database: scope.database,
        settings: scope.settingsDao,
        works: scope.workDao,
        reader: ReaderStore.fromAppDatabase(scope.database),
      ).build(_request);
      if (mounted) {
        setState(() => _result = result);
      }
      return result;
    } on Object catch (error) {
      if (mounted) {
        setState(() => _message = 'The preview could not be made: $error');
      }
      return null;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _preview() async {
    final NotesExportResult? result = await _build();
    if (result == null || !mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('The file so far'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: SelectableText(
              result.preview(lines: 60),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final NotesExportResult? result = await _build();
    if (result == null || !mounted) {
      return;
    }
    if (result.counts.total == 0) {
      await _say(
          'There is nothing in this choice to save yet.',
          'No highlights, notes or reviews are in this choice. Add one to a '
              'fic first, or widen the choice.');
      return;
    }
    final Uint8List bytes = Uint8List.fromList(utf8.encode(result.text));
    try {
      final Uri? chosen = await FilePicker.saveFile(
        fileName: result.fileName,
        mimeType: _format == NotesExportFormat.markdown
            ? 'text/markdown'
            : 'text/csv',
        bytes: bytes,
      );
      if (!mounted) {
        return;
      }
      await _say(
        chosen == null ? 'No file was saved.' : 'The file was saved.',
        chosen == null
            ? 'Nothing was written. You can try again when you are ready.'
            : '${result.counts.fics} fics, ${result.counts.highlights} '
                'highlights, ${result.counts.notes} notes and '
                '${result.counts.reviews} reviews. Nothing was sent to AO3.',
      );
    } on Object catch (error) {
      if (mounted) {
        await _say('The file could not be saved.',
            'This device would not open a save place: $error');
      }
    }
  }

  Future<void> _say(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Export notes and highlights')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: <Widget>[
                Text(
                  'Your own words, as a file you keep. Everything stays on '
                  'this device until you save the file.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                Text('What to include', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                SegmentedButton<NotesExportScope>(
                  segments: <ButtonSegment<NotesExportScope>>[
                    const ButtonSegment<NotesExportScope>(
                      value: NotesExportScope.everything,
                      label: Text('Everything'),
                      icon: Icon(Icons.library_books_outlined),
                    ),
                    ButtonSegment<NotesExportScope>(
                      value: NotesExportScope.shelf,
                      label: const Text('One shelf'),
                      icon: const Icon(Icons.collections_bookmark_outlined),
                      enabled: _shelves.isNotEmpty,
                    ),
                    if (widget.workId != null)
                      const ButtonSegment<NotesExportScope>(
                        value: NotesExportScope.fic,
                        label: Text('This fic'),
                        icon: Icon(Icons.menu_book_outlined),
                      ),
                  ],
                  selected: <NotesExportScope>{_scope},
                  onSelectionChanged: (Set<NotesExportScope> picked) =>
                      setState(() => _scope = picked.first),
                ),
                if (_scope == NotesExportScope.shelf) ...<Widget>[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: _shelfId,
                    decoration: const InputDecoration(labelText: 'Shelf'),
                    items: <DropdownMenuItem<int>>[
                      for (final Shelf shelf in _shelves)
                        DropdownMenuItem<int>(
                          value: shelf.id,
                          child: Text('${shelf.name} (${shelf.count})'),
                        ),
                    ],
                    onChanged: (int? id) => setState(() => _shelfId = id),
                  ),
                ],
                if (_scope == NotesExportScope.fic &&
                    (widget.workTitle ?? '').isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(widget.workTitle!, style: theme.textTheme.bodyLarge),
                ],
                const SizedBox(height: 16),
                Text('Private things', style: theme.textTheme.titleMedium),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _privateNotes,
                  onChanged: (bool value) =>
                      setState(() => _privateNotes = value),
                  title: const Text('Include my notes'),
                  subtitle: const Text(
                    'Your notes on a fic are private. They are left out '
                    'unless you turn this on.',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _reviews,
                  onChanged: (bool value) => setState(() => _reviews = value),
                  title: const Text('Include my reviews'),
                  subtitle: const Text(
                    'Your verdict, what you liked and what did not work.',
                  ),
                ),
                const SizedBox(height: 16),
                Text('File kind', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                SegmentedButton<NotesExportFormat>(
                  segments: const <ButtonSegment<NotesExportFormat>>[
                    ButtonSegment<NotesExportFormat>(
                      value: NotesExportFormat.markdown,
                      label: Text('Markdown'),
                      icon: Icon(Icons.description_outlined),
                    ),
                    ButtonSegment<NotesExportFormat>(
                      value: NotesExportFormat.csv,
                      label: Text('CSV'),
                      icon: Icon(Icons.table_chart_outlined),
                    ),
                  ],
                  selected: <NotesExportFormat>{_format},
                  onSelectionChanged: (Set<NotesExportFormat> picked) =>
                      setState(() => _format = picked.first),
                ),
                const SizedBox(height: 10),
                Text(
                  _format == NotesExportFormat.markdown
                      ? 'Markdown opens in any text app and keeps the quotes '
                          'readable.'
                      : 'CSV opens in a spreadsheet: one row for each '
                          'highlight, note or review.',
                  style: theme.textTheme.bodySmall,
                ),
                if (_result != null &&
                    _scope != NotesExportScope.fic) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    'Last preview: ${_result!.counts.fics} fics, '
                    '${_result!.counts.highlights} highlights, '
                    '${_result!.counts.notes} notes, '
                    '${_result!.counts.reviews} reviews.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (_message != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(_message!,
                      style: TextStyle(color: theme.colorScheme.error)),
                ],
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    OutlinedButton.icon(
                      key: const ValueKey<String>('notes-preview'),
                      onPressed: _busy ? null : _preview,
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Preview'),
                    ),
                    FilledButton.icon(
                      key: const ValueKey<String>('notes-save'),
                      onPressed: _busy ? null : _save,
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_alt),
                      label: const Text('Save the file'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Nothing is sent anywhere. Fic Tracker never posts your '
                  'notes or reviews to AO3.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}
