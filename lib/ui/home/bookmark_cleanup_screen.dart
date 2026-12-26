/// Bookmark cleanup: fics I saved long ago and never started, and fics I
/// stopped reading a while ago. This screen only helps me look. It never
/// removes a bookmark, here or on AO3.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work.dart';
import '../../core/org/org_store.dart';
import 'home_common.dart';

class BookmarkCleanupScreen extends StatefulWidget {
  const BookmarkCleanupScreen({super.key});

  @override
  State<BookmarkCleanupScreen> createState() => _BookmarkCleanupScreenState();
}

class _BookmarkCleanupScreenState extends State<BookmarkCleanupScreen> {
  bool _loading = true;
  String? _error;
  List<Work> _sitting = const <Work>[];
  List<Work> _stale = const <Work>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _sitting.isEmpty && _stale.isEmpty && _error == null) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final OrgStore store = OrgStore(scope.database, scope.workDao);
      final List<Work> sitting = await store.sittingUnread(months: 12);
      final List<Work> stale = await store.staleInProgress(months: 6);
      if (!mounted) {
        return;
      }
      setState(() {
        _sitting = sitting;
        _stale = stale;
        _loading = false;
        _error = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = describeProblem(error).message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('home.cleanup.title'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(tr('home.cleanup.load_failed',
                        <String, String>{'value1': _error!})),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: <Widget>[
                    Text(tr('home.cleanup.intro'),
                        style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 8),
                    Text(
                      tr('home.cleanup.never_delete'),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.primary),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      tr('home.cleanup.sitting_title',
                          <String, String>{'value1': '${_sitting.length}'}),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(tr('home.cleanup.sitting_note'),
                        style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    if (_sitting.isEmpty)
                      HomeEmpty(text: tr('home.cleanup.sitting_empty'))
                    else
                      for (final Work work in _sitting)
                        _CleanupRow(work: work, onChanged: _load),
                    const SizedBox(height: 18),
                    Text(
                      tr('home.cleanup.stale_title',
                          <String, String>{'value1': '${_stale.length}'}),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(tr('home.cleanup.stale_note'),
                        style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    if (_stale.isEmpty)
                      HomeEmpty(text: tr('home.cleanup.stale_empty'))
                    else
                      for (final Work work in _stale)
                        _CleanupRow(work: work, onChanged: _load),
                  ],
                ),
    );
  }
}

class _CleanupRow extends StatelessWidget {
  const _CleanupRow({required this.work, required this.onChanged});

  final Work work;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    return HomeWorkLine(
      work: work,
      onTap: () => openHomeWork(context, work),
      subtitle: tr('home.cleanup.added', <String, String>{
        'value1': timeAgo(work.bookmarkedAt ?? work.createdAt),
      }),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            key: ValueKey<String>('cleanup-add-upnext-${work.id}'),
            tooltip: tr('home.up_next.add'),
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              await homeAddToUpNext(context, work);
              await onChanged();
            },
            icon: const Icon(Icons.playlist_add),
          ),
          IconButton(
            key: ValueKey<String>('cleanup-copy-link-${work.id}'),
            tooltip: tr('home.fic.copy_ao3_link'),
            visualDensity: VisualDensity.compact,
            onPressed: () => copyAo3Link(context, work),
            icon: const Icon(Icons.link),
          ),
        ],
      ),
    );
  }
}
