/// Every quote I saved, searchable, each one linking back to its story.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/reader/reader_store.dart';
import '../common/status_chip.dart';
import '../work/work_detail_screen.dart';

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
        _error = 'Your quotes could not be read: $error';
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
        title: const Text('Note for this quote'),
        content: TextField(
          controller: note,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save'),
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
        title: const Text('Remove this quote?'),
        content: const Text(
          'The quote and its note are removed from your collection. The story '
          'file is not changed, and nothing goes to AO3.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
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
      appBar: AppBar(title: const Text('My quotes')),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _search,
              onChanged: _onSearchChanged,
              decoration: const InputDecoration(
                labelText: 'Search quotes, notes or story titles',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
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
        title: 'Your quotes did not open',
        message: _error!,
        action: FilledButton(onPressed: _load, child: const Text('Try again')),
      );
    }
    if (_quotes.isEmpty) {
      return const EmptyState(
        icon: Icons.format_quote,
        title: 'No quotes yet',
        message: 'Select words while you read and save them with a note. They '
            'all appear here, and each one goes back to its story.',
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
                              quote.workTitle ?? 'Story',
                              'chapter ${quote.chapterIndex + 1}',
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
                      tooltip: 'Quote actions',
                      onSelected: (String value) {
                        if (value == 'note') {
                          _editNote(quote);
                        } else {
                          _delete(quote);
                        }
                      },
                      itemBuilder: (BuildContext context) =>
                          const <PopupMenuEntry<String>>[
                        PopupMenuItem<String>(
                          value: 'note',
                          child: Text('Change the note'),
                        ),
                        PopupMenuItem<String>(
                          value: 'delete',
                          child: Text('Remove this quote'),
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
