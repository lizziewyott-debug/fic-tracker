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
        title: const Text('Merge these copies?'),
        content: Text(
          'Fic Tracker keeps "${keep.title}" and puts the notes of the other '
          '${others.length} cop${others.length == 1 ? 'y' : 'ies'} into it.\n\n'
          'The extra rows leave your library. No bookmark is deleted on AO3. '
          'A backup is made first, so this can be undone from Backups.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Merge'),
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
      await scope.backupService.createBackup(note: 'Before merging duplicates');
      await DuplicateMerger.fromAppDatabase(scope.database).merge(keep, others);
      scope.libraryRevision.value++;
      await _load();
      if (mounted) {
        _say('The copies are merged. A backup was made first.');
      }
    } on BackupException catch (error) {
      _say('No merge was made: the backup failed. ${error.message}');
    } on Object catch (error) {
      _say('The merge did not finish, so nothing changed. $error');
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
      appBar: AppBar(title: const Text('Duplicate works')),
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
                child: const Text('Keep this one'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _copyLine(Work work) {
    final String author = work.authorLine;
    final String notes =
        (work.notes ?? '').trim().isEmpty ? 'no notes' : 'has notes';
    final String place = (work.currentChapter ?? 0) > 0
        ? 'chapter ${work.currentChapter}'
        : 'not started';
    return '$author · $place · $notes';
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
              'No copies found.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Fic Tracker looks for the same AO3 id, the same AO3 link, or '
              'the same title with an author in common.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
