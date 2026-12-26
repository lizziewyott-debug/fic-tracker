/// Shared pieces for the Home widgets: cards, loading placeholders and small
/// formatting helpers. Nothing here talks to AO3.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/auth/session.dart';
import '../../core/downloads/download_models.dart';
import '../../core/home/home_layout.dart';
import '../../core/home/tag_curation.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';
import '../../core/reading/up_next_store.dart';
import '../auth/sign_in_screen.dart';
import '../library/library_screen.dart';
import '../reader/reader_screen.dart';
import '../work/work_detail_screen.dart';

/// What every Home widget knows about the page's look and saved choices.
class HomeView {
  const HomeView({
    required this.prefs,
    required this.curation,
    required this.collapsible,
    required this.collapsed,
    required this.onChanged,
    required this.onCurationChanged,
    required this.onPreferencesChanged,
    required this.onToggleCollapse,
  });

  final HomePreferences prefs;
  final HomeTagCuration curation;
  final bool collapsible;
  final Set<HomeWidgetId> collapsed;
  final Future<void> Function() onChanged;
  final Future<void> Function(HomeTagCuration) onCurationChanged;
  final Future<void> Function(HomePreferences) onPreferencesChanged;
  final void Function(HomeWidgetId id) onToggleCollapse;

  bool get compact => prefs.compact;
  bool get eInk => prefs.eInk;
  bool get hideTitles => prefs.hideTitles;

  /// The saved tag curation with the current Home preferences applied.
  HomeTagCuration get effectiveCuration => curation.copyWith(
        minFics: prefs.tagMinFics,
        showDropTags: prefs.showDropTags,
      );
}

String formatNumber(int value) {
  final String text = value.toString();
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) {
      out.write(',');
    }
    out.write(text[i]);
  }
  return out.toString();
}

String formatCompactWords(int value) {
  if (value >= 1000000) {
    return '${(value / 1000000).toStringAsFixed(1)}M';
  }
  if (value >= 1000) {
    return '${(value / 1000).toStringAsFixed(1)}k';
  }
  return '$value';
}

String formatBytes(int bytes) {
  if (bytes <= 0) {
    return '0 MB';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).round()} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String homeTitle(Work work, bool hideTitles) =>
    hideTitles ? tr('home.hidden_title') : work.title;

String formatDay(DateTime? when) =>
    when == null ? '' : DateFormat('MMM d, y').format(when.toLocal());

String formatDayTime(DateTime? when) =>
    when == null ? '' : DateFormat('MMM d, y HH:mm').format(when.toLocal());

String timeAgo(DateTime? when, {DateTime? now}) {
  if (when == null) {
    return tr('home.time.never');
  }
  final DateTime stamp = when.toLocal();
  final DateTime current = now ?? DateTime.now();
  final Duration diff = current.difference(stamp);
  if (diff.inSeconds < 60) {
    return tr('home.time.just_now');
  }
  if (diff.inMinutes < 60) {
    return tr('home.time.minutes_ago',
        <String, String>{'value1': '${diff.inMinutes}'});
  }
  if (diff.inHours < 24) {
    return tr(
        'home.time.hours_ago', <String, String>{'value1': '${diff.inHours}'});
  }
  if (diff.inDays < 7) {
    return tr(
        'home.time.days_ago', <String, String>{'value1': '${diff.inDays}'});
  }
  return formatDay(stamp);
}

String syncedLine(DateTime? when, {DateTime? now}) {
  final String ago = timeAgo(when, now: now);
  if (when == null) {
    return tr('home.sync.never_synced');
  }
  return tr('home.sync.synced_ago', <String, String>{'value1': ago});
}

String expectedDay(DateTime when, DateTime today) {
  final DateTime day = DateTime(when.year, when.month, when.day);
  final int diff = day.difference(today).inDays;
  if (diff < 0) {
    return tr('home.updates.overdue', <String, String>{
      'value1': '${-diff}',
    });
  }
  if (diff == 0) {
    return tr('home.updates.due_today');
  }
  if (diff == 1) {
    return tr('home.updates.due_tomorrow');
  }
  return tr('home.updates.due_in', <String, String>{'value1': '$diff'});
}

Future<void> openHomeLibrary(
  BuildContext context,
  WorkQuery query,
  String title,
) {
  return Navigator.of(context).push<void>(MaterialPageRoute<void>(
    builder: (BuildContext _) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: LibraryScreen(initialQuery: query),
    ),
  ));
}

