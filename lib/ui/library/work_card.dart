/// One work shown as a touch-friendly card, for phones and tablets.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/library/library_display.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import '../../theme/status_colors.dart';
import '../common/status_chip.dart';
import '../../core/i18n/strings.dart';

class WorkCard extends StatelessWidget {
  const WorkCard({
    super.key,
    required this.work,
    required this.onTap,
    this.selected = false,
    this.bulkSelected = false,
    this.onLongPress,
    this.extra = const <(String, String)>[],
    this.goneFromAo3 = false,
    this.rowSize = LibraryRowSize.roomy,
  });

  final Work work;
  final VoidCallback onTap;
  final bool selected;

  /// True when this work is ticked for a bulk change.
  final bool bulkSelected;

  /// Hold this card to tick it for a bulk change.
  final VoidCallback? onLongPress;

  /// The columns I chose, as a label and its value.
  final List<(String, String)> extra;

  /// True when the last check found that AO3 no longer shows this work.
  final bool goneFromAo3;

  /// Compact cards use less padding and leave out the extra column line.
  final LibraryRowSize rowSize;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final StatusColors colors = statusColorsFor(palette);
    final List<Tag> fandoms = work.fandoms;

    return Semantics(
      button: true,
      selected: selected,
      label: describeWorkForScreenReader(work, goneFromAo3: goneFromAo3),
      onTap: onTap,
      onLongPress: onLongPress,
      child: ExcludeSemantics(
        child: Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: (selected || bulkSelected)
                      ? palette.primary
                      : palette.border,
                  width: (selected || bulkSelected) ? 2 : 1,
                ),
              ),
              padding: rowSize == LibraryRowSize.compact
                  ? const EdgeInsets.fromLTRB(10, 7, 10, 7)
                  : const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          work.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: palette.text,
                          ),
                        ),
                      ),
                      if (work.isFavorite) ...<Widget>[
                        const SizedBox(width: 6),
                        Icon(Icons.favorite,
                            size: 16, color: colors.priorityHigh),
                      ],
                    ],
                  ),
                  SizedBox(height: rowSize == LibraryRowSize.compact ? 0 : 2),
                  Text(
                    tr('screen.reader.reader.details.panel.by_value1',
                        <String, String>{'value1': work.authorLine}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: palette.mutedText),
                  ),
                  SizedBox(height: rowSize == LibraryRowSize.compact ? 4 : 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      StatusChip.readingStatus(context, work.readingStatus),
                      if (work.personalRating != null)
                        StatusChip.rating(context, work.personalRating),
                      if (work.isDownloaded)
                        TagPill(
                            label: work.downloadFormat?.label ??
                                tr('screen.library.library.screen.downloaded')),
                      for (final Tag fandom in fandoms.take(2))
                        TagPill(label: fandom.name),
                      if (fandoms.length > 2)
                        TagPill(
                            label: tr(
                                'screen.library.work.card.value1_fandoms',
                                <String, String>{
                              'value1': '${fandoms.length - 2}'
                            })),
                    ],
                  ),
                  SizedBox(height: rowSize == LibraryRowSize.compact ? 4 : 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      _Meta(
                        icon: Icons.text_snippet_outlined,
                        label: work.wordCount == null
                            ? tr('screen.library.work.card.length_unknown')
                            : tr(
                                'screen.reader.reader.screen.value1_words',
                                <String, String>{
                                    'value1': _thousands(work.wordCount!)
                                  }),
                        color: palette.mutedText,
                      ),
                      if (work.chapterLabel.isNotEmpty)
                        _Meta(
                          icon: Icons.menu_book_outlined,
                          label: tr('screen.library.work.card.value1_chapters',
                              <String, String>{'value1': work.chapterLabel}),
                          color: palette.mutedText,
                        ),
                      if (work.lastUpdated != null)
                        _Meta(
                          icon: Icons.update,
                          label: DateFormat.yMMMd().format(work.lastUpdated!),
                          color: palette.mutedText,
                        ),
                      if (work.bookmarkTags.isNotEmpty)
                        _Meta(
                          icon: Icons.bookmarks_outlined,
                          label: tr(
                            'screen.library.work.card.my_bookmark_tags_value1',
                            <String, String>{
                              'value1': work.bookmarkTags
                                  .take(3)
                                  .map((Tag t) => t.name)
                                  .join(', '),
                            },
                          ),
                          color: palette.primary,
                        ),
                    ],
                  ),
                  if (work.isDeletedOnAo3 ||
                      work.isHidden ||
                      goneFromAo3) ...<Widget>[
                    const SizedBox(height: 8),
                    if (work.isDeletedOnAo3 || goneFromAo3)
                      WorkFlag(
                        label: goneFromAo3
                            ? tr(
                                'screen.author.author.catalog.screen.gone_from_ao3')
                            : tr(
                                'screen.work.work.detail.screen.removed_on_ao3'),
                        color: colors.dropped,
                        icon: Icons.link_off,
                      ),
                    if (work.isHidden)
                      WorkFlag(
                        label: tr('screen.library.work.card.hidden'),
                        color: palette.mutedText,
                        icon: Icons.visibility_off_outlined,
                      ),
                  ],
                  if (bulkSelected) ...<Widget>[
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Icon(Icons.check_circle,
                            size: 16, color: palette.primary),
                        const SizedBox(width: 4),
                        Text(tr('screen.library.work.card.ticked_for_bulk_change'),
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: palette.primary)),
                      ],
                    ),
                  ],
                  if (extra.isNotEmpty &&
                      rowSize == LibraryRowSize.roomy) ...<Widget>[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: <Widget>[
                        for (final (String, String) pair in extra)
                          Text(
                            tr(
                                'screen.common.report.widgets.value1_value2',
                                <String, String>{
                                  'value1': pair.$1,
                                  'value2': pair.$2
                                }),
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: palette.mutedText),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _thousands(int value) =>
      NumberFormat.decimalPattern().format(value);
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: color),
          ),
        ),
      ],
    );
  }
}

/// A plain sentence for a screen reader, with no colour-only information.
String describeWorkForScreenReader(Work work, {bool goneFromAo3 = false}) {
  final String rating = work.personalRating == null
      ? tr('screen.library.work.card.no_rating')
      : tr('screen.library.work.card.rated_value1_of',
          <String, String>{'value1': '${work.personalRating}'});
  final String length = work.wordCount == null
      ? tr('screen.library.work.card.length_unknown_9')
      : tr('screen.reader.reader.screen.value1_words',
          <String, String>{'value1': '${work.wordCount}'});
  final String chapters = work.chapterLabel.isEmpty
      ? ''
      : tr('screen.library.work.card.value1_chapters_11',
          <String, String>{'value1': work.chapterLabel});
  final String favorite =
      work.isFavorite ? tr('screen.library.work.card.favourite') : '';
  final String removed = work.isDeletedOnAo3
      ? tr('screen.library.work.card.removed_on_ao3')
      : goneFromAo3
          ? tr('screen.library.work.card.gone_from_ao3')
          : '';
  return tr(
      'screen.library.work.card.value1_by_value2_value3_value4_value5',
      <String, String>{
        'value1': work.title,
        'value2': work.authorLine,
        'value3': work.readingStatus.label,
        'value4': length,
        'value5': chapters,
        'value6': rating,
        'value7': favorite,
        'value8': removed
      });
}
