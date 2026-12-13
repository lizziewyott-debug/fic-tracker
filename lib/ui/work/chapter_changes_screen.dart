/// What AO3 changed in a fic since the copy I downloaded.
///
/// The old file and the new file both stay in the downloads folder. This
/// screen only shows the difference: chapters added, changed or removed, with
/// the words that arrived and the words that left.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/downloads/chapter_change_store.dart';
import '../../core/downloads/chapter_diff.dart';
import '../../core/i18n/strings.dart';

class ChapterChangesScreen extends StatefulWidget {
  const ChapterChangesScreen({
    super.key,
    required this.workId,
    required this.workTitle,
  });

  final int workId;
  final String workTitle;

  static Future<void> open(
    BuildContext context, {
    required int workId,
    required String workTitle,
  }) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (BuildContext _) => ChapterChangesScreen(
          workId: workId,
          workTitle: workTitle,
        ),
      ));

  @override
  State<ChapterChangesScreen> createState() => _ChapterChangesScreenState();
}

class _ChapterChangesScreenState extends State<ChapterChangesScreen> {
  List<ChapterChange> _changes = const <ChapterChange>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<ChapterChange> changes =
        await ChapterChangeStore.fromAppDatabase(scope.database)
            .changesOf(widget.workId);
    if (!mounted) {
      return;
    }
    setState(() {
      _changes = changes;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int added = _changes
        .where((ChapterChange c) => c.kind == ChapterChangeKind.added)
        .length;
    final int changed = _changes
        .where((ChapterChange c) => c.kind == ChapterChangeKind.changed)
        .length;
    final int removed = _changes
        .where((ChapterChange c) => c.kind == ChapterChangeKind.removed)
        .length;

    return Scaffold(
      appBar: AppBar(
          title: Text(tr('screen.work.chapter.changes.screen.what_changed'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _changes.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(Icons.check_circle_outline, size: 40),
                        const SizedBox(height: 12),
                        Text(
                          tr('screen.work.chapter.changes.screen.nothing_changed_in_this_fic_since'),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr('screen.work.chapter.changes.screen.comparison_is_made_the_next_time'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: <Widget>[
                    Text(widget.workTitle, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 6),
                    Text(
                      tr('screen.work.chapter.changes.screen.compared_with_the_copy_you_had'),
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: <Widget>[
                        if (added > 0)
                          Chip(
                            avatar: const Icon(Icons.add, size: 18),
                            label: Text(tr(
                                'screen.work.chapter.changes.screen.value1_added',
                                <String, String>{'value1': '$added'})),
                          ),
                        if (changed > 0)
                          Chip(
                            avatar: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(tr(
                                'screen.work.chapter.changes.screen.value1_changed',
                                <String, String>{'value1': '$changed'})),
                          ),
                        if (removed > 0)
                          Chip(
                            avatar: const Icon(Icons.remove, size: 18),
                            label: Text(tr(
                                'screen.work.chapter.changes.screen.value1_removed',
                                <String, String>{'value1': '$removed'})),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final ChapterChange change in _changes)
                      _ChangeTile(change: change),
                  ],
                ),
    );
  }
}

class _ChangeTile extends StatelessWidget {
  const _ChangeTile({required this.change});

  final ChapterChange change;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final (IconData icon, String label, Color colour) = switch (change.kind) {
      ChapterChangeKind.added => (
          Icons.add_circle_outline,
          tr('screen.work.chapter.changes.screen.added'),
          theme.colorScheme.primary,
        ),
      ChapterChangeKind.changed => (
          Icons.edit_outlined,
          tr('screen.work.chapter.changes.screen.changed'),
          theme.colorScheme.tertiary,
        ),
      ChapterChangeKind.removed => (
          Icons.remove_circle_outline,
          tr('screen.work.chapter.changes.screen.removed'),
          theme.colorScheme.error,
        ),
    };
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ExpansionTile(
        leading: Icon(icon, color: colour),
        title: Text(change.title),
        subtitle: Text(
          tr(
              'screen.work.chapter.changes.screen.chapter_value1_value2',
              <String, String>{
                'value1': '${change.index + 1}',
                'value2': label
              }),
          style: theme.textTheme.bodySmall,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (change.kind == ChapterChangeKind.changed)
            _WordDiff(
                oldText: change.oldText ?? '', newText: change.newText ?? '')
          else ...<Widget>[
            Text(
              change.kind == ChapterChangeKind.added
                  ? tr('screen.work.chapter.changes.screen.this_chapter_is_new')
                  : tr(
                      'screen.work.chapter.changes.screen.this_chapter_is_no_longer_in'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              _shorten(
                change.kind == ChapterChangeKind.added
                    ? (change.newText ?? '')
                    : (change.oldText ?? ''),
              ),
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ],
      ),
    );
  }

  static String _shorten(String text) {
    final String clean = text.trim();
    if (clean.length <= 1200) {
      return clean;
    }
    return '${clean.substring(0, 1200)}…';
  }
}

class _WordDiff extends StatelessWidget {
  const _WordDiff({required this.oldText, required this.newText});

  final String oldText;
  final String newText;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<DiffPiece> pieces = wordDiff(oldText, newText);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr('screen.work.chapter.changes.screen.words_that_left_are_struck_through'),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        SelectableText.rich(
          TextSpan(
            children: <InlineSpan>[
              for (final DiffPiece piece in pieces)
                TextSpan(
                  text: tr('screen.work.chapter.changes.screen.value1',
                      <String, String>{'value1': piece.text}),
                  style: switch (piece.kind) {
                    DiffKind.same => theme.textTheme.bodyMedium,
                    DiffKind.added => theme.textTheme.bodyMedium?.copyWith(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    DiffKind.removed => theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                        decoration: TextDecoration.lineThrough,
                      ),
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}