Future<void> openHomeWork(BuildContext context, Work work) {
  final int? id = work.id;
  if (id == null) {
    return Future<void>.value();
  }
  return Navigator.of(context).push<void>(MaterialPageRoute<void>(
    builder: (BuildContext _) => WorkDetailScreen(workId: id),
  ));
}

Future<void> resumeWork(BuildContext context, Work work) {
  final int? id = work.id;
  if (id == null) {
    return Future<void>.value();
  }
  return ReaderScreen.open(context, id);
}

void homeSnack(BuildContext context, String message) {
  if (!context.mounted) {
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Signs in to AO3 and keeps the session the same way Settings does.
/// Returns true when a session or a user name was saved.
Future<bool> homeSignIn(BuildContext context) async {
  final AppScope scope = AppScope.of(context);
  final SessionStore? store = scope.ao3SessionStore;
  if (store == null) {
    homeSnack(context, tr('home.sign_in.unavailable'));
    return false;
  }
  final Ao3SignInResult? result =
      await Navigator.of(context).push<Ao3SignInResult>(
    MaterialPageRoute<Ao3SignInResult>(
      builder: (BuildContext _) => SignInScreen(store: store),
    ),
  );
  if (result == null || !context.mounted) {
    return false;
  }
  if (result.session != null) {
    return true;
  }
  if (result.username != null) {
    await store.save(Ao3Session(
      cookie: 'built-in-browser',
      username: result.username!,
      savedAt: DateTime.now(),
      lastCheckedAt: DateTime.now(),
    ));
    return true;
  }
  if (result.problem != null) {
    homeSnack(context, result.problem!);
  }
  return false;
}

/// Copies the fic's AO3 link, for leaving kudos or a comment by hand.
/// Nothing is ever posted for me.
Future<void> copyAo3Link(BuildContext context, Work work) async {
  final String? url = work.workUrl;
  if (url == null || url.isEmpty) {
    homeSnack(context, tr('home.fic.no_link'));
    return;
  }
  await Clipboard.setData(ClipboardData(text: url));
  if (context.mounted) {
    homeSnack(context, tr('home.fic.link_copied'));
  }
}

/// Starts one download through the existing queue. Nothing is downloaded
/// until I press the button.
Future<bool> homeDownload(BuildContext context, Work work) async {
  final AppScope scope = AppScope.of(context);
  final int? id = work.id;
  if (id == null || work.isExternal) {
    return false;
  }
  List<DownloadFormat> formats = scope.downloads.settings.formats;
  if (formats.isEmpty) {
    formats = const <DownloadFormat>[DownloadFormat.epub];
  }
  try {
    final int jobId = await scope.downloadQueue.createJob(
      works: <Work>[work],
      formats: formats,
      kind: DownloadSource.single,
    );
    unawaited(scope.downloadQueue.start(jobId));
    return true;
  } on Object catch (error) {
    if (context.mounted) {
      homeSnack(
          context,
          tr('home.download.failed',
              <String, String>{'value1': describeProblem(error).message}));
    }
    return false;
  }
}

/// Adds a fic to Up next, with a short message either way.
Future<void> homeAddToUpNext(
  BuildContext context,
  Work work, {
  bool quiet = false,
}) async {
  final AppScope scope = AppScope.of(context);
  final int? id = work.id;
  if (id == null) {
    return;
  }
  final bool added = await UpNextStore.fromAppDatabase(scope.database).add(id);
  if (!quiet && context.mounted) {
    homeSnack(
        context,
        added
            ? tr('home.up_next.added', <String, String>{'value1': work.title})
            : tr('home.up_next.already_added',
                <String, String>{'value1': work.title}));
  }
}

/// A cover swatch made from the fic's title. The same fic always gets the
/// same color, and no image is loaded.
class CoverSwatch extends StatelessWidget {
  const CoverSwatch({super.key, required this.work, this.size = 34});

  final Work work;
  final double size;

  @override
  Widget build(BuildContext context) {
    int sum = 0;
    for (final int unit in work.title.codeUnits) {
      sum = (sum + unit) % 360;
    }
    final Color color =
        HSLColor.fromAHSL(1, sum.toDouble(), 0.38, 0.42).toColor();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      alignment: Alignment.center,
      child: Icon(Icons.menu_book,
          size: size * 0.55, color: Colors.white.withValues(alpha: 0.92)),
    );
  }
}

/// One compact fic row used across Home widgets.
class HomeWorkLine extends StatelessWidget {
  const HomeWorkLine({
    super.key,
    required this.work,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.hideTitles = false,
    this.leading,
  });

  final Work work;
  final VoidCallback onTap;
  final String? subtitle;
  final Widget? trailing;
  final bool hideTitles;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            leading ?? CoverSwatch(work: work),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    homeTitle(work, hideTitles),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 6),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

/// The card every Home widget sits in. On a phone [collapsible] adds a fold
/// button; in e-ink mode the border is stronger and nothing animates.
class HomeWidgetCard extends StatelessWidget {
  const HomeWidgetCard({
    super.key,
    required this.widgetId,
    required this.title,
    required this.icon,
    required this.child,
    this.onTitleTap,
    this.actions = const <Widget>[],
    this.compact = false,
    this.eInk = false,
    this.collapsible = false,
    this.collapsed = false,
    this.onToggleCollapse,
  });

  final String widgetId;
  final String title;
  final IconData icon;
  final Widget child;
  final VoidCallback? onTitleTap;
  final List<Widget> actions;
  final bool compact;
  final bool eInk;
  final bool collapsible;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double pad = compact ? 10 : 14;
    final Widget header = Row(
      children: <Widget>[
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            header: true,
            button: onTitleTap != null,
            child: InkWell(
              onTap: onTitleTap,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
        ...actions,
        if (collapsible)
          IconButton(
            key: ValueKey<String>('home-collapse-$widgetId'),
            tooltip:
                collapsed ? tr('home.card.expand') : tr('home.card.collapse'),
            visualDensity: VisualDensity.compact,
            onPressed: onToggleCollapse,
            icon: Icon(collapsed ? Icons.expand_more : Icons.expand_less),
          ),
      ],
    );

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        header,
        if (!collapsed) ...<Widget>[
          SizedBox(height: compact ? 4 : 8),
          child,
        ],
      ],
    );

    final Widget body = Padding(
      padding: EdgeInsets.all(pad),
      child: content,
    );

    return Semantics(
      container: true,
      label: title,
      child: Container(
        key: ValueKey<String>('home-widget-$widgetId'),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: eInk
              ? Border.all(color: theme.colorScheme.onSurface, width: 1.5)
              : Border.all(color: theme.colorScheme.outlineVariant, width: 0.6),
        ),
        child: body,
      ),
    );
  }
}

