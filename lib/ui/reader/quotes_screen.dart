/// Every quote I saved, searchable, each one linking back to its story.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/reader/reader_store.dart';
import '../common/status_chip.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class QuotesScreen extends StatefulWidget {
  const QuotesScreen({super.key});

  @override
  State<QuotesScreen> createState() => _QuotesScreenState();
}

class _QuotesScreenState extends State<QuotesScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  List<ReaderMark> _quotes = const <ReaderMark>[];
  bool _loading = true;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _quotes.isEmpty) {
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final List<ReaderMark> quotes =
          await scope.readerStore.quotes(search: _search.text);
      if (!mounted) {
        return;
      }
      setState(() {
        _quotes = quotes;
        _loading = false;
        _error = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = tr('screen.reader.quotes.screen.your_quotes_could_not_be_read',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), _load);
  }

  Future<void> _editNote(ReaderMark quote) async {
    final AppScope scope = AppScope.of(context);
    final TextEditingController note =
        TextEditingController(text: quote.note ?? '');
    final bool? save = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.reader.quotes.screen.note_for_this_quote')),
        content: TextField(
          controller: note,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    final String value = note.text.trim();
    note.dispose();
    if (save != true || quote.id == null) {
      return;
    }
    await scope.readerStore
        .updateMarkNote(quote.id!, value.isEmpty ? null : value);
    await _load();
  }

  Future<void> _delete(ReaderMark quote) async {
    final AppScope scope = AppScope.of(context);
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.reader.quotes.screen.remove_this_quote')),
        content: Text(
          tr('screen.reader.quotes.screen.the_quote_and_its_note_are'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.reader.quotes.screen.remove')),
          ),
        ],
      ),
    );
    if (yes == true && quote.id != null) {
      await scope.readerStore.deleteMark(quote.id!);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.downloads.quotes'))),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _search,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                labelText: tr(
                    'screen.reader.quotes.screen.search_quotes_notes_or_story_titles'),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(child: _body(theme)),
        ],
      ),
    );
  }

  Widget _body(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return EmptyState(
        icon: Icons.error_outline,
        title: tr('screen.reader.quotes.screen.your_quotes_did_not_open'),
        message: _error!,
        action:
            FilledButton(onPressed: _load, child: Text(tr('common.tryAgain'))),
      );
    }
    if (_quotes.isEmpty) {
      return EmptyState(
        icon: Icons.format_quote,
        title: tr('screen.reader.quotes.screen.no_quotes_yet'),
        message:
            tr('screen.reader.quotes.screen.select_words_while_you_read_and'),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
      itemCount: _quotes.length,
      separatorBuilder: (BuildContext context, int index) =>
          const Divider(height: 12),
      itemBuilder: (BuildContext context, int index) {
        final ReaderMark quote = _quotes[index];
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SelectableText(
                  '“${quote.text}”',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontStyle: FontStyle.italic),
                ),
                if ((quote.note ?? '').isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(quote.note!, style: theme.textTheme.bodyMedium),
                ],
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (BuildContext context) =>
                                  WorkDetailScreen(workId: quote.workId),
                            ),
                          );
                          if (mounted) {
                            await _load();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            <String>[
                              quote.workTitle ??
                                  tr('screen.reader.quotes.screen.story'),
                              tr(
                                  'screen.reader.quotes.screen.chapter_value1',
                                  <String, String>{
                                    'value1': '${quote.chapterIndex + 1}'
                                  }),
                              if (quote.createdAt != null)
                                DateFormat.yMMMd().format(quote.createdAt!),
                            ].join(' · '),
                            style: theme.textTheme.bodySmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: tr('screen.reader.quotes.screen.quote_actions'),
                      onSelected: (String value) {
                        if (value == 'note') {
                          _editNote(quote);
                        } else {
                          _delete(quote);
                        }
                      },
                      itemBuilder: (BuildContext context) =>
                          <PopupMenuEntry<String>>[
                        PopupMenuItem<String>(
                          value: 'note',
                          child: Text(tr(
                              'screen.reader.quotes.screen.change_the_note')),
                        ),
                        PopupMenuItem<String>(
                          value: 'delete',
                          child: Text(tr(
                              'screen.reader.quotes.screen.remove_this_quote_15')),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
