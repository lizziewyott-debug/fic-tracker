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
import '../../core/sync/status_choice_store.dart';
import 'work_edit_screen.dart';
import 'work_extras_card.dart';
import 'work_gone_card.dart';
import 'content_notes_card.dart';
import 'related_works_card.dart';
import 'work_review_card.dart';
import 'work_stage2_card.dart';
import 'work_format.dart';
import '../../core/i18n/strings.dart';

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
        _error = tr(
            'screen.reader.reader.details.panel.the_library_could_not_be_read',
            <String, String>{'value1': describeProblem(error).message});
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
    // A status set by hand is my choice: keep it in a later sync.
    await rememberManualChoice(scope.settingsDao, <int>[id]);

    await _load();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(tr(
              'screen.work.work.detail.screen.status_set_to_value1',
              <String, String>{'value1': status.label}))),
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
      SnackBar(
          content: Text(tr(
              'screen.work.work.detail.screen.link_copied_to_the_clipboard'))),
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
        appBar:
            AppBar(title: Text(tr('screen.looking.looking.back.screen.fic'))),
        body: EmptyState(
          icon: Icons.search_off,
          title: tr('screen.work.work.detail.screen.this_fic_is_not_in_your'),
          message: _error ??
              tr('screen.work.work.detail.screen.it_may_have_been_removed_from'),
          action: FilledButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child:
                Text(tr('screen.work.work.detail.screen.back_to_the_library')),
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
                ? tr('screen.work.work.detail.screen.remove_from_favourites')
                : tr('screen.work.work.detail.screen.add_to_favourites'),
            icon: Icon(
              work.isFavorite ? Icons.star : Icons.star_border,
              color: work.isFavorite ? palette.accent : null,
            ),
            onPressed: _toggleFavorite,
          ),
          PopupMenuButton<ReadingStatus>(
            tooltip: tr('screen.work.work.detail.screen.change_reading_status'),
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
            tooltip: tr('screen.work.work.detail.screen.read_this_story'),
            icon: const Icon(Icons.chrome_reader_mode_outlined),
            onPressed: _read,
          ),
          IconButton(
            tooltip: tr('screen.work.work.detail.screen.edit_this_fic'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: _edit,
          ),
          if (work.bookmarkId != null)
            IconButton(
              tooltip: tr('help.tags.title'),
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
          _bookmarkSection(context, work),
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
      title: tr('screen.work.work.detail.screen.the_fic'),
      children: <Widget>[
        _InfoRow(
            label: tr('screen.work.work.detail.screen.author'),
            value: work.authorLine),
        if (work.seriesName != null && work.seriesName!.trim().isNotEmpty)
          _InfoRow(
            label: tr('settings.organize.series'),
            value: work.seriesPosition == null
                ? work.seriesName!
                : tr(
                    'screen.work.work.detail.screen.value1_part_value2',
                    <String, String>{
                        'value1': work.seriesName!,
                        'value2': '${work.seriesPosition}'
                      }),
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
              label: tr('screen.reader.reader.details.panel.fandoms'),
              tags: work.fandoms,
              emphasis: true,
              kind: TagKind.fandom,
            ),
          if (work.relationships.isNotEmpty)
            _TagRow(
              label: tr('screen.reader.reader.details.panel.relationships'),
              tags: work.relationships,
              mainPairing: work.mainPairing,
              kind: TagKind.relationship,
            ),
          if (characters.isNotEmpty)
            _TagRow(
                label: tr('screen.reader.reader.details.panel.characters'),
                tags: characters),
          if (freeform.isNotEmpty)
            _TagRow(
                label: tr('screen.reader.reader.details.panel.additional_tags'),
                tags: freeform),
          if (warnings.isNotEmpty)
            _TagRow(
                label: tr('screen.reader.reader.details.panel.warnings'),
                tags: warnings),
        ],
        _InfoRow(
            label: tr('screen.reader.reader.details.panel.rating'),
            value:
                work.rating ?? tr('screen.work.work.detail.screen.not_rated')),
        _InfoRow(
            label: tr('language.title'),
            value:
                work.language ?? tr('screen.work.work.detail.screen.unknown')),
        _InfoRow(
            label: tr('screen.browse.tag.page.screen.words'),
            value: formatWordCount(work.wordCount)),
        _InfoRow(
          label: tr('screen.work.work.detail.screen.chapters'),
          value: work.chapterLabel.isEmpty
              ? tr('screen.work.work.detail.screen.unknown')
              : work.chapterLabel,
        ),
        _InfoRow(
            label: tr('screen.work.work.detail.screen.fic_status'),
            value: work.workStatus.label),
        _InfoRow(
            label: tr('screen.work.work.detail.screen.last_updated'),
            value: formatDate(work.lastUpdated)),
        if (work.isExternal)
          _InfoRow(
              label: tr('screen.work.work.detail.screen.kind'),
              value: tr('screen.work.work.detail.screen.external_bookmark')),
      ],
    );
  }

  /// "Finish by this day": the reading plan for this fic.
  Widget _planCard(BuildContext context, Work work) {
    final int? id = work.id;
    return _Section(
      title: tr('screen.reading.reading.plan.screen.reading_plan'),
      children: <Widget>[
        Text(
          tr('screen.work.work.detail.screen.choose_the_day_you_want_to'),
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
          label: Text(
              tr('screen.work.work.detail.screen.reading_plan_for_this_fic')),
        ),
      ],
    );
  }

  Widget _readingSection(BuildContext context, Work work, AppPalette palette) {
    final StatusColors colors = statusColorsFor(palette);
    return _Section(
      title: tr('screen.work.work.detail.screen.my_reading'),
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
                label: tr('screen.bulk.bulk.bar.favourite'),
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
          tr('screen.work.work.detail.screen.value1_through',
              <String, String>{'value1': '${(work.progress * 100).round()}'}),
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: palette.mutedText),
        ),
        const SizedBox(height: 10),
        _InfoRow(
            label: tr('screen.bulk.bulk.bar.date_started'),
            value: formatDate(work.dateStarted)),
        _InfoRow(
            label: tr('screen.bulk.bulk.bar.date_finished'),
            value: formatDate(work.dateFinished)),
        _InfoRow(
            label: tr('screen.work.work.detail.screen.times_read'),
            value: formatNumber(work.timesRead)),
        if (work.recommendedBy != null && work.recommendedBy!.trim().isNotEmpty)
          _InfoRow(
              label: tr('screen.work.work.detail.screen.recommended_by'),
              value: work.recommendedBy!),
        if (work.bookmarkTags.isNotEmpty)
          _TagRow(
              label: tr('screen.reader.reader.details.panel.bookmark_tags'),
              tags: work.bookmarkTags,
              emphasis: true,
              bookmark: true),
        if (work.customLabels.isNotEmpty)
          _TagRow(
              label: tr('screen.reader.reader.details.panel.my_labels'),
              tags: work.customLabels),
      ],
    );
  }

  /// AO3's own bookmark details, kept separate from my notes and tags.
  Widget _bookmarkSection(BuildContext context, Work work) {
    final String? bookmarkNote = work.bookmarkNotes?.trim();
    final bool hasNote = bookmarkNote != null && bookmarkNote.isNotEmpty;
    final bool hasCollections = work.bookmarkCollections != null &&
        work.bookmarkCollections!.trim().isNotEmpty;
    if (!hasNote &&
        work.bookmarkedAt == null &&
        !hasCollections &&
        !work.bookmarkPrivate &&
        !work.bookmarkRec) {
      return const SizedBox.shrink();
    }
    final String yes = tr('screen.work.work.detail.screen.yes');
    return _Section(
      title: tr('screen.work.work.detail.screen.ao3_bookmark'),
      children: <Widget>[
        if (hasNote) ...<Widget>[
          Text(
            tr('screen.work.work.detail.screen.ao3_bookmark_note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          SelectableText(
            bookmarkNote,
            key: const ValueKey<String>('ao3-bookmark-note'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
        ],
        if (work.bookmarkedAt != null)
          _InfoRow(
            label: tr('screen.work.work.detail.screen.bookmarked_on'),
            value: formatDate(work.bookmarkedAt),
          ),
        if (hasCollections)
          _InfoRow(
            label: tr('screen.work.work.detail.screen.bookmark_collections'),
            value: work.bookmarkCollections!,
          ),
        if (work.bookmarkPrivate)
          _InfoRow(
            label: tr('screen.work.work.detail.screen.private_bookmark'),
            value: yes,
          ),
        if (work.bookmarkRec)
          _InfoRow(
            label: tr('screen.work.work.detail.screen.recommended_bookmark'),
            value: yes,
          ),
      ],
    );
  }

  Widget _notesSection(BuildContext context, Work work) {
    final bool hasNotes = work.notes != null && work.notes!.trim().isNotEmpty;
    final bool dropped = work.isDropped;
    return _Section(
      title: tr('help.notes.topic'),
      children: <Widget>[
        SelectableText(
          hasNotes
              ? work.notes!
              : tr('screen.work.work.detail.screen.no_notes_yet'),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (dropped) ...<Widget>[
          const Divider(height: 20),
          _InfoRow(
            label: tr('screen.work.work.detail.screen.why_stopped'),
            value: (work.dropReason == null || work.dropReason!.trim().isEmpty)
                ? tr('screen.reading.currently.reading.screen.not_recorded')
                : work.dropReason!,
          ),
          _InfoRow(
            label: tr('screen.work.work.detail.screen.where_stopped'),
            value: (work.droppedAtChapter == null ||
                    work.droppedAtChapter!.trim().isEmpty)
                ? tr('screen.reading.currently.reading.screen.not_recorded')
                : work.droppedAtChapter!,
          ),
        ],
        const SizedBox(height: 6),
        Text(
          tr('screen.work.work.detail.screen.notes_stay_on_this_device_nothing'),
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
      title: tr('settings.downloads.open'),
      children: <Widget>[
        if (_downloading) ...<Widget>[
          const LinearProgressIndicator(),
          const SizedBox(height: 10),
        ],
        if (current == null)
          Text(
            tr('screen.work.work.detail.screen.no_file_saved_on_this_device'),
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
            label: tr('screen.work.work.detail.screen.saved'),
            value: tr('screen.app.value1_value2', <String, String>{
              'value1': DateFormat.yMMMd()
                  .add_Hm()
                  .format(current.record.downloadedAt),
              'value2': sizeLabel(current.record.sizeBytes)
            }),
          ),
          _InfoRow(
              label: tr('screen.work.work.detail.screen.file'),
              value: current.record.filePath),
          if ((current.record.note ?? '').isNotEmpty)
            _InfoRow(
                label: tr('screen.work.work.detail.screen.note'),
                value: current.record.note!),
          if (current.state == FileState.outdated)
            Text(
              tr('screen.work.work.detail.screen.ao3_has_newer_version_of_this'),
              style: theme.textTheme.bodySmall,
            ),
          if (current.state == FileState.missing)
            Text(
              tr('screen.work.work.detail.screen.this_file_is_not_on_the'),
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
                label: Text(tr('screen.work.work.detail.screen.read_now')),
              ),
            if (current == null)
              PopupMenuButton<DownloadFormat>(
                key: const ValueKey<String>('work-download'),
                enabled:
                    !_downloading && !work.isExternal && work.ao3Id != null,
                tooltip: tr(
                    'screen.work.work.detail.screen.download_this_fic_from_ao3'),
                onSelected: _download,
                itemBuilder: (BuildContext context) =>
                    <PopupMenuEntry<DownloadFormat>>[
                  for (final DownloadFormat format in kDownloadFormats)
                    PopupMenuItem<DownloadFormat>(
                      value: format,
                      child: Text(tr(
                          'screen.work.work.detail.screen.download_value1',
                          <String, String>{'value1': format.label})),
                    ),
                ],
                child: Chip(
                  avatar: const Icon(Icons.download, size: 18),
                  label:
                      Text(tr('screen.reader.reader.screen.download_from_ao3')),
                ),
              )
            else
              OutlinedButton.icon(
                key: const ValueKey<String>('work-download-again'),
                onPressed: _downloading
                    ? null
                    : () => _download(current.record.format),
                icon: const Icon(Icons.download),
                label:
                    Text(tr('screen.work.work.detail.screen.download_again')),
              ),
            OutlinedButton.icon(
              key: const ValueKey<String>('work-link-file'),
              onPressed: _downloading ? null : _linkFile,
              icon: const Icon(Icons.attach_file),
              label: Text(tr('screen.work.work.detail.screen.link_file_have')),
            ),
            if (current != null)
              TextButton.icon(
                onPressed: () => _openFileLocation(current.record.filePath),
                icon: const Icon(Icons.folder_open),
                label:
                    Text(tr('screen.work.work.detail.screen.try_opening_it')),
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
            label: Text(tr('settings.downloads.quotes')),
          ),
        ],
        if (older.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
                tr('screen.work.work.detail.screen.older_copies_value1',
                    <String, String>{'value1': '${older.length}'}),
                style: theme.textTheme.titleSmall),
            children: <Widget>[
              for (final DownloadCheck check in older)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    tr('screen.app.value1_value2', <String, String>{
                      'value1': check.record.format.label,
                      'value2':
                          DateFormat.yMMMd().format(check.record.downloadedAt)
                    }),
                  ),
                  subtitle: Text(
                    tr('screen.app.value1_value2', <String, String>{
                      'value1': sizeLabel(check.record.sizeBytes),
                      'value2': check.state.label
                    }),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 4),
        Text(
          tr('screen.work.work.detail.screen.files_stay_on_this_device_fic'),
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
                  ? tr(
                      'screen.work.work.detail.screen.your_value1_file_is_already_up',
                      <String, String>{
                          'value1': format.label
                        })
                  : tr(
                      'screen.work.work.detail.screen.saved_the_value1_file_for_this',
                      <String, String>{
                          'value1': format.label
                        })
              : (result.error ??
                  tr('screen.reader.reader.screen.the_download_did_not_work')),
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
        dialogTitle: tr(
            'screen.work.work.detail.screen.choose_the_story_file_you_already'),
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
                ? tr(
                    'screen.work.work.detail.screen.linked_value1_for_this_work',
                    <String, String>{
                        'value1': result.format.label
                      })
                : (result.error ??
                    tr('screen.work.work.detail.screen.the_file_could_not_be_linked')),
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
        SnackBar(
            content: Text(tr(
                'screen.work.work.detail.screen.the_file_could_not_be_chosen',
                <String, String>{'value1': describeProblem(error).message}))),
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
        title:
            Text(tr('screen.work.work.detail.screen.open_the_file_yourself')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              tr('screen.work.work.detail.screen.fic_tracker_can_open_this_file'),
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
            label: Text(tr('screen.work.work.detail.screen.copy_the_path')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.close')),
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
            tr('screen.work.work.detail.screen.tags_and_summary_are_hidden_while'),
            style:
                theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          ),
        ),
        TextButton(
          key: const ValueKey<String>('spoiler-show'),
          onPressed: onShow,
          child: Text(tr('screen.work.work.detail.screen.show_anyway')),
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
              label: Text(tr(
                  'screen.work.work.detail.screen.more_fics_by_value1',
                  <String, String>{'value1': '${_catalogAuthor(work)}'})),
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
                  label: tr('screen.work.work.detail.screen.removed_on_ao3'),
                  color: statusColorsFor(palette).dropped,
                  icon: Icons.link_off,
                ),
              if (work.isHidden)
                WorkFlag(
                  label:
                      tr('screen.work.work.detail.screen.hidden_in_my_library'),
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
                    tr('screen.work.work.detail.screen.fic_link'),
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
            tooltip: tr('screen.work.work.detail.screen.copy_link'),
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
    this.bookmark = false,
  });

  final String label;
  final List<Tag> tags;
  final bool emphasis;
  final Tag? mainPairing;

  /// A fandom or a ship tag opens its own page. Other tags open the list.
  final TagKind? kind;

  /// True for my bookmark tags, so a tap filters bookmark tags only.
  final bool bookmark;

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
                        ? tr(
                            'screen.work.work.detail.screen.value1_main_pairing',
                            <String, String>{'value1': tag.name})
                        : tag.name,
                    emphasis: emphasis,
                    name: tag.name,
                    kind: kind,
                    bookmark: bookmark,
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
    this.bookmark = false,
  });

  final String label;
  final String name;
  final bool emphasis;
  final TagKind? kind;
  final bool bookmark;

  bool get _opensPage => kind == TagKind.fandom || kind == TagKind.relationship;

  @override
  Widget build(BuildContext context) {
    final String what = kind == TagKind.relationship
        ? tr('screen.work.work.detail.screen.open_the_ship_page_for_value1',
            <String, String>{'value1': name})
        : (kind == TagKind.fandom
            ? tr(
                'screen.work.work.detail.screen.open_the_fandom_page_for_value1',
                <String, String>{
                    'value1': name
                  })
            : tr('screen.work.work.detail.screen.show_fics_tagged_value1',
                <String, String>{'value1': name}));
    void openTag() => _opensPage
        ? TagPageScreen.open(
            context,
            name,
            isShip: kind == TagKind.relationship,
          )
        : openLibraryForTag(context, name, bookmark: bookmark);
    void more() => showTagMenu(context, name, bookmark: bookmark);
    return Semantics(
      button: true,
      label: what,
      onTap: openTag,
      onLongPress: more,
      child: ExcludeSemantics(
        child: Tooltip(
          message: tr('screen.work.work.detail.screen.value1_hold_for_more',
              <String, String>{'value1': what}),
          excludeFromSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: openTag,
            onLongPress: more,
            onSecondaryTap: more,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: TagPill(label: label, emphasis: emphasis),
            ),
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
      title: Text(tr('screen.work.work.detail.screen.dropped_why_and_where')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _reason,
            decoration: InputDecoration(
              labelText: tr('screen.work.work.detail.screen.why_stopped'),
              helperText: tr('screen.work.work.detail.screen.optional'),
            ),
            maxLines: 2,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _where,
            decoration: InputDecoration(
              labelText: tr('screen.work.work.detail.screen.where_stopped'),
              helperText:
                  tr('screen.work.work.detail.screen.for_example_chapter_12'),
            ),
          ),
          const SizedBox(height: 8),
          Text(tr(
              'screen.work.work.detail.screen.both_are_optional_and_you_can')),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _DropDetails(
              reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(),
              stoppedAt: _where.text.trim().isEmpty ? null : _where.text.trim(),
            ),
          ),
          child: Text(tr('screen.work.work.detail.screen.mark_as_dropped')),
        ),
      ],
    );
  }
}