/// A placeholder shown while Home reads the library, one per widget.
class HomeLoadingCard extends StatelessWidget {
  const HomeLoadingCard({
    super.key,
    required this.title,
    required this.icon,
    this.compact = false,
    this.eInk = false,
  });

  final String title;
  final IconData icon;
  final bool compact;
  final bool eInk;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color bar = theme.colorScheme.onSurface.withValues(alpha: 0.09);
    Widget line(double width) => Container(
          height: 10,
          width: width,
          decoration: BoxDecoration(
            color: bar,
            borderRadius: BorderRadius.circular(4),
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: eInk
            ? Border.all(color: theme.colorScheme.onSurface, width: 1.5)
            : Border.all(color: theme.colorScheme.outlineVariant, width: 0.6),
      ),
      padding: EdgeInsets.all(compact ? 10 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          line(double.infinity),
          const SizedBox(height: 8),
          line(180),
          const SizedBox(height: 8),
          line(120),
        ],
      ),
    );
  }
}

class HomeEmpty extends StatelessWidget {
  const HomeEmpty({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// A simple labelled progress bar that also reads well on e-ink screens.
class HomeProgressBar extends StatelessWidget {
  const HomeProgressBar({
    super.key,
    required this.value,
    this.height = 8,
    this.label,
  });

  final double value;
  final double height;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double safe = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    return Semantics(
      label: label,
      value: '${(safe * 100).round()}%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: LinearProgressIndicator(
          value: safe,
          minHeight: height,
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
        ),
      ),
    );
  }
}

/// Small pill used for counts and status labels.
class HomePill extends StatelessWidget {
  const HomePill({
    super.key,
    required this.text,
    this.icon,
    this.color,
  });

  final String text;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color use = color ?? theme.colorScheme.secondaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: use,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: theme.colorScheme.onSecondaryContainer),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSecondaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// One labelled number on a summary widget.
class HomeStat extends StatelessWidget {
  const HomeStat({
    super.key,
    required this.value,
    required this.label,
    this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          style:
              theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        Text(
          label,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    if (onTap == null) {
      return content;
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: content,
      ),
    );
  }
}
