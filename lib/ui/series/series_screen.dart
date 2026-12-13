/// Series tracking: reading order, how far I am, and the parts I do not have.
///
/// Everything here is worked out from the works in my library. Nothing is read
/// from AO3 on this screen.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

/// One series: its parts in reading order.
class SeriesView {
  const SeriesView({
    required this.name,
    required this.parts,
  });

  final String name;
  final List<Work> parts;

  String? get url {
    for (final Work work in parts) {
      final String? link = work.seriesUrl;
      if (link != null && link.isNotEmpty) {
        return link;
      }
    }
    return null;
  }

  int get readCount => parts
      .where((Work work) => work.readingStatus == ReadingStatus.read)
      .length;

  /// Part numbers that are missing between the first and the last part.
  List<int> get missing {
    final List<int> numbers = <int>[
      for (final Work work in parts)
        if (work.seriesPosition != null) work.seriesPosition!,
    ];
    if (numbers.length < 2) {
      return const <int>[];
    }
    numbers.sort();
    final Set<int> have = numbers.toSet();
    return <int>[
      for (int n = numbers.first; n <= numbers.last; n++)
        if (!have.contains(n)) n,
    ];
  }

  /// The first part I have not read, in reading order.
  Work? get nextUnread {
    for (final Work work in parts) {
      if (work.readingStatus != ReadingStatus.read) {
        return work;
      }
    }
    return null;
  }
}

/// Groups the works I have by series name.
List<SeriesView> groupSeries(List<Work> works) {
  final Map<String, List<Work>> groups = <String, List<Work>>{};
  for (final Work work in works) {
    final String name = (work.seriesName ?? '').trim();
    if (name.isEmpty) {
      continue;
    }
    groups.putIfAbsent(name, () => <Work>[]).add(work);
  }
  final List<SeriesView> result = <SeriesView>[
    for (final MapEntry<String, List<Work>> entry in groups.entries)
      SeriesView(
        name: entry.key,
        parts: entry.value
          ..sort((Work a, Work b) {
            final int left = a.seriesPosition ?? 9999;
            final int right = b.seriesPosition ?? 9999;
            if (left != right) {
              return left.compareTo(right);
            }
            return a.title.toLowerCase().compareTo(b.title.toLowerCase());
          }),
      ),
  ];
  result.sort((SeriesView a, SeriesView b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return result;
}

class SeriesScreen extends StatefulWidget {
  const SeriesScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const SeriesScreen(),
      ),
    );
  }

  @override
  State<SeriesScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends State<SeriesScreen> {
  List<SeriesView> _series = <SeriesView>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    if (!mounted) {
      return;
    }
    setState(() {
      _series = groupSeries(works);
      _loading = false;
    });
  }

  Future<void> _open(Work work) async {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => WorkDetailScreen(workId: id),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.organize.series'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _series.isEmpty
              ? const _Empty()
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.only(bottom: 32),
                    itemCount: _series.length,
                    itemBuilder: (BuildContext context, int index) {
                      return _SeriesCard(
                        series: _series[index],
                        onOpen: _open,
                      );
                    },
                  ),
                ),
    );
  }
}

class _SeriesCard extends StatelessWidget {
  const _SeriesCard({required this.series, required this.onOpen});

  final SeriesView series;
  final Future<void> Function(Work work) onOpen;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int read = series.readCount;
    final int total = series.parts.length;
    final Work? next = series.nextUnread;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: ExpansionTile(
        title: Text(series.name),
        subtitle: Text(
          tr(
              'screen.series.series.screen.value1_of_value2_read_value3',
              <String, String>{
                'value1': '$read',
                'value2': '$total',
                'value3': series.missing.isEmpty
                    ? ''
                    : tr('screen.series.series.screen.missing_parts_value1',
                        <String, String>{'value1': series.missing.join(', ')})
              }),
        ),
        children: <Widget>[
          for (final Work work in series.parts)
            ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 14,
                child: Text('${work.seriesPosition ?? '?'}'),
              ),
              title: Text(
                work.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                tr(
                    'screen.export.import.screen.value1_value2',
                    <String, String>{
                      'value1': work.readingStatus.label,
                      'value2': work.chapterLabel.isEmpty
                          ? ''
                          : tr('screen.export.import.screen.value1',
                              <String, String>{'value1': work.chapterLabel})
                    }),
              ),
              trailing: work.readingStatus == ReadingStatus.read
                  ? Icon(Icons.check, color: theme.colorScheme.primary)
                  : null,
              onTap: () => onOpen(work),
            ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: () => onOpen(next),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(tr(
                      'screen.series.series.screen.start_part_value1',
                      <String, String>{
                        'value1': '${next.seriesPosition ?? '?'}'
                      })),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.library_books_outlined,
              size: 48,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              tr('screen.series.series.screen.no_series_in_your_library_yet'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              tr('screen.series.series.screen.fic_that_belongs_to_series_on'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
