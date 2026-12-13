/// One work in full: AO3 details, my reading, notes and downloads.
///
/// There is no delete or remove-bookmark action anywhere on this screen, by
/// design (MASTER_PROMPT.md). A work AO3 removed is flagged and kept.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/ao3/ao3_urls.dart';
import '../../core/downloads/download_models.dart';
import '../../core/models/author.dart';
import '../../core/models/enums.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/reader/book_opener.dart';
import '../../theme/palettes.dart';
import '../../theme/status_colors.dart';
import '../author/author_catalog_screen.dart';
import '../browse/tag_page_screen.dart';
import '../common/status_chip.dart';
import '../reading/reading_plan_screen.dart';
import '../downloads/downloads_screen.dart' show kDownloadFormats;
import '../reader/quotes_screen.dart';
import '../reader/reader_screen.dart';
import '../tags/bookmark_tag_edit_screen.dart';
import '../tags/tag_actions.dart';
import '../../core/org/org_store.dart';
import '../../core/safety/block_filter.dart';
import 'work_edit_screen.dart';
import 'work_extras_card.dart';
import 'work_gone_card.dart';
import 'content_notes_card.dart';
import 'related_works_card.dart';
import 'work_review_card.dart';
import 'work_stage2_card.dart';
import 'work_format.dart';

/// The AO3 name to use for the author catalog, or null when there is none.
String? _catalogAuthor(Work work) {
  for (final Author author in work.authors) {
    final String fromUrl =
        (Ao3Urls.authorNameFromUrl(author.ao3Url ?? '') ?? '').trim();
    if (fromUrl.isNotEmpty) {
      return fromUrl;
    }
    if (author.name.trim().isNotEmpty) {
      return author.name.trim();
    }
  }
  return null;
}

class WorkDetailScreen extends StatefulWidget {
  const WorkDetailScreen({super.key, required this.workId});

  final int workId;

  @override
  State<WorkDetailScreen> createState() => _WorkDetailScreenState();
}

class _WorkDetailScreenState extends State<WorkDetailScreen> {
  Work? _work;
  List<DownloadCheck> _downloads = const <DownloadCheck>[];
  bool _downloading = false;
  bool _loading = true;
  bool _started = false;
  String? _error;

  /// Spoiler control, and whether I asked to see this work's tags anyway.
  bool _spoilers = false;
  bool _revealed = false;

