/// One work shown as a cover card in the library cover grid.
///
/// The cover is automatic: a solid colour from the first fandom, with the
/// first letter of the title. No cover art is downloaded or copied, and no
/// AO3 logo is used.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/library/cover_color.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import '../common/status_chip.dart';
import 'work_card.dart' show describeWorkForScreenReader;

class WorkCoverCard extends StatelessWidget {
  const WorkCoverCard({
    super.key,
    required this.work,
    required this.onTap,
    this.selected = false,
    this.bulkSelected = false,
    this.onLongPress,
    this.goneFromAo3 = false,
  });

  final Work work;
  final VoidCallback onTap;
  final bool selected;

  /// True when this work is ticked for a bulk change.
  final bool bulkSelected;

  /// Hold this card to tick it for a bulk change.
  final VoidCallback? onLongPress;

  /// True when the last check found that AO3 no longer shows this work.
  final bool goneFromAo3;

  String get _initial {
    final String title = work.title.trim();
    if (title.isEmpty) {
      return '?';
    }
    return String.fromCharCode(title.runes.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final String fandom = work.fandoms.isEmpty ? '' : work.fandoms.first.name;
    final Color cover = coverColorForFandom(fandom);
    final bool removed = work.isDeletedOnAo3 || goneFromAo3;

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
              key: ValueKey<String>('work-cover-${work.id ?? work.title}'),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: (selected || bulkSelected)
                      ? palette.primary
                      : palette.border,
                  width: (selected || bulkSelected) ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(
                    height: 112,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        ColoredBox(color: cover),
                        Center(
                          child: Text(
                            _initial,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 44,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (work.isFavorite)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Icon(
                              Icons.favorite,
                              size: 18,
                              color: Colors.white.withValues(alpha: 0.95),
                            ),
                          ),
                        if (removed)
                          Positioned(
                            left: 6,
                            right: 6,
                            bottom: 6,
                            child: Text(
                              work.isDeletedOnAo3
                                  ? tr(
                                      'screen.library.work.card.removed_on_ao3')
                                  : tr(
                                      'screen.library.work.card.gone_from_ao3'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            work.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: palette.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            work.authorLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: palette.mutedText),
                          ),
                          const Spacer(),
                          Row(
                            children: <Widget>[
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: StatusChip.readingStatus(
                                      context, work.readingStatus),
                                ),
                              ),
                              if (work.personalRating != null) ...<Widget>[
                                const SizedBox(width: 4),
                                Icon(Icons.star,
                                    size: 14, color: palette.accent),
                                const SizedBox(width: 2),
                                Text(
                                  '${work.personalRating}',
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(color: palette.mutedText),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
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
