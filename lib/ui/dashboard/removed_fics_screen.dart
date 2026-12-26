/// The fics AO3 no longer shows.
///
/// They stay in my library with their notes, highlights, reading place and
/// saved file. This screen only lists them. There is no delete button here, and
/// no bookmark is removed from AO3.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/main_screens/removed_and_days.dart';
import '../../core/models/work.dart';
import '../../core/reader/reader_store.dart';
import '../export/notes_export_screen.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class RemovedFicsScreen extends StatefulWidget {
  const RemovedFicsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const RemovedFicsScreen()));

  @override
  State<RemovedFicsScreen> createState() => _RemovedFicsScreenState();
}

class _RemovedFicsScreenState extends State<RemovedFicsScreen> {
  List<RemovedFic> _fics = const <RemovedFic>[];
  bool _loading = true;
  String? _problem;

  static final DateFormat _date = DateFormat.yMMMd();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final List<Work> works = await scope.workDao.all();
      final ReaderStore reader = ReaderStore.fromAppDatabase(scope.database);
      final Map<int, int> highlights = <int, int>{};
      for (final Work work in works) {
        if (!work.isDeletedOnAo3 || work.id == null) {
          continue;
        }
        highlights[work.id!] =
            (await reader.marksOf(work.id!, kind: MarkKind.highlight)).length;
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _fics = RemovedFics.of(works, highlights: highlights);
        _loading = false;
        _problem = null;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _problem = tr(
              'screen.dashboard.removed.fics.screen.the_list_could_not_be_read',
              <String, String>{'value1': describeProblem(error).message});
        });
      }
    }
  }

  Future<void> _copyLink(RemovedFic fic) async {
    final String? link = fic.work.workUrl;
    if (link == null || link.trim().isEmpty) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(tr(
              'screen.dashboard.removed.fics.screen.the_link_is_copied_ao3_may'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(
              tr('screen.dashboard.removed.fics.screen.fics_ao3_removed'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: <Widget>[
                Text(
                  tr('screen.dashboard.removed.fics.screen.fic_tracker_keeps_fic_when_ao3'),
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                if (_problem != null)
                  Text(_problem!,
                      style: TextStyle(color: theme.colorScheme.error)),
                if (_fics.isEmpty && _problem == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Column(
                      children: <Widget>[
                        const Icon(Icons.check_circle_outline, size: 40),
                        const SizedBox(height: 10),
                        Text(
                          tr('screen.dashboard.dashboard.screen.no_fic_you_saved_is_gone'),
                          key: const ValueKey<String>('removed-empty'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ],
                    ),
                  )
                else
                  for (final RemovedFic fic in _fics)
                    _RemovedCard(
                      fic: fic,
                      date: _date,
                      onOpen: () async {
                        await Navigator.of(context)
                            .push(MaterialPageRoute<void>(
                          builder: (BuildContext _) =>
                              WorkDetailScreen(workId: fic.work.id!),
                        ));
                        if (mounted) {
                          await _load();
                        }
                      },
                      onExport: () => NotesExportScreen.open(
                        context,
                        workId: fic.work.id,
                        workTitle: fic.work.title,
                      ),
                      onCopy: () => _copyLink(fic),
                    ),
                const SizedBox(height: 16),
                Text(
                  tr('screen.dashboard.removed.fics.screen.fic_can_come_back_on_ao3'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}

class _RemovedCard extends StatelessWidget {
  const _RemovedCard({
    required this.fic,
    required this.date,
    required this.onOpen,
    required this.onExport,
    required this.onCopy,
  });

  final RemovedFic fic;
  final DateFormat date;
  final VoidCallback onOpen;
  final VoidCallback onExport;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Work work = fic.work;
    return Card(
      key: ValueKey<String>('removed-fic-${work.id}'),
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              work.title,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              work.authorLine,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                StatusChipSmall(
                  text: fic.removedAt == null
                      ? tr('screen.author.author.catalog.screen.gone_from_ao3')
                      : tr(
                          'screen.dashboard.removed.fics.screen.gone_from_ao3_since_value1',
                          <String, String>{
                              'value1': date.format(fic.removedAt!)
                            }),
                ),
                if (fic.highlights > 0)
                  StatusChipSmall(
                      text: tr(
                          'screen.dashboard.removed.fics.screen.value1_highlights',
                          <String, String>{'value1': '${fic.highlights}'})),
                if (fic.hasNote)
                  StatusChipSmall(
                      text: tr('screen.dashboard.removed.fics.screen.my_note')),
                if (work.isDownloaded)
                  StatusChipSmall(
                      text: tr(
                          'screen.dashboard.removed.fics.screen.file_saved')),
                if (fic.place.isNotEmpty) StatusChipSmall(text: fic.place),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                TextButton.icon(
                  key: ValueKey<String>('removed-open-${work.id}'),
                  onPressed: onOpen,
                  icon: const Icon(Icons.menu_book_outlined, size: 18),
                  label: Text(
                      tr('screen.reading.reading.plan.screen.open_the_fic')),
                ),
                TextButton.icon(
                  key: ValueKey<String>('removed-export-${work.id}'),
                  onPressed: onExport,
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: Text(tr(
                      'screen.dashboard.removed.fics.screen.export_its_highlights')),
                ),
                TextButton.icon(
                  onPressed: onCopy,
                  icon: const Icon(Icons.link, size: 18),
                  label: Text(
                      tr('screen.dashboard.removed.fics.screen.copy_the_link')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A small label on a card, such as "My note".
class StatusChipSmall extends StatelessWidget {
  const StatusChipSmall({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: theme.textTheme.labelSmall),
    );
  }
}