  bool _hideForSpoilers(Work work) => hideForSpoilers(
        spoilersOn: _spoilers,
        status: work.readingStatus,
        revealed: _revealed,
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final Work? work = await scope.workDao.findById(widget.workId);
      final List<DownloadCheck> downloads = work == null
          ? const <DownloadCheck>[]
          : await scope.downloads.checksFor(work);
      final bool spoilers =
          await OrgStore(scope.database, scope.workDao).spoilersOn();
      if (!mounted) {
        return;
      }
      setState(() {
        _work = work;
        _downloads = downloads;
        _spoilers = spoilers;
        _error = null;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _work = null;
        _error = 'The library could not be read: $error';
        _loading = false;
      });
    }
  }

  Future<void> _toggleFavorite() async {
    final Work? work = _work;
    if (work?.id == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await scope.workDao.updateFields(
      work!.id!,
      <String, Object?>{'is_favorite': work.isFavorite ? 0 : 1},
    );
    await _load();
  }

  Future<void> _changeStatus(ReadingStatus status) async {
    final Work? work = _work;
    if (work?.id == null || status == work!.readingStatus) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final int id = work.id!;

    if (status == ReadingStatus.dropped) {
      final _DropDetails? details = await showDialog<_DropDetails>(
        context: context,
        builder: (BuildContext context) => const _DropDialog(),
      );
      if (details == null) {
        return;
      }
      await scope.workDao.setReadingStatus(id, status);
      await scope.workDao.updateFields(id, <String, Object?>{
        'drop_reason': details.reason,
        'dropped_at_chapter': details.stoppedAt,
      });
    } else {
      await scope.workDao.setReadingStatus(id, status);
    }

    await _load();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Status set to ${status.label}.')),
    );
  }

  Future<void> _edit() async {
    final Work? work = _work;
    if (work == null) {
      return;
    }
    final bool? saved = await WorkEditScreen.open(context, work);
    if (saved == true) {
      await _load();
    }
  }

  Future<void> _copyLink(String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Link copied to the clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Work? work = _work;
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (work == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Fic')),
        body: EmptyState(
          icon: Icons.search_off,
          title: 'This fic is not in your library',
          message: _error ??
              'It may have been removed from this library in an earlier '
                  'version. Fic Tracker never deletes a bookmark on its own.',
          action: FilledButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('Back to the library'),
          ),
        ),
      );
    }

    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);

    return Scaffold(
      appBar: AppBar(
        title: Text(work.title, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            tooltip: work.isFavorite
                ? 'Remove from favourites'
                : 'Add to favourites',
            icon: Icon(
              work.isFavorite ? Icons.star : Icons.star_border,
              color: work.isFavorite ? palette.accent : null,
            ),
            onPressed: _toggleFavorite,
          ),
          PopupMenuButton<ReadingStatus>(
            tooltip: 'Change reading status',
            icon: const Icon(Icons.flag_outlined),
            onSelected: _changeStatus,
            itemBuilder: (BuildContext context) => ReadingStatus.values
                .map(
                  (ReadingStatus status) => CheckedPopupMenuItem<ReadingStatus>(
                    value: status,
                    checked: status == work.readingStatus,
                    child: Text(status.label),
                  ),
                )
                .toList(),
          ),
          IconButton(
            tooltip: 'Read this story',
            icon: const Icon(Icons.chrome_reader_mode_outlined),
            onPressed: _read,
          ),
          IconButton(
            tooltip: 'Edit this fic',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _edit,
          ),
          if (work.bookmarkId != null)
            IconButton(
              tooltip: 'Edit my bookmark tags on AO3',
              icon: const Icon(Icons.sell_outlined),
              onPressed: () async {
                // Taken before the wait, so the screen below is told to read
                // the library again without touching this context later.
                final ValueNotifier<int> revision =
                    AppScope.of(context).libraryRevision;
                final bool? saved =
                    await BookmarkTagEditScreen.open(context, <Work>[work]);
                if (saved == true) {
                  revision.value++;
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          _Header(work: work, hideSummary: _hideForSpoilers(work)),
          const SizedBox(height: 12),
          _workSection(context, work),
          WorkExtrasCard(work: work),
          WorkGoneCard(work: work),
          WorkReviewCard(work: work, onChanged: _load),
          _readingSection(context, work, palette),
          WorkStage2Card(work: work, onChanged: _load),
          _notesSection(context, work),
          _planCard(context, work),
          ContentNotesCard(work: work),
          RelatedWorksCard(work: work),
          _downloadsSection(context, work),
        ],
      ),
    );
  }

  Widget _workSection(BuildContext context, Work work) {
    final List<Tag> warnings =
        work.tags.where((Tag t) => t.kind == TagKind.warning).toList();
    final List<Tag> characters =
        work.tags.where((Tag t) => t.kind == TagKind.character).toList();
    final List<Tag> freeform =
        work.tags.where((Tag t) => t.kind == TagKind.freeform).toList();

    return _Section(
      title: 'The fic',
      children: <Widget>[
        _InfoRow(label: 'Author', value: work.authorLine),
        if (work.seriesName != null && work.seriesName!.trim().isNotEmpty)
          _InfoRow(
            label: 'Series',
            value: work.seriesPosition == null
                ? work.seriesName!
                : '${work.seriesName!} · part ${work.seriesPosition}',
          ),
        if (work.workUrl != null && work.workUrl!.trim().isNotEmpty)
          _LinkRow(
            link: work.workUrl!,
            onCopy: () => _copyLink(work.workUrl!),
          ),
        if (_hideForSpoilers(work))
          _SpoilerNote(
            key: const ValueKey<String>('spoiler-note'),
            onShow: () => setState(() => _revealed = true),
          )
        else ...<Widget>[
          if (work.fandoms.isNotEmpty)
            _TagRow(
              label: 'Fandoms',
              tags: work.fandoms,
              emphasis: true,
              kind: TagKind.fandom,
            ),
          if (work.relationships.isNotEmpty)
            _TagRow(
              label: 'Relationships',
              tags: work.relationships,
              mainPairing: work.mainPairing,
              kind: TagKind.relationship,
            ),
          if (characters.isNotEmpty)
            _TagRow(label: 'Characters', tags: characters),
          if (freeform.isNotEmpty)
            _TagRow(label: 'Additional tags', tags: freeform),
          if (warnings.isNotEmpty) _TagRow(label: 'Warnings', tags: warnings),
        ],
        _InfoRow(label: 'Rating', value: work.rating ?? 'Not rated'),
        _InfoRow(label: 'Language', value: work.language ?? 'Unknown'),
        _InfoRow(label: 'Words', value: formatWordCount(work.wordCount)),
        _InfoRow(
          label: 'Chapters',
          value: work.chapterLabel.isEmpty ? 'Unknown' : work.chapterLabel,
        ),
        _InfoRow(label: 'Fic status', value: work.workStatus.label),
        _InfoRow(label: 'Last updated', value: formatDate(work.lastUpdated)),
        if (work.isExternal)
          const _InfoRow(label: 'Kind', value: 'External bookmark'),
      ],
    );
  }

  /// "Finish by this day": the reading plan for this fic.
  Widget _planCard(BuildContext context, Work work) {
    final int? id = work.id;
    return _Section(
      title: 'Reading plan',
      children: <Widget>[
        const Text(
          'Choose the day you want to finish this fic. Fic Tracker works out '
          'how many chapters or words a day that needs, and says when you fall '
          'behind. The plan stays on this device.',
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey<String>('open-reading-plan'),
          onPressed: id == null
              ? null
              : () async {
                  await ReadingPlanScreen.open(context, workId: id);
                  if (context.mounted) {
                    await _load();
                  }
                },
          icon: const Icon(Icons.event_available_outlined, size: 18),
          label: const Text('Reading plan for this fic'),
        ),
      ],
    );
  }

  Widget _readingSection(BuildContext context, Work work, AppPalette palette) {
    final StatusColors colors = statusColorsFor(palette);
    return _Section(
      title: 'My reading',
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            StatusChip.readingStatus(context, work.readingStatus),
            StatusChip.priority(context, work.priority),
            StatusChip.rating(context, work.personalRating),
            if (work.isFavorite)
              StatusChip(
                label: 'Favourite',
                color: palette.accent,
                icon: Icons.star_rounded,
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          formatChapterProgress(
            work.currentChapter,
            work.chaptersPosted,
            work.chaptersTotal,
          ),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: work.progress,
            minHeight: 8,
            backgroundColor: palette.surfaceAlt,
            color: colors.forReadingStatus(work.readingStatus),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${(work.progress * 100).round()}% through',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: palette.mutedText),
        ),
        const SizedBox(height: 10),
        _InfoRow(label: 'Date started', value: formatDate(work.dateStarted)),
        _InfoRow(label: 'Date finished', value: formatDate(work.dateFinished)),
        _InfoRow(label: 'Times read', value: formatNumber(work.timesRead)),
        if (work.recommendedBy != null && work.recommendedBy!.trim().isNotEmpty)
          _InfoRow(label: 'Recommended by', value: work.recommendedBy!),
        if (work.bookmarkTags.isNotEmpty)
          _TagRow(
              label: 'Bookmark tags', tags: work.bookmarkTags, emphasis: true),
        if (work.customLabels.isNotEmpty)
          _TagRow(label: 'My labels', tags: work.customLabels),
      ],
    );
  }

  Widget _notesSection(BuildContext context, Work work) {
    final bool hasNotes = work.notes != null && work.notes!.trim().isNotEmpty;
    final bool dropped = work.isDropped;
    return _Section(
      title: 'Notes',
      children: <Widget>[
        SelectableText(
          hasNotes ? work.notes! : 'No notes yet.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (dropped) ...<Widget>[
          const Divider(height: 20),
          _InfoRow(
            label: 'Why I stopped',
            value: (work.dropReason == null || work.dropReason!.trim().isEmpty)
                ? 'Not recorded'
                : work.dropReason!,
          ),
          _InfoRow(
            label: 'Where I stopped',
            value: (work.droppedAtChapter == null ||
                    work.droppedAtChapter!.trim().isEmpty)
                ? 'Not recorded'
                : work.droppedAtChapter!,
          ),
        ],
        const SizedBox(height: 6),
        Text(
          'Notes stay on this device. Nothing here is sent to AO3.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _downloadsSection(BuildContext context, Work work) {
    final ThemeData theme = Theme.of(context);
    final DownloadCheck? current = _downloads
        .where((DownloadCheck check) => check.record.isCurrent)
        .firstOrNull;
    final List<DownloadCheck> older = _downloads
        .where((DownloadCheck check) => !check.record.isCurrent)
        .toList();
    final bool canRead =
        current != null && BookOpener.canOpen(current.record.format);

    return _Section(
      title: 'Downloads and reading',
      children: <Widget>[
        if (_downloading) ...<Widget>[
          const LinearProgressIndicator(),
          const SizedBox(height: 10),
        ],
        if (current == null)
          Text(
            'No file saved on this device yet.',
            style: theme.textTheme.bodyMedium,
          )
        else ...<Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              StatusChip(
                label: current.record.format.label,
                color: theme.colorScheme.primary,
              ),
              StatusChip(
                label: current.state.label,
                color: switch (current.state) {
                  FileState.missing => theme.colorScheme.error,
                  FileState.outdated => theme.colorScheme.tertiary,
                  _ => theme.colorScheme.secondary,
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          _InfoRow(
            label: 'Saved',
            value:
                '${DateFormat.yMMMd().add_Hm().format(current.record.downloadedAt)} · '
                '${sizeLabel(current.record.sizeBytes)}',
          ),
          _InfoRow(label: 'File', value: current.record.filePath),
          if ((current.record.note ?? '').isNotEmpty)
            _InfoRow(label: 'Note', value: current.record.note!),
          if (current.state == FileState.outdated)
            Text(
              'AO3 has a newer version of this fic. Download again to add the '
              'new copy; the older one is kept.',
              style: theme.textTheme.bodySmall,
            ),
          if (current.state == FileState.missing)
            Text(
              'This file is not on the device any more. The fic stays in your '
              'library with all its notes.',
              style: theme.textTheme.bodySmall,
            ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (canRead)
              FilledButton.icon(
                key: const ValueKey<String>('work-read'),
                onPressed: _read,
                icon: const Icon(Icons.chrome_reader_mode_outlined),
                label: const Text('Read now'),
              ),
            if (current == null)
              PopupMenuButton<DownloadFormat>(
                key: const ValueKey<String>('work-download'),
                enabled:
                    !_downloading && !work.isExternal && work.ao3Id != null,
                tooltip: 'Download this fic from AO3',
                onSelected: _download,
                itemBuilder: (BuildContext context) =>
                    <PopupMenuEntry<DownloadFormat>>[
                  for (final DownloadFormat format in kDownloadFormats)
                    PopupMenuItem<DownloadFormat>(
                      value: format,
                      child: Text('Download ${format.label}'),
                    ),
                ],
                child: const Chip(
                  avatar: Icon(Icons.download, size: 18),
                  label: Text('Download from AO3'),
                ),
              )
            else
              OutlinedButton.icon(
                key: const ValueKey<String>('work-download-again'),
                onPressed: _downloading
                    ? null
                    : () => _download(current.record.format),
                icon: const Icon(Icons.download),
                label: const Text('Download again'),
              ),
            OutlinedButton.icon(
              key: const ValueKey<String>('work-link-file'),
              onPressed: _downloading ? null : _linkFile,
              icon: const Icon(Icons.attach_file),
              label: const Text('Link a file I have'),
            ),
            if (current != null)
              TextButton.icon(
                onPressed: () => _openFileLocation(current.record.filePath),
                icon: const Icon(Icons.folder_open),
                label: const Text('Try opening it'),
              ),
          ],
        ),
        if (_downloads.isNotEmpty) ...<Widget>[
          const Divider(height: 22),
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => const QuotesScreen(),
                ),
              );
            },
            icon: const Icon(Icons.format_quote, size: 18),
            label: const Text('My quotes'),
          ),
        ],
        if (older.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Older copies (${older.length})',
                style: theme.textTheme.titleSmall),
            children: <Widget>[
              for (final DownloadCheck check in older)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    '${check.record.format.label} · '
                    '${DateFormat.yMMMd().format(check.record.downloadedAt)}',
                  ),
                  subtitle: Text(
                    '${sizeLabel(check.record.sizeBytes)} · ${check.state.label}',
                  ),
                ),
            ],
          ),
        const SizedBox(height: 4),
        Text(
          'Files stay on this device. Fic Tracker uses AO3\'s own files, keeps '
          'older copies, and never changes a file it saved.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _read() async {
    await ReaderScreen.open(context, widget.workId);
    if (mounted) {
      await _load();
    }
  }

  Future<void> _download(DownloadFormat format) async {
    final Work? work = _work;
    if (work == null || _downloading) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() => _downloading = true);
    // "Download again" means now, even when the saved copy looks current.
    final DownloadResult result =
        await scope.downloads.downloadOne(work, format, skipCurrent: false);
    if (!mounted) {
      return;
    }
    setState(() => _downloading = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.ok
              ? result.skipped
                  ? 'Your ${format.label} file is already up to date.'
                  : 'Saved the ${format.label} file for this work.'
              : (result.error ?? 'The download did not work.'),
        ),
      ),
    );
    await _load();
  }

  Future<void> _linkFile() async {
    final Work? work = _work;
    if (work == null || _downloading) {
      return;
    }
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: 'Choose the story file you already have',
        type: FileType.custom,
        allowedExtensions: <String>[
          'epub',
          'pdf',
          'mobi',
          'azw3',
          'html',
          'txt',
          'docx'
        ],
      );
      final String? path = picked?.path;
      if (path == null || !mounted) {
        return;
      }
      final AppScope scope = AppScope.of(context);
      setState(() => _downloading = true);
      final DownloadResult result = await scope.downloads.linkFile(
        work,
        path,
        // Android hands over a temporary file, so the story is kept in the
        // app's own folder. A desktop keeps the file where it is.
        copy: Platform.isAndroid || Platform.isIOS,
      );
      if (!mounted) {
        return;
      }
      setState(() => _downloading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.ok
                ? 'Linked ${result.format.label} for this work.'
                : (result.error ?? 'The file could not be linked.'),
          ),
        ),
      );
      await _load();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _downloading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('The file could not be chosen: $error')),
      );
    }
  }

  /// Opens a saved file in the program the device uses for that file type.
  Future<void> _openFileLocation(String path) async {
    if (Platform.isWindows) {
      try {
        await Process.start('explorer.exe', <String>[path]);
        return;
      } on Object {
        // Fall through to the message below.
      }
    }
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Open the file yourself'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Fic Tracker can open this file in the reader for EPUB, PDF, MOBI, '
              'AZW3, HTML, TXT and DOCX. For another file type, open it in a '
              'file manager or another program.',
            ),
            const SizedBox(height: 10),
            SelectableText(path, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: <Widget>[
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: path));
              if (context.mounted) {
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.copy_all_outlined, size: 18),
            label: const Text('Copy the path'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _SpoilerNote extends StatelessWidget {
  const _SpoilerNote({super.key, required this.onShow});

  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            'Tags and summary are hidden while spoiler control is on.',
            style:
                theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          ),
        ),
        TextButton(
          key: const ValueKey<String>('spoiler-show'),
          onPressed: onShow,
          child: const Text('Show anyway'),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.work, this.hideSummary = false});

  final Work work;
  final bool hideSummary;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(work.title, style: theme.textTheme.headlineSmall),
        ),
        const SizedBox(height: 4),
        Text(work.authorLine, style: theme.textTheme.titleSmall),
        if (_catalogAuthor(work) != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey<String>('open-author-catalog'),
              onPressed: () => AuthorCatalogScreen.open(
                context,
                _catalogAuthor(work)!,
              ),
              icon: const Icon(Icons.person_search_outlined, size: 18),
              label: Text('More fics by ${_catalogAuthor(work)}'),
            ),
          ),
        if (work.isDeletedOnAo3 || work.isHidden) ...<Widget>[
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: <Widget>[
              if (work.isDeletedOnAo3)
                WorkFlag(
                  label: 'Removed on AO3',
                  color: statusColorsFor(palette).dropped,
                  icon: Icons.link_off,
                ),
              if (work.isHidden)
                WorkFlag(
                  label: 'Hidden in my library',
                  color: palette.mutedText,
                  icon: Icons.visibility_off_outlined,
                ),
            ],
          ),
        ],
        if (!hideSummary &&
            work.summary != null &&
            work.summary!.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(work.summary!, style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final TextStyle? labelStyle =
        theme.textTheme.bodySmall?.copyWith(color: palette.mutedText);
    final bool narrow = MediaQuery.sizeOf(context).width < 480;

    final Widget labelWidget = Text(label, style: labelStyle);
    final Widget valueWidget =
        SelectableText(value, style: theme.textTheme.bodyMedium);

    if (narrow) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[labelWidget, valueWidget],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: 150, child: labelWidget),
          Expanded(child: valueWidget),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.link, required this.onCopy});

  final String link;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: MediaQuery.sizeOf(context).width < 480 ? 0 : 150,
            child: MediaQuery.sizeOf(context).width < 480
                ? null
                : Text(
                    'Fic link',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: palette.mutedText),
                  ),
          ),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: palette.surfaceAlt,
                borderRadius: BorderRadius.circular(6),
              ),
              child: SelectableText(link, style: theme.textTheme.bodySmall),
            ),
          ),
          IconButton(
            tooltip: 'Copy link',
            icon: const Icon(Icons.copy_all_outlined, size: 18),
            onPressed: onCopy,
          ),
        ],
      ),
    );
  }
}

