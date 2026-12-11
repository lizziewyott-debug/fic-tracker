/// One work shown as a compact table row, for wide windows on Windows.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import '../../theme/status_colors.dart';
import '../common/status_chip.dart';
import 'work_card.dart';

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
          Expanded(flex: LibraryColumns.title, child: head('Title')),
          Expanded(flex: LibraryColumns.author, child: head('Author')),
          Expanded(
            flex: LibraryColumns.words,
            child: head('Words', align: TextAlign.right),
          ),
          Expanded(flex: LibraryColumns.status, child: head('Status')),
          Expanded(flex: LibraryColumns.rating, child: head('My rating')),
          Expanded(flex: LibraryColumns.updated, child: head('Updated')),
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
  });

  final Work work;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final StatusColors colors = statusColorsFor(palette);

    return Semantics(
      button: true,
      selected: selected,
      label: describeWorkForScreenReader(work),
      child: ExcludeSemantics(
        child: Material(
          color: selected
              ? palette.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
              child: Row(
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
                      child:
                          StatusChip.readingStatus(context, work.readingStatus),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
