/// Bookmark tag edits in one place: changes waiting for me, changes AO3 has
/// accepted, and a way to pick a bookmark to edit.
///
/// Nothing here deletes a bookmark, and nothing is sent to AO3 until the edit
/// screen's own "Save to AO3" button is pressed.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/tags/tag_edit_store.dart';
import 'bookmark_tag_edit_screen.dart';
import 'bookmark_tag_tools_screen.dart';

class BookmarkTagEditListScreen extends StatefulWidget {
  const BookmarkTagEditListScreen({super.key});

  @override
  State<BookmarkTagEditListScreen> createState() =>
      _BookmarkTagEditListScreenState();
}

class _BookmarkTagEditListScreenState extends State<BookmarkTagEditListScreen> {
  final TextEditingController _search = TextEditingController();
  bool _loading = true;
  String? _problem;

  List<PlannedTagEdit> _waiting = const <PlannedTagEdit>[];
  List<TagHistoryEntry> _history = const <TagHistoryEntry>[];
  List<Work> _bookmarked = const <Work>[];

  String _query = '';

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearch);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.removeListener(_onSearch);
    _search.dispose();
    super.dispose();
  }

  void _onSearch() {
    final String next = _search.text.trim().toLowerCase();
    if (next != _query) {
      setState(() => _query = next);
    }
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final List<PlannedTagEdit> waiting =
          await TagEditStore.fromAppDatabase(scope.database).waiting();
      final List<TagHistoryEntry> history =
          await TagEditStore.fromAppDatabase(scope.database).history();
      final List<Work> all = await scope.workDao.all();
      final List<Work> bookmarked = <Work>[
        for (final Work work in all)
          if (work.bookmarkId != null && work.bookmarkId!.trim().isNotEmpty)
            work,
      ]..sort((Work a, Work b) =>
          a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      if (!mounted) {
        return;
      }
      setState(() {
        _waiting = waiting;
        _history = history;
        _bookmarked = bookmarked;
        _loading = false;
        _problem = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _problem = describeProblem(error).message;
      });
    }
  }

  Future<void> _openEdit(Work work) async {
    await BookmarkTagEditScreen.open(context, <Work>[work]);
    if (mounted) {
      await _load();
    }
  }

  Future<void> _openWaiting(PlannedTagEdit edit) async {
    Work? match;
    for (final Work work in _bookmarked) {
      if ((edit.workId != null && work.id == edit.workId) ||
          work.bookmarkId == edit.bookmarkId) {
        match = work;
        break;
      }
    }
    if (match == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('tag.edits.not_found'))),
        );
      }
      return;
    }
    await _openEdit(match);
  }

  List<Work> get _filtered {
    if (_query.isEmpty) {
      return _bookmarked.take(50).toList(growable: false);
    }
    return _bookmarked
        .where((Work work) {
          if (work.title.toLowerCase().contains(_query)) {
            return true;
          }
          if (work.authors.any((dynamic author) =>
              '${author.name}'.toLowerCase().contains(_query))) {
            return true;
          }
          return work.bookmarkTags
              .any((Tag tag) => tag.name.toLowerCase().contains(_query));
        })
        .take(50)
        .toList(growable: false);
  }

  static String _names(List<String> names) =>
      names.isEmpty ? '-' : names.join(', ');

  String _when(DateTime at) => DateFormat.yMMMd().add_jm().format(at);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('tag.edits.title'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _problem != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                            tr('tag.edits.problem',
                                <String, String>{'value1': _problem!}),
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(tr('common.tryAgain')),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: FilledButton.icon(
                        key: const ValueKey<String>('tag-tools-open'),
                        onPressed: () async {
                          await Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (BuildContext _) =>
                                  const BookmarkTagToolsScreen(),
                            ),
                          );
                          if (mounted) {
                            await _load();
                          }
                        },
                        icon: const Icon(Icons.build_outlined),
                        label: Text(tr('tag.tools.open')),
                      ),
                    ),
                    _section(theme, tr('tag.edits.waiting')),
                    if (_waiting.isEmpty)
                      _note(theme, tr('tag.edits.waiting.none'))
                    else
                      for (final PlannedTagEdit edit in _waiting)
                        ListTile(
                          key: ValueKey<String>('tag-edit-waiting-${edit.id}'),
                          leading: Icon(
                            edit.state == TagEditState.failed
                                ? Icons.error_outline
                                : Icons.schedule,
                          ),
                          title: Text(edit.workTitle),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(tr('tag.edits.before', <String, String>{
                                'value1': _names(edit.before),
                              })),
                              Text(tr('tag.edits.after', <String, String>{
                                'value1': _names(edit.after),
                              })),
                              Text(tr('tag.edits.state.${edit.state.name}')),
                              if ((edit.error ?? '').trim().isNotEmpty)
                                Text(tr('tag.edits.failed', <String, String>{
                                  'value1': edit.error!.trim(),
                                })),
                            ],
                          ),
                          onTap: () => _openWaiting(edit),
                        ),
                    _section(theme, tr('tag.edits.pick')),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        key: const ValueKey<String>('tag-edits-search'),
                        controller: _search,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          labelText: tr('tag.edits.search_hint'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_filtered.isEmpty)
                      _note(theme, tr('tag.edits.none'))
                    else
                      for (final Work work in _filtered)
                        ListTile(
                          key: ValueKey<String>('tag-edit-work-${work.id}'),
                          title: Text(work.title),
                          subtitle: Text(_names(work.bookmarkTags
                              .map((Tag tag) => tag.name)
                              .toList(growable: false))),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () => _openEdit(work),
                        ),
                    _section(theme, tr('tag.edits.history')),
                    if (_history.isEmpty)
                      _note(theme, tr('tag.edits.history.none'))
                    else
                      for (final TagHistoryEntry entry in _history)
                        ListTile(
                          key: ValueKey<String>('tag-edit-history-${entry.id}'),
                          leading: Icon(entry.undone
                              ? Icons.undo
                              : Icons.check_circle_outline),
                          title: Row(
                            children: <Widget>[
                              Expanded(child: Text(entry.workTitle)),
                              if (entry.undone)
                                Chip(
                                  label: Text(tr('tag.edits.undone')),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(tr('tag.edits.before', <String, String>{
                                'value1': _names(entry.before),
                              })),
                              Text(tr('tag.edits.after', <String, String>{
                                'value1': _names(entry.after),
                              })),
                              Text(tr('tag.edits.saved_at', <String, String>{
                                'value1': _when(entry.savedAt),
                              })),
                            ],
                          ),
                        ),
                  ],
                ),
    );
  }

  Widget _section(ThemeData theme, String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
        child: Text(title, style: theme.textTheme.titleMedium),
      );

  Widget _note(ThemeData theme, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(
          text,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
}
