/// One work shown as a touch-friendly card, for phones and tablets.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import '../../theme/status_colors.dart';
import '../common/status_chip.dart';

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
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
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
                  const SizedBox(height: 2),
                  Text(
                    'by ${work.authorLine}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: palette.mutedText),
                  ),
                  const SizedBox(height: 8),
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
                            label: work.downloadFormat?.label ?? 'Downloaded'),
                      for (final Tag fandom in fandoms.take(2))
                        TagPill(label: fandom.name),
                      if (fandoms.length > 2)
                        TagPill(label: '+${fandoms.length - 2} fandoms'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      _Meta(
                        icon: Icons.text_snippet_outlined,
                        label: work.wordCount == null
                            ? 'Length unknown'
                            : '${_thousands(work.wordCount!)} words',
                        color: palette.mutedText,
                      ),
                      if (work.chapterLabel.isNotEmpty)
                        _Meta(
                          icon: Icons.menu_book_outlined,
                          label: '${work.chapterLabel} chapters',
                          color: palette.mutedText,
                        ),
                      if (work.lastUpdated != null)
                        _Meta(
                          icon: Icons.update,
                          label: DateFormat.yMMMd().format(work.lastUpdated!),
                          color: palette.mutedText,
                        ),
                    ],
                  ),
                  if (work.isDeletedOnAo3 ||
                      work.isHidden ||
                      goneFromAo3) ...<Widget>[
                    const SizedBox(height: 8),
                    if (work.isDeletedOnAo3 || goneFromAo3)
                      WorkFlag(
                        label: goneFromAo3 ? 'Gone from AO3' : 'Removed on AO3',
                        color: colors.dropped,
                        icon: Icons.link_off,
                      ),
                    if (work.isHidden)
                      WorkFlag(
                        label: 'Hidden',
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
                        Text('Ticked for a bulk change',
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: palette.primary)),
                      ],
                    ),
                  ],
                  if (extra.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: <Widget>[
                        for (final (String, String) pair in extra)
                          Text(
                            '${pair.$1}: ${pair.$2}',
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
        Text(label, style: TextStyle(fontSize: 11.5, color: color)),
      ],
    );
  }
}

/// A plain sentence for a screen reader, with no colour-only information.
String describeWorkForScreenReader(Work work, {bool goneFromAo3 = false}) {
  final String rating = work.personalRating == null
      ? 'no rating'
      : 'rated ${work.personalRating} of 5';
  final String length =
      work.wordCount == null ? 'length unknown' : '${work.wordCount} words';
  final String chapters =
      work.chapterLabel.isEmpty ? '' : ', ${work.chapterLabel} chapters';
  final String favorite = work.isFavorite ? ', favourite' : '';
  final String removed = work.isDeletedOnAo3
      ? ', removed on AO3'
      : goneFromAo3
          ? ', gone from AO3'
          : '';
  return '${work.title}, by ${work.authorLine}, ${work.readingStatus.label}, '
      '$length$chapters, $rating$favorite$removed';
}
