/// Small widgets shared by several screens.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/enums.dart';
import '../../theme/palettes.dart';
import '../../theme/status_colors.dart';
import '../../core/i18n/strings.dart';

/// A colour-coded status label. There is always a text label, so the colour is
/// never the only signal.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.compact = false,
  });

  factory StatusChip.readingStatus(BuildContext context, ReadingStatus status) {
    final AppPalette palette = AppScope.of(context).themes.paletteFor(
          Theme.of(context).brightness,
        );
    final StatusColors colors = statusColorsFor(palette);
    return StatusChip(
        label: status.label, color: colors.forReadingStatus(status));
  }

  factory StatusChip.priority(BuildContext context, Priority priority) {
    final AppPalette palette = AppScope.of(context).themes.paletteFor(
          Theme.of(context).brightness,
        );
    final StatusColors colors = statusColorsFor(palette);
    return StatusChip(
        label: priority.label, color: colors.forPriority(priority));
  }

  factory StatusChip.rating(BuildContext context, int? rating) {
    final AppPalette palette = AppScope.of(context).themes.paletteFor(
          Theme.of(context).brightness,
        );
    final StatusColors colors = statusColorsFor(palette);
    return StatusChip(
      label:
          rating == null ? tr('screen.bulk.bulk.bar.no_rating') : '$rating/5',
      color: colors.forRating(rating),
      icon: Icons.star_rounded,
    );
  }

  final String label;
  final Color color;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppScope.of(context).themes.paletteFor(
          Theme.of(context).brightness,
        );
    final Color textColor = statusColorsFor(palette).textOn(color);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 8,
          vertical: compact ? 2 : 3,
        ),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: compact ? 11 : 13, color: textColor),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: textColor,
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A neutral tag pill, used for fandoms, tags and labels.
class TagPill extends StatelessWidget {
  const TagPill({
    super.key,
    required this.label,
    this.emphasis = false,
    this.onTap,
    this.tooltip,
  });

  final String label;
  final bool emphasis;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final Color background =
        emphasis ? palette.accent.withValues(alpha: 0.16) : palette.surfaceAlt;
    final Widget pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.border.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: palette.text,
          fontWeight: emphasis ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
    if (onTap == null) {
      return pill;
    }
    final Widget tappable = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: pill,
    );
    return tooltip == null
        ? tappable
        : Tooltip(message: tooltip!, child: tappable);
  }
}

/// A small flag shown on a work, for example "Removed on AO3".
class WorkFlag extends StatelessWidget {
  const WorkFlag(
      {super.key, required this.label, required this.color, this.icon});

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon ?? Icons.flag_outlined, size: 14, color: color),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
              fontSize: 11, color: color, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// Shown when a list has no items.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // A short window, or a big text size, must not cut the message or the
    // buttons off: the whole block scrolls when it does not fit.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double room = constraints.maxHeight - 48;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: room < 0 ? 0 : room),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 44, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                if (action != null) ...<Widget>[
                  const SizedBox(height: 16),
                  action!
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
