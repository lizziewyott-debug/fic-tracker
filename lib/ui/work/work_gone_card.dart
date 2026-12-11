/// "Is it still there?": the last check of this work on AO3.
///
/// A check reads one page, through the same queue as every other AO3 read, so
/// it is one request at a time and at least 5 seconds apart. Nothing is posted.
/// A work that is gone is only flagged: the bookmark, my notes and my tags stay.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/gone/gone_check.dart';
import '../../core/ao3/gone/gone_check_service.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import 'work_format.dart';

class WorkGoneCard extends StatefulWidget {
  const WorkGoneCard({super.key, required this.work, this.onChecked});

  final Work work;

  /// Called after a check, so the page can show the new badge.
  final VoidCallback? onChecked;

  @override
  State<WorkGoneCard> createState() => _WorkGoneCardState();
}

class _WorkGoneCardState extends State<WorkGoneCard> {
  GoneCheckStore? _store;
  GoneCheck? _check;
  bool _loading = true;
  bool _checking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = GoneCheckStore(AppScope.of(context).settingsDao);
      _load();
    }
  }

  Future<void> _load() async {
    final GoneCheckStore? store = _store;
    final int? id = widget.work.id;
    if (store == null || id == null) {
      setState(() => _loading = false);
      return;
    }
    final GoneCheck? check = await store.forWork(id);
    if (!mounted) {
      return;
    }
    setState(() {
      _check = check;
      _loading = false;
    });
  }

  Future<void> _checkNow() async {
    final AppScope scope = AppScope.of(context);
    final GoneCheckStore? store = _store;
    if (store == null || _checking) {
      return;
    }
    final bool ready = scope.syncService != null &&
        (widget.work.ao3Id ?? '').trim().isNotEmpty;
    if (!ready) {
      _say(widget.work.ao3Id == null || widget.work.ao3Id!.trim().isEmpty
          ? 'This work has no AO3 link, so there is nothing to check.'
          : 'Sign in to AO3 first. Open Settings, then AO3.');
      return;
    }

    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Check this work on AO3?'),
        content: const Text(
          'Fic Tracker reads this work\'s page once and says whether AO3 '
          'still shows it. It waits at least 5 seconds between AO3 requests. '
          'Nothing is posted. If the work is gone, your bookmark, notes and '
          'tags stay in your library.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Check now'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }

    setState(() => _checking = true);
    try {
      final GoneCheckService service = GoneCheckService(
        readPage: scope.syncService!.readWorkPage,
        store: store,
      );
      final GoneCheck check = await service.check(widget.work);
      if (!mounted) {
        return;
      }
      setState(() {
        _check = check;
        _checking = false;
      });
      scope.libraryRevision.value++;
      widget.onChecked?.call();
      _say(switch (check.status) {
        GoneStatus.stillThere => 'AO3 still shows this work.',
        GoneStatus.gone =>
          'AO3 no longer shows this work. Nothing was deleted.',
        GoneStatus.couldNotCheck => check.reason ?? 'The work was not checked.',
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _checking = false);
      _say('The work was not checked: $error');
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final TextStyle? hint =
        theme.textTheme.bodySmall?.copyWith(color: palette.mutedText);
    final GoneCheck? check = _check;
    final bool gone = check?.isGone ?? false;
    final bool missing = check?.status == GoneStatus.couldNotCheck;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text('Is it still there?',
                  style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 8),
            if (_loading)
              Text('Reading the last check…', style: hint)
            else if (check == null)
              Text(
                'This work has not been checked on AO3 yet.',
                style: theme.textTheme.bodyMedium,
              )
            else ...<Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    gone
                        ? Icons.link_off
                        : missing
                            ? Icons.help_outline
                            : Icons.link,
                    size: 18,
                    color: gone ? theme.colorScheme.error : palette.mutedText,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      check.status.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Last checked ${formatDateTime(check.checkedAt)}.',
                style: hint,
              ),
              if (gone) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  'AO3 no longer shows this work. Your bookmark, notes and tags '
                  'are kept. Nothing was deleted.',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
              if (missing && check.reason != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(check.reason!, style: theme.textTheme.bodyMedium),
              ],
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('check-work-now'),
                onPressed: _checking ? null : _checkNow,
                icon: _checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 18),
                label: Text(_checking ? 'Checking…' : 'Check now'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
