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
import '../../core/i18n/strings.dart';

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
      problem = tr(
          'screen.reader.reader.details.panel.the_library_could_not_be_read',
          <String, String>{'value1': describeProblem(error).message});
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
                          tr('screen.reader.reader.details.panel.this_story_is_not_in_your')),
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
      _TagGroup(tr('screen.reader.reader.details.panel.fandoms'), work.fandoms,
          Icons.public),
      _TagGroup(tr('screen.reader.reader.details.panel.relationships'),
          work.relationships, Icons.favorite_border),
      _TagGroup(
        tr('screen.reader.reader.details.panel.characters'),
        _of(work, TagKind.character),
        Icons.person_outline,
      ),
      _TagGroup(tr('screen.reader.reader.details.panel.warnings'),
          _of(work, TagKind.warning), Icons.warning_amber),
      _TagGroup(tr('screen.reader.reader.details.panel.rating'),
          _of(work, TagKind.rating), Icons.star_border),
      _TagGroup(
        tr('screen.reader.reader.details.panel.additional_tags'),
        _of(work, TagKind.freeform),
        Icons.label_outline,
      ),
      _TagGroup(tr('screen.reader.reader.details.panel.bookmark_tags'),
          work.bookmarkTags, Icons.bookmark_outline,
          bookmark: true),
      _TagGroup(tr('screen.reader.reader.details.panel.my_labels'),
          work.customLabels, Icons.sell_outlined),
      _TagGroup(
        tr('screen.reader.reader.details.panel.mood_and_trope'),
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
          tr('screen.reader.reader.details.panel.by_value1',
              <String, String>{'value1': work.authorLine}),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Text(
          work.currentChapter == null
              ? tr('screen.reader.reader.details.panel.not_started_yet')
              : tr('screen.reader.reader.details.panel.chapter_value1',
                  <String, String>{'value1': '${work.currentChapter}'}),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          Text(tr('screen.reader.reader.details.panel.this_fic_has_no_tags'))
        else
          for (final _TagGroup group in shown) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Row(
                children: <Widget>[
                  Icon(group.icon,
                      size: 15, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      group.label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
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
                  _TagChip(
                    tag: tag,
                    label: tag.name,
                    bookmark: group.bookmark,
                  ),
              ],
            ),
          ],
        const SizedBox(height: 18),
        Text(
          tr('screen.reader.reader.details.panel.tap_tag_to_see_every_fic'),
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
  const _TagGroup(this.label, this.tags, this.icon, {this.bookmark = false});

  final String label;
  final List<Tag> tags;
  final IconData icon;
  final bool bookmark;
}

/// One tappable tag. Tap filters, hold or right-click opens the menu.
class _TagChip extends StatelessWidget {
  const _TagChip({
    required this.tag,
    required this.label,
    this.bookmark = false,
  });

  final Tag tag;
  final String label;
  final bool bookmark;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: tr(
          'screen.reader.reader.details.panel.value1_tap_to_show_every_fic',
          <String, String>{'value1': label}),
      onTap: () => openLibraryForTag(context, label, bookmark: bookmark),
      onLongPress: () => showTagMenu(context, label, bookmark: bookmark),
      onTapHint:
          tr('screen.reader.reader.details.panel.show_fics_with_this_tag'),
      child: ExcludeSemantics(
        child: Material(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openLibraryForTag(context, label, bookmark: bookmark),
            onLongPress: () => showTagMenu(context, label, bookmark: bookmark),
            onSecondaryTapDown: (TapDownDetails details) =>
                showTagMenu(context, label, bookmark: bookmark),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 24),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  runSpacing: 2,
                  children: <Widget>[
                    Text(
                      label,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurface),
                    ),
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
