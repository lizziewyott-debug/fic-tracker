/// The Stage 3 tag tools in one place: rename a tag everywhere, cleanup
/// suggestions, tag usage, saved presets, and the tag history with Undo.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/safety/activity_log.dart';
import '../../core/tags/tag_batch_service.dart';
import '../../core/tags/tag_batch_store.dart';
import '../../core/tags/tag_edit_store.dart';
import 'tag_cleanup_screen.dart';
import 'tag_presets_screen.dart';
import 'tag_rename_screen.dart';
import 'tag_usage_screen.dart';

class BookmarkTagToolsScreen extends StatefulWidget {
  const BookmarkTagToolsScreen({super.key});

  @override
  State<BookmarkTagToolsScreen> createState() => _BookmarkTagToolsScreenState();
}

class _BookmarkTagToolsScreenState extends State<BookmarkTagToolsScreen> {
  List<TagHistoryEntry> _ao3History = const <TagHistoryEntry>[];
  List<TagLocalHistoryEntry> _localHistory = const <TagLocalHistoryEntry>[];
  bool _loading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final List<TagHistoryEntry> ao3 =
          await TagEditStore.fromAppDatabase(scope.database).history(limit: 15);
      final List<TagLocalHistoryEntry> local =
          await TagLocalHistoryStore.fromAppDatabase(scope.database)
              .history(limit: 15);
      if (!mounted) {
        return;
      }
      setState(() {
        _ao3History = ao3;
        _localHistory = local;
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

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (BuildContext _) => screen),
    );
    if (mounted) {
      await _load();
    }
  }

  Future<void> _undoLocal(TagLocalHistoryEntry entry) async {
    final AppScope scope = AppScope.of(context);
    try {
      await TagLocalTagService(
        workDao: scope.workDao,
        history: TagLocalHistoryStore.fromAppDatabase(scope.database),
        activityLog: ActivityLog(rootFolder: scope.rootFolder),
      ).undoBatch(entry.batchId);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(tr('tag.tools.undo_failed',
                  <String, String>{'value1': describeProblem(error).message}))),
        );
      }
      return;
    }
    if (!mounted) {
      return;
    }
    scope.libraryRevision.value++;
    await _load();
  }

  Future<void> _undoAo3(TagHistoryEntry entry) async {
    final AppScope scope = AppScope.of(context);
    try {
      final TagEditStore store = TagEditStore.fromAppDatabase(scope.database);
      await store.undo(entry);
      try {
        await ActivityLog(rootFolder: scope.rootFolder).add(
          kind: ActivityKind.tagEdit,
          action: tr('tag.tools.activity.undo_ready'),
          summary: entry.workTitle,
        );
      } on Object {
        // The waiting change is the important part.
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(tr('tag.tools.undo_failed',
                  <String, String>{'value1': describeProblem(error).message}))),
        );
      }
      return;
    }
    if (!mounted) {
      return;
    }
    await _load();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('tag.tools.undo_ready_message'))),
    );
  }

  String _names(List<String> names) => names.isEmpty ? '-' : names.join(', ');

  String _when(DateTime at) => DateFormat.yMMMd().add_jm().format(at);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('tag.tools.title'))),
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
                            tr('tag.tools.problem',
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
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: <Widget>[
                    Text(
                      tr('tag.tools.intro'),
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    _tool(
                      theme,
                      key: const ValueKey<String>('tag-tools-rename'),
                      icon: Icons.drive_file_rename_outline,
                      title: tr('tag.tools.rename.title'),
                      subtitle: tr('tag.tools.rename.subtitle'),
                      onTap: () => _open(const TagRenameScreen()),
                    ),
                    _tool(
                      theme,
                      key: const ValueKey<String>('tag-tools-cleanup'),
                      icon: Icons.cleaning_services_outlined,
                      title: tr('tag.tools.cleanup.title'),
                      subtitle: tr('tag.tools.cleanup.subtitle'),
                      onTap: () => _open(const TagCleanupScreen()),
                    ),
                    _tool(
                      theme,
                      key: const ValueKey<String>('tag-tools-usage'),
                      icon: Icons.bar_chart,
                      title: tr('tag.tools.usage.title'),
                      subtitle: tr('tag.tools.usage.subtitle'),
                      onTap: () => _open(const TagUsageScreen()),
                    ),
                    _tool(
                      theme,
                      key: const ValueKey<String>('tag-tools-presets'),
                      icon: Icons.bookmark_add_outlined,
                      title: tr('tag.tools.presets.title'),
                      subtitle: tr('tag.tools.presets.subtitle'),
                      onTap: () => _open(const TagPresetsScreen()),
                    ),
                    const SizedBox(height: 20),
                    Text(tr('tag.tools.history_title'),
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      tr('tag.tools.history_intro'),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    if (_ao3History.isEmpty && _localHistory.isEmpty)
                      Text(
                        tr('tag.tools.history_none'),
                        key: const ValueKey<String>('tag-tools-history-none'),
                        style: theme.textTheme.bodyMedium,
                      ),
                    for (final TagHistoryEntry entry in _ao3History)
                      ListTile(
                        key: ValueKey<String>(
                            'tag-tools-history-ao3-${entry.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(entry.undone
                            ? Icons.undo
                            : Icons.cloud_done_outlined),
                        title: Text(entry.workTitle),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(tr('tag.batch.before', <String, String>{
                              'value1': _names(entry.before),
                            })),
                            Text(tr('tag.batch.after', <String, String>{
                              'value1': _names(entry.after),
                            })),
                            Text(
                              entry.undone
                                  ? tr('tag.edits.undone')
                                  : tr(
                                      'tag.tools.history_ao3_at',
                                      <String, String>{
                                          'value1': _when(entry.savedAt),
                                        }),
                            ),
                          ],
                        ),
                        trailing: entry.undone
                            ? null
                            : TextButton(
                                key: ValueKey<String>(
                                    'tag-tools-ao3-undo-${entry.id}'),
                                onPressed: () => _undoAo3(entry),
                                child: Text(tr('tag.batch.undo')),
                              ),
                      ),
                    for (final TagLocalHistoryEntry entry in _localHistory)
                      ListTile(
                        key: ValueKey<String>(
                            'tag-tools-history-local-${entry.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(entry.undone
                            ? Icons.undo
                            : Icons.edit_note_outlined),
                        title: Text(entry.workTitle),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            if (entry.action.isNotEmpty) Text(entry.action),
                            Text(tr('tag.batch.before', <String, String>{
                              'value1': _names(entry.before),
                            })),
                            Text(tr('tag.batch.after', <String, String>{
                              'value1': _names(entry.after),
                            })),
                            Text(
                              entry.undone
                                  ? tr('tag.edits.undone')
                                  : tr(
                                      'tag.tools.history_app_only_at',
                                      <String, String>{
                                          'value1': _when(entry.at),
                                        }),
                            ),
                          ],
                        ),
                        trailing: entry.undone
                            ? null
                            : TextButton(
                                key: ValueKey<String>(
                                    'tag-tools-local-undo-${entry.id}'),
                                onPressed: () => _undoLocal(entry),
                                child: Text(tr('tag.batch.undo')),
                              ),
                      ),
                  ],
                ),
    );
  }

  Widget _tool(
    ThemeData theme, {
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        key: key,
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
