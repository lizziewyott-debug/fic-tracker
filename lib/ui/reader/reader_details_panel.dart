/// A small panel in the reader that shows the work's tags as chips.
///
/// A chip opens the library filtered to that tag, like the tags on the work
/// page. A long press, or a right click, opens the same menu: show works with
/// the tag, save it as a smart shelf, or hide it. Nothing here changes the work
/// or the story file.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/models/enums.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../tags/tag_actions.dart';

class ReaderDetailsPanel extends StatelessWidget {
  const ReaderDetailsPanel({super.key, required this.work});

  final Work work;

  /// Reads the work again, then opens the panel over the reader.
  static Future<void> open(BuildContext context, {required int workId}) async {
    Work? work;
    String? problem;
    try {
      work = await AppScope.of(context).workDao.findById(workId);
    } on Object catch (error) {
      problem = 'The library could not be read: $error';
    }
    if (!context.mounted) {
      return;
    }
    final Work? found = work;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) {
        // Escape closes the panel, and the sheet keeps its own focus so the
        // reader's keys do not turn pages behind it.
        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): () {
              Navigator.of(context).maybePop();
            },
          },
          child: Focus(
            autofocus: true,
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.6,
              maxChildSize: 0.92,
              builder: (BuildContext context, ScrollController scroll) {
                if (found == null) {
                  return ListView(
                    controller: scroll,
                    padding: const EdgeInsets.all(24),
                    children: <Widget>[
                      Text(problem ??
                          'This story is not in your library any more, so it '
                              'has no tags to show.'),
                    ],
                  );
                }
                return _PanelBody(work: found, scroll: scroll);
              },
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => _PanelBody(work: work);
}

class _PanelBody extends StatelessWidget {
  const _PanelBody({required this.work, this.scroll});

  final Work work;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<_TagGroup> groups = <_TagGroup>[
      _TagGroup('Fandoms', work.fandoms, Icons.public),
      _TagGroup('Relationships', work.relationships, Icons.favorite_border),
      _TagGroup(
        'Characters',
        _of(work, TagKind.character),
        Icons.person_outline,
      ),
      _TagGroup('Warnings', _of(work, TagKind.warning), Icons.warning_amber),
      _TagGroup('Rating', _of(work, TagKind.rating), Icons.star_border),
      _TagGroup(
        'Additional tags',
        _of(work, TagKind.freeform),
        Icons.label_outline,
      ),
      _TagGroup('Bookmark tags', work.bookmarkTags, Icons.bookmark_outline),
      _TagGroup('My labels', work.customLabels, Icons.sell_outlined),
      _TagGroup(
        'Mood and trope',
        <Tag>[
          ..._of(work, TagKind.mood),
          ..._of(work, TagKind.trope),
        ],
        Icons.theater_comedy_outlined,
      ),
    ];
    final List<_TagGroup> shown =
        groups.where((_TagGroup group) => group.tags.isNotEmpty).toList();

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            work.title,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'by ${work.authorLine}',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Text(
          work.currentChapter == null
              ? 'Not started yet'
              : 'Chapter ${work.currentChapter}',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          const Text('This work has no tags.')
        else
          for (final _TagGroup group in shown) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Row(
                children: <Widget>[
                  Icon(group.icon,
                      size: 15, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text(
                    group.label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final Tag tag in group.tags)
                  _TagChip(tag: tag, label: tag.name),
              ],
            ),
          ],
        const SizedBox(height: 18),
        Text(
          'Tap a tag to see every work with it. Hold it, or right-click it, to '
          'save a smart shelf or hide it.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  static List<Tag> _of(Work work, TagKind kind) =>
      work.tags.where((Tag tag) => tag.kind == kind).toList();
}

class _TagGroup {
  const _TagGroup(this.label, this.tags, this.icon);

  final String label;
  final List<Tag> tags;
  final IconData icon;
}

/// One tappable tag. Tap filters, hold or right-click opens the menu.
class _TagChip extends StatelessWidget {
  const _TagChip({required this.tag, required this.label});

  final Tag tag;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: '$label. Tap to show every work with this tag.',
      onTapHint: 'Show works with this tag',
      child: ExcludeSemantics(
        child: Material(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openLibraryForTag(context, label),
            onLongPress: () => showTagMenu(context, label),
            onSecondaryTapDown: (TapDownDetails details) =>
                showTagMenu(context, label),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 24),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      label,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurface),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.filter_alt_outlined,
                        size: 13, color: scheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
