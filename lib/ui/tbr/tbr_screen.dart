/// TBR List: what waits to be read, in the order I put it, grouped by priority.
library;

import 'dart:convert';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../bulk/screen_selection.dart';
import '../common/report_widgets.dart';
import '../reading/content_note_line.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class TbrScreen extends StatefulWidget {
  const TbrScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const TbrScreen(),
    ));
  }

  @override
  State<TbrScreen> createState() => _TbrScreenState();
}

class _TbrScreenState extends State<TbrScreen>
    with BulkListSelection<TbrScreen> {
  /// The order I chose, kept as work ids in a setting.
  static const String orderKey = 'tbr.order';

  List<Work> _works = const <Work>[];
  List<int> _order = const <int>[];
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> all = await scope.workDao.all();
    final String? raw = await scope.settingsDao.read(orderKey);
    List<int> order = const <int>[];
    if (raw != null) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) {
          order = <int>[
            for (final Object? id in decoded)
              if (id is int) id,
          ];
        }
      } on FormatException {
        order = const <int>[];
      }
    }
    final List<Work> tbr = <Work>[
      for (final Work work in all)
        if (work.readingStatus == ReadingStatus.toBeRead) work,
    ];
    tbr.sort((Work a, Work b) {
      final int ai = order.indexOf(a.id ?? -1);
      final int bi = order.indexOf(b.id ?? -1);
      if (ai != -1 && bi != -1) {
        return ai.compareTo(bi);
      }
      if (ai != -1) {
        return -1;
      }
      if (bi != -1) {
        return 1;
      }
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    if (!mounted) {
      return;
    }
    setState(() {
      _works = tbr;
      _order = <int>[for (final Work work in tbr) work.id ?? -1];
      _loading = false;
    });
  }

  @override
  Future<void> onBulkDone() => _load();

  Future<void> _open(Work work) async {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => WorkDetailScreen(workId: id),
    ));
    await _load();
  }

  Future<void> _move(Work work, int delta, List<Work> group) async {
    final int at = group.indexOf(work);
    final int to = at + delta;
    if (at < 0 || to < 0 || to >= group.length) {
      return;
    }
    final List<int> order = <int>[..._order];
    final int id = work.id ?? -1;
    final int other = group[to].id ?? -1;
    final int from = order.indexOf(id);
    final int target = order.indexOf(other);
    if (from == -1 || target == -1) {
      return;
    }
    order.removeAt(from);
    order.insert(target, id);
    await AppScope.of(context).settingsDao.write(orderKey, jsonEncode(order));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    bindShown(<int>[
      for (final Work work in _works)
        if (work.id != null) work.id!,
    ]);
    if (_loading) {
      return ReportScaffold(
        title: tr('main.tbr.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_works.isEmpty) {
      return ReportScaffold(
        title: tr('main.tbr.title'),
        child: EmptyLine(tr('screen.tbr.tbr.screen.nothing_on_the_list_yet')),
      );
    }
    return ReportScaffold(
      title: tr('main.tbr.title'),
      child: dragRegion(Column(
        children: <Widget>[
          bulkBar(),
          for (final Priority priority in <Priority>[
            Priority.high,
            Priority.medium,
            Priority.low,
            Priority.none,
          ])
            if (_works.any((Work w) => w.priority == priority))
              SectionCard(
                title: tr('screen.tbr.tbr.screen.value1_priority',
                    <String, String>{'value1': priority.label}),
                note: tr(
                    'screen.notes.author.notes.screen.value1_fics',
                    <String, String>{
                      'value1':
                          '${_works.where((Work w) => w.priority == priority).length}'
                    }),
                children: <Widget>[
                  for (final Work work
                      in _works.where((Work w) => w.priority == priority))
                    dragItem(
                      work.id ?? -1,
                      _TbrRow(
                        work: work,
                        group: _works
                            .where((Work w) => w.priority == priority)
                            .toList(),
                        selected: selection.contains(work.id ?? -1),
                        onTap: () {
                          if (!tapOpens(work)) {
                            return;
                          }
                          _open(work);
                        },
                        onToggle: () => toggleBulk(work),
                        onMove: (int delta) => _move(
                            work,
                            delta,
                            _works
                                .where((Work w) => w.priority == priority)
                                .toList()),
                      ),
                    ),
                ],
              ),
        ],
      )),
    );
  }
}

class _TbrRow extends StatelessWidget {
  const _TbrRow({
    required this.work,
    required this.group,
    required this.selected,
    required this.onTap,
    required this.onToggle,
    required this.onMove,
  });

  final Work work;
  final List<Work> group;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggle;
  final void Function(int) onMove;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Checkbox(
            value: selected,
            semanticLabel: tr('screen.author.author.catalog.screen.tick_value1',
                <String, String>{'value1': work.title}),
            onChanged: (bool? value) => onToggle(),
          ),
          Expanded(
            child: InkWell(
              onTap: onTap,
              onLongPress: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(work.title,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    Text(
                      work.authorLine,
                      style: theme.textTheme.bodySmall,
                    ),
                    ContentNoteLine(work: work),
                    if (work.recommendedBy != null &&
                        work.recommendedBy!.trim().isNotEmpty)
                      Text(
                        tr(
                            'screen.tbr.tbr.screen.recced_by_value1',
                            <String, String>{
                              'value1': '${work.recommendedBy}'
                            }),
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: tr('screen.tbr.tbr.screen.move_up'),
            onPressed: group.indexOf(work) <= 0 ? null : () => onMove(-1),
            icon: const Icon(Icons.arrow_upward),
          ),
          IconButton(
            tooltip: tr('screen.tbr.tbr.screen.move_down'),
            onPressed: group.indexOf(work) >= group.length - 1
                ? null
                : () => onMove(1),
            icon: const Icon(Icons.arrow_downward),
          ),
        ],
      ),
    );
  }
}
