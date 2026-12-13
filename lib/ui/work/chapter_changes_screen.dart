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
      appBar: AppBar(title: const Text('What changed')),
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
                        const Text(
                          'Nothing changed in this fic since your last '
                          'download.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'A comparison is made the next time you download a '
                          'new copy.',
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
                      'Compared with the copy you had. The old file is still '
                      'in your downloads folder.',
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
                            label: Text('$added added'),
                          ),
                        if (changed > 0)
                          Chip(
                            avatar: const Icon(Icons.edit_outlined, size: 18),
                            label: Text('$changed changed'),
                          ),
                        if (removed > 0)
                          Chip(
                            avatar: const Icon(Icons.remove, size: 18),
                            label: Text('$removed removed'),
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
          'Added',
          theme.colorScheme.primary,
        ),
      ChapterChangeKind.changed => (
          Icons.edit_outlined,
          'Changed',
          theme.colorScheme.tertiary,
        ),
      ChapterChangeKind.removed => (
          Icons.remove_circle_outline,
          'Removed',
          theme.colorScheme.error,
        ),
    };
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ExpansionTile(
        leading: Icon(icon, color: colour),
        title: Text(change.title),
        subtitle: Text(
          'Chapter ${change.index + 1} · $label',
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
                  ? 'This chapter is new.'
                  : 'This chapter is no longer in the new copy.',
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
          'Words that left are struck through; words that arrived are '
          'highlighted.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        SelectableText.rich(
          TextSpan(
            children: <InlineSpan>[
              for (final DiffPiece piece in pieces)
                TextSpan(
                  text: '${piece.text} ',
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
