/// "Check works that may be gone": one page at a time, with a count and Stop.
///
/// The rules kept here:
/// - one request at a time, at least 5 seconds apart (the page source does it);
/// - AO3's "retry later" is obeyed and said in plain words;
/// - Stop works between works and keeps every result already saved;
/// - nothing is posted, and no work, bookmark, note or tag is ever deleted.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/gone/gone_check.dart';
import '../../core/ao3/gone/gone_check_service.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import '../work/work_format.dart';

class GoneCheckScreen extends StatefulWidget {
  const GoneCheckScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => const GoneCheckScreen(),
        ),
      );

  @override
  State<GoneCheckScreen> createState() => _GoneCheckScreenState();
}

class _GoneCheckScreenState extends State<GoneCheckScreen> {
  GoneCheckStore? _store;
  GoneCheckService? _service;
  GoneCheckPlan? _plan;
  final Map<int, GoneCheck> _results = <int, GoneCheck>{};
  int _done = 0;
  bool _running = false;
  bool _stop = false;
  String _current = '';
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _prepare();
    }
  }

  Future<void> _prepare() async {
    final AppScope scope = AppScope.of(context);
    final GoneCheckStore store = GoneCheckStore(scope.settingsDao);
    _store = store;
    final Map<int, GoneCheck> checks = await store.all();
    final List<Work> works = await scope.workDao.all();
    // Checks for works that left the library are dropped, so the key does not
    // grow for ever. No work is deleted.
    await store.prune(<int>{
      for (final Work work in works)
        if (work.id != null) work.id!,
    });
    if (!mounted) {
      return;
    }
    setState(() {
      _results
        ..clear()
        ..addAll(checks);
      _plan = GoneCheckPlan.build(works, checks);
      _loading = false;
      _service = scope.syncService == null
          ? null
          : GoneCheckService(
              readPage: scope.syncService!.readWorkPage,
              store: store,
            );
    });
  }

  Future<void> _run() async {
    final GoneCheckService? service = _service;
    final GoneCheckPlan? plan = _plan;
    if (service == null || plan == null || _running) {
      return;
    }
    setState(() {
      _running = true;
      _stop = false;
      _done = 0;
    });
    for (final Work work in plan.works) {
      if (_stop || !mounted) {
        break;
      }
      setState(() => _current = work.title);
      GoneCheck check;
      try {
        check = await service.check(work);
      } on Object {
        // One bad work must not stop the run or leave the screen stuck.
        check = GoneCheck(
          status: GoneStatus.couldNotCheck,
          checkedAt: DateTime.now(),
          reason: 'Something went wrong while checking. Nothing was changed.',
        );
      }
      if (!mounted) {
        return;
      }
      setState(() {
        final int? id = work.id;
        if (id != null) {
          _results[id] = check;
        }
        _done++;
      });
    }
    if (!mounted) {
      return;
    }
    AppScope.of(context).libraryRevision.value++;
    setState(() {
      _running = false;
      _stop = false;
      _current = '';
    });
  }

  void _askStop() {
    if (!_running) {
      return;
    }
    setState(() => _stop = true);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final TextStyle? hint =
        theme.textTheme.bodySmall?.copyWith(color: palette.mutedText);
    final GoneCheckPlan? plan = _plan;
    final int total = plan?.length ?? 0;
    final int left = total - _done;

    return Scaffold(
      appBar: AppBar(title: const Text('Check works that may be gone')),
      body: _loading || plan == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                Text(
                  'Fic Tracker reads each work\'s AO3 page once, oldest check '
                  'first. It waits at least 5 seconds between AO3 requests and '
                  'obeys AO3 when it asks the app to wait. Nothing is posted. '
                  'A work that is gone is only flagged: your bookmark, notes '
                  'and tags stay in your library.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                if (_service == null)
                  Text(
                    'Sign in to AO3 first. Open Settings, then AO3.',
                    style: theme.textTheme.bodyMedium,
                  )
                else ...<Widget>[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _running
                          ? '$_done of $total checked. $left left.'
                          : 'Ready to check $total works.',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  if (_running && _current.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text('Reading: $_current', style: hint),
                  ],
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      children: <Widget>[
                        FilledButton.icon(
                          key: const ValueKey<String>('start-gone-check'),
                          onPressed:
                              _running || total == 0 ? null : () => _run(),
                          icon: const Icon(Icons.play_arrow, size: 18),
                          label: Text(_done > 0 && !_running
                              ? 'Continue checking'
                              : 'Start checking'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey<String>('stop-gone-check'),
                          onPressed: _running ? _askStop : null,
                          icon: const Icon(Icons.stop, size: 18),
                          label: const Text('Stop'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_results.isEmpty)
                    Text('No work has been checked yet.', style: hint)
                  else
                    for (final Work work in plan.works)
                      if (_results[work.id] != null)
                        _ResultRow(
                          title: work.title,
                          check: _results[work.id]!,
                        ),
                ],
              ],
            ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.title, required this.check});

  final String title;
  final GoneCheck check;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final IconData icon = switch (check.status) {
      GoneStatus.stillThere => Icons.link,
      GoneStatus.gone => Icons.link_off,
      GoneStatus.couldNotCheck => Icons.help_outline,
    };
    final String extra = check.status == GoneStatus.couldNotCheck
        ? (check.reason ?? '')
        : '${check.status.label} on ${formatDate(check.checkedAt)}';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        icon,
        size: 18,
        color: check.isGone ? theme.colorScheme.error : null,
      ),
      title: Text(title),
      subtitle: Text(extra, style: theme.textTheme.bodySmall),
    );
  }
}
