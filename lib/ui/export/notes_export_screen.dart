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
import '../../core/i18n/strings.dart';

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
        setState(() => _message = tr(
            'screen.export.notes.export.screen.the_preview_could_not_be_made',
            <String, String>{'value1': describeProblem(error).message}));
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
        title: Text(tr('screen.export.notes.export.screen.the_file_so_far')),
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
            child: Text(tr('common.close')),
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
          tr('screen.export.notes.export.screen.there_is_nothing_in_this_choice'),
          tr('screen.export.notes.export.screen.no_highlights_notes_or_reviews_are'));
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
        chosen == null
            ? tr('screen.export.notes.export.screen.no_file_was_saved')
            : tr('screen.export.notes.export.screen.the_file_was_saved'),
        chosen == null
            ? tr(
                'screen.export.notes.export.screen.nothing_was_written_you_can_try')
            : tr(
                'screen.export.notes.export.screen.value1_fics_value2_highlights_value3_notes',
                <String, String>{
                    'value1': '${result.counts.fics}',
                    'value2': '${result.counts.highlights}',
                    'value3': '${result.counts.notes}',
                    'value4': '${result.counts.reviews}'
                  }),
      );
    } on Object catch (error) {
      if (mounted) {
        await _say(
            tr('screen.export.notes.export.screen.the_file_could_not_be_saved'),
            tr('screen.export.notes.export.screen.this_device_would_not_open_save',
                <String, String>{'value1': describeProblem(error).message}));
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
            child: Text(tr('screen.export.notes.export.screen.ok')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(tr(
              'screen.export.notes.export.screen.export_notes_and_highlights'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: <Widget>[
                Text(
                  tr('screen.export.notes.export.screen.your_own_words_as_file_you'),
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                Text(tr('screen.export.notes.export.screen.what_to_include'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                SegmentedButton<NotesExportScope>(
                  segments: <ButtonSegment<NotesExportScope>>[
                    ButtonSegment<NotesExportScope>(
                      value: NotesExportScope.everything,
                      label: Text(
                          tr('screen.export.notes.export.screen.everything')),
                      icon: const Icon(Icons.library_books_outlined),
                    ),
                    ButtonSegment<NotesExportScope>(
                      value: NotesExportScope.shelf,
                      label: Text(
                          tr('screen.export.notes.export.screen.one_shelf')),
                      icon: const Icon(Icons.collections_bookmark_outlined),
                      enabled: _shelves.isNotEmpty,
                    ),
                    if (widget.workId != null)
                      ButtonSegment<NotesExportScope>(
                        value: NotesExportScope.fic,
                        label: Text(
                            tr('screen.export.notes.export.screen.this_fic')),
                        icon: const Icon(Icons.menu_book_outlined),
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
                    decoration: InputDecoration(
                        labelText:
                            tr('screen.export.notes.export.screen.shelf')),
                    items: <DropdownMenuItem<int>>[
                      for (final Shelf shelf in _shelves)
                        DropdownMenuItem<int>(
                          value: shelf.id,
                          child: Text(tr(
                              'screen.export.notes.export.screen.value1_value2',
                              <String, String>{
                                'value1': shelf.name,
                                'value2': '${shelf.count}'
                              })),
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
                Text(tr('screen.export.notes.export.screen.private_things'),
                    style: theme.textTheme.titleMedium),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _privateNotes,
                  onChanged: (bool value) =>
                      setState(() => _privateNotes = value),
                  title: Text(
                      tr('screen.export.notes.export.screen.include_my_notes')),
                  subtitle: Text(
                    tr('screen.export.notes.export.screen.your_notes_on_fic_are_private'),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _reviews,
                  onChanged: (bool value) => setState(() => _reviews = value),
                  title: Text(tr(
                      'screen.export.notes.export.screen.include_my_reviews')),
                  subtitle: Text(
                    tr('screen.export.notes.export.screen.your_verdict_what_you_liked_and'),
                  ),
                ),
                const SizedBox(height: 16),
                Text(tr('screen.export.notes.export.screen.file_kind'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                SegmentedButton<NotesExportFormat>(
                  segments: <ButtonSegment<NotesExportFormat>>[
                    ButtonSegment<NotesExportFormat>(
                      value: NotesExportFormat.markdown,
                      label: Text(
                          tr('screen.export.notes.export.screen.markdown')),
                      icon: const Icon(Icons.description_outlined),
                    ),
                    ButtonSegment<NotesExportFormat>(
                      value: NotesExportFormat.csv,
                      label: Text(tr('screen.export.notes.export.screen.csv')),
                      icon: const Icon(Icons.table_chart_outlined),
                    ),
                  ],
                  selected: <NotesExportFormat>{_format},
                  onSelectionChanged: (Set<NotesExportFormat> picked) =>
                      setState(() => _format = picked.first),
                ),
                const SizedBox(height: 10),
                Text(
                  _format == NotesExportFormat.markdown
                      ? tr(
                          'screen.export.notes.export.screen.markdown_opens_in_any_text_app')
                      : tr(
                          'screen.export.notes.export.screen.csv_opens_in_spreadsheet_one_row'),
                  style: theme.textTheme.bodySmall,
                ),
                if (_result != null &&
                    _scope != NotesExportScope.fic) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    tr(
                        'screen.export.notes.export.screen.last_preview_value1_fics_value2_highlights',
                        <String, String>{
                          'value1': '${_result!.counts.fics}',
                          'value2': '${_result!.counts.highlights}',
                          'value3': '${_result!.counts.notes}',
                          'value4': '${_result!.counts.reviews}'
                        }),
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
                      label:
                          Text(tr('screen.export.notes.export.screen.preview')),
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
                      label: Text(tr(
                          'screen.export.notes.export.screen.save_the_file')),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  tr('screen.export.notes.export.screen.nothing_is_sent_anywhere_fic_tracker'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}