class _TagRow extends StatelessWidget {
  const _TagRow({
    required this.label,
    required this.tags,
    this.emphasis = false,
    this.mainPairing,
    this.kind,
  });

  final String label;
  final List<Tag> tags;
  final bool emphasis;
  final Tag? mainPairing;

  /// A fandom or a ship tag opens its own page. Other tags open the list.
  final TagKind? kind;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style:
                theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: tags
                .map(
                  (Tag tag) => _TappableTag(
                    label: mainPairing != null && tag.name == mainPairing!.name
                        ? '${tag.name} (main pairing)'
                        : tag.name,
                    emphasis: emphasis,
                    name: tag.name,
                    kind: kind,
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

/// A tag that opens the library when tapped and offers a small menu when held.
class _TappableTag extends StatelessWidget {
  const _TappableTag({
    required this.label,
    required this.name,
    this.emphasis = false,
    this.kind,
  });

  final String label;
  final String name;
  final bool emphasis;
  final TagKind? kind;

  bool get _opensPage => kind == TagKind.fandom || kind == TagKind.relationship;

  @override
  Widget build(BuildContext context) {
    final String what = kind == TagKind.relationship
        ? 'Open the ship page for $name'
        : (kind == TagKind.fandom
            ? 'Open the fandom page for $name'
            : 'Show fics tagged $name');
    return Semantics(
      button: true,
      label: what,
      child: Tooltip(
        message: '$what. Hold for more.',
        child: GestureDetector(
          onTap: () => _opensPage
              ? TagPageScreen.open(
                  context,
                  name,
                  isShip: kind == TagKind.relationship,
                )
              : openLibraryForTag(context, name),
          onLongPress: () => showTagMenu(context, name),
          onSecondaryTap: () => showTagMenu(context, name),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: TagPill(label: label, emphasis: emphasis),
          ),
        ),
      ),
    );
  }
}

class _DropDetails {
  const _DropDetails({this.reason, this.stoppedAt});

  final String? reason;
  final String? stoppedAt;
}

class _DropDialog extends StatefulWidget {
  const _DropDialog();

  @override
  State<_DropDialog> createState() => _DropDialogState();
}

class _DropDialogState extends State<_DropDialog> {
  final TextEditingController _reason = TextEditingController();
  final TextEditingController _where = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    _where.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Dropped: why and where?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _reason,
            decoration: const InputDecoration(
              labelText: 'Why I stopped',
              helperText: 'Optional',
            ),
            maxLines: 2,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _where,
            decoration: const InputDecoration(
              labelText: 'Where I stopped',
              helperText: 'For example: chapter 12',
            ),
          ),
          const SizedBox(height: 8),
          const Text('Both are optional, and you can change them later.'),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _DropDetails(
              reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(),
              stoppedAt: _where.text.trim().isEmpty ? null : _where.text.trim(),
            ),
          ),
          child: const Text('Mark as dropped'),
        ),
      ],
    );
  }
}
