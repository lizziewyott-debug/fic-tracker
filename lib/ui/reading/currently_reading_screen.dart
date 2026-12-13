/// Currently Reading: what I am in the middle of, with a progress bar and a
/// button for the next chapter.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../common/report_widgets.dart';
import 'content_note_line.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class CurrentlyReadingScreen extends StatefulWidget {
  const CurrentlyReadingScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const CurrentlyReadingScreen(),
    ));
  }

  @override
  State<CurrentlyReadingScreen> createState() => _CurrentlyReadingScreenState();
}

class _CurrentlyReadingScreenState extends State<CurrentlyReadingScreen> {
  List<Work> _works = const <Work>[];
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) {
      _load();
    }
  }

  Future<void> _load() async {
    final List<Work> all = await AppScope.of(context).workDao.all();
    final List<Work> reading = <Work>[
      for (final Work work in all)
        if (work.readingStatus == ReadingStatus.reading ||
            work.readingStatus == ReadingStatus.rereading)
          work,
    ]..sort((Work a, Work b) =>
        (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0)));
    if (!mounted) {
      return;
    }
    setState(() {
      _works = reading;
      _loading = false;
    });
  }

  Future<void> _nextChapter(Work work) async {
    if (work.id == null) {
      return;
    }
    final int posted = work.chaptersPosted ?? 0;
    final int next = (work.currentChapter ?? 0) + 1;
    final bool lastOne = posted > 0 && next >= posted;
    await AppScope.of(context).workDao.updateFields(
      work.id!,
      <String, Object?>{'current_chapter': lastOne ? posted : next},
    );
    if (!mounted) {
      return;
    }
    AppScope.of(context).libraryRevision.value++;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ReportScaffold(
        title: tr('main.currentlyReading.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_works.isEmpty) {
      return ReportScaffold(
        title: tr('main.currentlyReading.title'),
        child: EmptyLine(tr(
            'screen.reading.currently.reading.screen.nothing_is_in_the_middle_right')),
      );
    }
    return ReportScaffold(
      title: tr('main.currentlyReading.title'),
      child: Column(
        children: <Widget>[
          for (final Work work in _works)
            _ReadingCard(
              work: work,
              onOpen: () async {
                if (work.id == null) {
                  return;
                }
                await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (BuildContext context) =>
                      WorkDetailScreen(workId: work.id!),
                ));
                await _load();
              },
              onNext: () => _nextChapter(work),
            ),
        ],
      ),
    );
  }
}

class _ReadingCard extends StatelessWidget {
  const _ReadingCard({
    required this.work,
    required this.onOpen,
    required this.onNext,
  });

  final Work work;
  final Future<void> Function() onOpen;
  final Future<void> Function() onNext;

  @override
  Widget build(BuildContext context) {
    final int posted = work.chaptersPosted ?? 0;
    final int at = work.currentChapter ?? 0;
    final double share = posted <= 0 ? 0 : (at / posted).clamp(0.0, 1.0);
    return SectionCard(
      title: work.title,
      note: work.authorLine,
      trailing: TextButton(
        onPressed: onOpen,
        child: Text(tr('common.open')),
      ),
      children: <Widget>[
        ContentNoteLine(work: work),
        Semantics(
          label: tr(
              'screen.reader.reader.screen.chapter_value1_of_value2',
              <String, String>{
                'value1': '$at',
                'value2': '${posted == 0 ? 'unknown' : posted}'
              }),
          child: ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: share, minHeight: 8),
            ),
          ),
        ),
        const SizedBox(height: 6),
        FigureRow(
          label: tr('screen.reading.currently.reading.screen.chapter'),
          value: posted == 0
              ? '$at'
              : tr('screen.reading.currently.reading.screen.value1_of_value2',
                  <String, String>{'value1': '$at', 'value2': '$posted'}),
        ),
        if (work.dateFinished == null)
          FigureRow(
            label: tr('screen.reading.currently.reading.screen.last_read'),
            value: work.updatedAt == null
                ? tr('screen.reading.currently.reading.screen.not_recorded')
                : shortDate(work.updatedAt!),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onNext,
            icon: const Icon(Icons.arrow_forward),
            label: Text(
                tr('screen.reading.currently.reading.screen.next_chapter')),
          ),
        ),
      ],
    );
  }
}
