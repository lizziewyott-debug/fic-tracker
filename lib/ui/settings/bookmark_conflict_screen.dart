/// Shows bookmark tags or bookmark notes where my edit and AO3 differ.
///
/// My value is kept by the sync. Here I can choose to keep mine or to use
/// AO3's. The choice is saved locally. AO3 is never changed from this screen.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/db/dao/bookmark_conflict_dao.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/bookmark_conflict.dart';
import '../../core/models/enums.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/sync/bookmark_mapper.dart';
import '../../core/sync/bookmark_status.dart';

class BookmarkConflictScreen extends StatefulWidget {
  const BookmarkConflictScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const BookmarkConflictScreen(),
      ),
    );
  }

  @override
  State<BookmarkConflictScreen> createState() => _BookmarkConflictScreenState();
}

class _BookmarkConflictScreenState extends State<BookmarkConflictScreen> {
  bool _loaded = false;
  List<BookmarkConflict> _conflicts = const <BookmarkConflict>[];
  final Map<int, Work?> _works = <int, Work?>{};
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<BookmarkConflict> conflicts =
        await BookmarkConflictDao(scope.database).list();
    final Map<int, Work?> works = <int, Work?>{};
    for (final BookmarkConflict conflict in conflicts) {
      works[conflict.workId] = await scope.workDao.findById(conflict.workId);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _conflicts = conflicts;
      _works
        ..clear()
        ..addAll(works);
      _loaded = true;
    });
  }

  Future<void> _choose(BookmarkConflict conflict,
      {required bool keepMine}) async {
    final AppScope scope = AppScope.of(context);
    final Work? work = await scope.workDao.findById(conflict.workId);
    if (work != null) {
      if (conflict.isTags) {
        final List<String> theirs =
            BookmarkMapper.decodeTagNames(conflict.theirs ?? '[]');
        final List<Tag> workTags =
            work.tags.where((Tag tag) => tag.kind != TagKind.bookmark).toList();
        final List<Tag> bookmarkTags = keepMine
            ? work.bookmarkTags
            : <Tag>[
                for (final String name in theirs)
                  Tag(name: name, kind: TagKind.bookmark),
              ];
        final List<Tag> all = <Tag>[...workTags, ...bookmarkTags];
        final ReadingStatus? tagStatus =
            keepMine ? null : readingStatusFromBookmarkTags(theirs);
        final Work updated = work.copyWith(
          tags: <Tag>[
            for (int i = 0; i < all.length; i++) all[i].copyWith(position: i),
          ],
          readingStatus: tagStatus,
          bookmarkTagsAo3: conflict.theirs ?? '[]',
        );
        await scope.workDao.update(updated);
      } else {
        final String? theirs = conflict.theirs;
        final String? cleanTheirs =
            (theirs == null || theirs.trim().isEmpty) ? null : theirs.trim();
        if (keepMine) {
          await scope.workDao.updateFields(conflict.workId, <String, Object?>{
            'bookmark_notes_ao3': cleanTheirs,
          });
        } else {
          final Work updated = work.copyWith(
            bookmarkNotes: cleanTheirs,
            clearBookmarkNotes: cleanTheirs == null,
            bookmarkNotesAo3: cleanTheirs,
            clearBookmarkNotesAo3: cleanTheirs == null,
          );
          await scope.workDao.update(updated);
        }
      }
    }
    await BookmarkConflictDao(scope.database)
        .remove(conflict.workId, conflict.field);
    scope.libraryRevision.value++;
    if (!mounted) {
      return;
    }
    setState(() => _message = tr('screen.settings.ao3.conflict.saved'));
    await _load();
  }

  String _show(BookmarkConflict conflict, String? raw) {
    if (conflict.isTags) {
      final List<String> names = BookmarkMapper.decodeTagNames(raw ?? '[]');
      return names.isEmpty
          ? tr('screen.settings.ao3.conflict.nothing')
          : names.join(', ');
    }
    final String text = raw?.trim() ?? '';
    return text.isEmpty ? tr('screen.settings.ao3.conflict.nothing') : text;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('screen.settings.ao3.conflict.title'))),
      body: SafeArea(
        child: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(12),
                children: <Widget>[
                  Text(
                    tr('screen.settings.ao3.conflict.note'),
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (_message != null) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      _message!,
                      key: const ValueKey<String>('conflict-message'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (_conflicts.isEmpty)
                    Text(tr('screen.settings.ao3.screen.nothing_new_yet')),
                  for (final BookmarkConflict conflict in _conflicts)
                    Card(
                      key: ValueKey<String>(
                          'conflict-${conflict.workId}-${conflict.field}'),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _works[conflict.workId]?.title ??
                                  tr('screen.settings.ao3.conflict.work_gone'),
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              conflict.isTags
                                  ? tr('screen.settings.ao3.conflict.tags')
                                  : tr('screen.settings.ao3.conflict.notes'),
                              style: theme.textTheme.labelMedium,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${tr('screen.settings.ao3.conflict.mine')}: '
                              '${_show(conflict, conflict.mine)}',
                              style: theme.textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "${tr('screen.settings.ao3.conflict.theirs')}: "
                              '${_show(conflict, conflict.theirs)}',
                              style: theme.textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                FilledButton(
                                  key: ValueKey<String>(
                                      'keep-mine-${conflict.workId}-${conflict.field}'),
                                  onPressed: () =>
                                      _choose(conflict, keepMine: true),
                                  child: Text(tr(
                                      'screen.settings.ao3.conflict.keep_mine')),
                                ),
                                OutlinedButton(
                                  key: ValueKey<String>(
                                      'keep-theirs-${conflict.workId}-${conflict.field}'),
                                  onPressed: () =>
                                      _choose(conflict, keepMine: false),
                                  child: Text(tr(
                                      'screen.settings.ao3.conflict.keep_theirs')),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
