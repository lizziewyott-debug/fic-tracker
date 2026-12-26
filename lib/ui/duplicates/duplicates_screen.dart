/// Duplicate finder: copies of one story, and one merge I control.
///
/// What a merge does:
/// - keeps every note line from every copy;
/// - keeps the newest reading place;
/// - joins the collections, the favourite mark and the shelves;
/// - removes the extra row in my library, after I confirm.
///
/// What it does not do: it never deletes a bookmark on AO3, and it never
/// changes anything on AO3. A backup is made before the merge.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/backup/backup_service.dart';
import '../../core/maintenance/duplicate_finder.dart';
import '../../core/models/work.dart';
import '../../core/i18n/strings.dart';

class DuplicatesScreen extends StatefulWidget {
  const DuplicatesScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const DuplicatesScreen(),
      ),
    );
  }

  @override
  State<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends State<DuplicatesScreen> {
  List<DuplicateGroup> _groups = <DuplicateGroup>[];
  bool _loading = true;
  bool _busy = false;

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
      _groups = findDuplicates(works);
      _loading = false;
    });
  }

  Future<void> _merge(DuplicateGroup group, Work keep) async {
    final List<Work> others = group.works
        .where((Work work) => work.id != keep.id)
        .toList(growable: false);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title:
            Text(tr('screen.duplicates.duplicates.screen.merge_these_copies')),
        content: Text(
          tr(
              'screen.duplicates.duplicates.screen.fic_tracker_keeps_value1_and_puts',
              <String, String>{
                'value1': keep.title,
                'value2': '${others.length}',
                'value3': others.length == 1 ? 'y' : 'ies'
              }),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.bulk.bulk.bar.merge')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    final AppScope scope = AppScope.of(context);
    try {
      await scope.backupService.createBackup(
          note: tr(
              'screen.duplicates.duplicates.screen.before_merging_duplicates'));
      await DuplicateMerger.fromAppDatabase(scope.database).merge(keep, others);
      scope.libraryRevision.value++;
      await _load();
      if (mounted) {
        _say(tr(
            'screen.duplicates.duplicates.screen.the_copies_are_merged_backup_was'));
      }
    } on BackupException catch (error) {
      _say(tr(
          'screen.duplicates.duplicates.screen.no_merge_was_made_the_backup',
          <String, String>{'value1': error.message}));
    } on Object catch (error) {
      _say(tr('screen.duplicates.duplicates.screen.the_merge_did_not_finish_so',
          <String, String>{'value1': describeProblem(error).message}));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title:
              Text(tr('screen.duplicates.duplicates.screen.duplicate_fics'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _busy
              ? const Center(child: CircularProgressIndicator())
              : _groups.isEmpty
                  ? const _Empty()
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 32),
                      itemCount: _groups.length,
                      itemBuilder: (BuildContext context, int index) {
                        return _GroupCard(
                          group: _groups[index],
                          onMerge: _merge,
                        );
                      },
                    ),
    );
  }
}

class _GroupCard extends StatefulWidget {
  const _GroupCard({required this.group, required this.onMerge});

  final DuplicateGroup group;
  final Future<void> Function(DuplicateGroup group, Work keep) onMerge;

  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  int _keep = 0;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Work> works = widget.group.works;
    if (_keep >= works.length) {
      _keep = 0;
    }
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              widget.group.reason.label,
              style: theme.textTheme.labelLarge,
            ),
          ),
          for (int i = 0; i < works.length; i++)
            RadioListTile<int>(
              value: i,
              groupValue: _keep,
              onChanged: (int? value) {
                if (value != null) {
                  setState(() => _keep = value);
                }
              },
              title: Text(works[i].title),
              subtitle: Text(_copyLine(works[i])),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => widget.onMerge(widget.group, works[_keep]),
                child: Text(
                    tr('screen.duplicates.duplicates.screen.keep_this_one')),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _copyLine(Work work) {
    final String author = work.authorLine;
    final String notes = (work.notes ?? '').trim().isEmpty
        ? tr('screen.duplicates.duplicates.screen.no_notes')
        : tr('screen.duplicates.duplicates.screen.has_notes');
    final String place = (work.currentChapter ?? 0) > 0
        ? tr('screen.reader.quotes.screen.chapter_value1',
            <String, String>{'value1': '${work.currentChapter}'})
        : tr('screen.duplicates.duplicates.screen.not_started');
    return tr('screen.duplicates.duplicates.screen.value1_value2_value3',
        <String, String>{'value1': author, 'value2': place, 'value3': notes});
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
              Icons.copy_all_outlined,
              size: 48,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              tr('screen.duplicates.duplicates.screen.no_copies_found'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              tr('screen.duplicates.duplicates.screen.fic_tracker_looks_for_the_same'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
