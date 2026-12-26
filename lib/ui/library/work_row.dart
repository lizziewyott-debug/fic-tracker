/// One work shown as a compact table row, for wide windows on Windows.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/library/library_display.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import '../../theme/status_colors.dart';
import '../common/status_chip.dart';
import 'work_card.dart';
import '../../core/i18n/strings.dart';

/// Column layout shared by the header and the rows.
class LibraryColumns {
  const LibraryColumns._();

  static const int title = 5;
  static const int author = 3;
  static const int words = 2;
  static const int status = 3;
  static const int rating = 2;
  static const int updated = 3;
}

class LibraryTableHeader extends StatelessWidget {
  const LibraryTableHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final TextStyle? style = theme.textTheme.labelMedium?.copyWith(
      color: palette.mutedText,
      fontWeight: FontWeight.w700,
    );
    Widget head(String text, {TextAlign align = TextAlign.start}) {
      return Text(text,
          style: style, textAlign: align, overflow: TextOverflow.ellipsis);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: palette.surfaceAlt,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
              flex: LibraryColumns.title,
              child: head(tr('screen.work.work.edit.screen.title'))),
          Expanded(
              flex: LibraryColumns.author,
              child: head(tr('screen.work.work.detail.screen.author'))),
          Expanded(
            flex: LibraryColumns.words,
            child: head(tr('screen.browse.tag.page.screen.words'),
                align: TextAlign.right),
          ),
          Expanded(
              flex: LibraryColumns.status,
              child: head(tr('screen.library.work.row.status'))),
          Expanded(
              flex: LibraryColumns.rating,
              child: head(tr('screen.bulk.bulk.bar.my_rating'))),
          Expanded(
              flex: LibraryColumns.updated,
              child: head(tr('screen.library.work.row.updated'))),
        ],
      ),
    );
  }
}

class WorkRow extends StatelessWidget {
  const WorkRow({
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

  /// Hold on a phone, or right-click on Windows, to tick this work for a bulk
  /// change.
  final VoidCallback? onLongPress;

  /// The columns I chose, as a label and its value.
  final List<(String, String)> extra;

  /// True when the last check found that AO3 no longer shows this work.
  final bool goneFromAo3;

  /// Compact rows use less height and leave out the extra column line.
  final LibraryRowSize rowSize;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final StatusColors colors = statusColorsFor(palette);

    return Semantics(
      button: true,
      selected: selected,
      label: describeWorkForScreenReader(work, goneFromAo3: goneFromAo3),
      onTap: onTap,
      onLongPress: onLongPress,
      child: ExcludeSemantics(
        child: Material(
          color: (selected || bulkSelected)
              ? palette.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Container(
              constraints: BoxConstraints(
                  minHeight: rowSize == LibraryRowSize.compact ? 40 : 56),
              padding: EdgeInsets.symmetric(
                  horizontal: rowSize == LibraryRowSize.compact ? 10 : 14,
                  vertical: rowSize == LibraryRowSize.compact ? 4 : 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom:
                      BorderSide(color: palette.border.withValues(alpha: 0.6)),
                  left: BorderSide(
                    color: selected ? palette.primary : Colors.transparent,
                    width: 3,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        flex: LibraryColumns.title,
                        child: Row(
                          children: <Widget>[
                            if (work.isFavorite) ...<Widget>[
                              Icon(Icons.favorite,
                                  size: 13, color: colors.priorityHigh),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text(
                                work.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: palette.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: LibraryColumns.author,
                        child: Text(
                          work.authorLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: palette.mutedText),
                        ),
                      ),
                      Expanded(
                        flex: LibraryColumns.words,
                        child: Text(
                          work.wordCount == null
                              ? '-'
                              : NumberFormat.decimalPattern()
                                  .format(work.wordCount),
                          textAlign: TextAlign.right,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: palette.mutedText),
                        ),
                      ),
                      Expanded(
                        flex: LibraryColumns.status,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: StatusChip.readingStatus(
                              context, work.readingStatus),
                        ),
                      ),
                      Expanded(
                        flex: LibraryColumns.rating,
                        child: work.personalRating == null
                            ? Text(
                                '-',
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: palette.mutedText),
                              )
                            : StatusChip.rating(context, work.personalRating),
                      ),
                      Expanded(
                        flex: LibraryColumns.updated,
                        child: Text(
                          work.lastUpdated == null
                              ? '-'
                              : DateFormat.yMMMd().format(work.lastUpdated!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: palette.mutedText),
                        ),
                      ),
                      if (bulkSelected) ...<Widget>[
                        const SizedBox(width: 8),
                        Icon(Icons.check_circle,
                            size: 18, color: palette.primary),
                      ],
                    ],
                  ),
                  if (goneFromAo3)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, left: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Icons.link_off, size: 13, color: colors.dropped),
                          const SizedBox(width: 4),
                          Text(
                            tr('screen.author.author.catalog.screen.gone_from_ao3'),
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: colors.dropped),
                          ),
                        ],
                      ),
                    ),
                  if (extra.isNotEmpty && rowSize == LibraryRowSize.roomy)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, left: 2),
                      child: Wrap(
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
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
