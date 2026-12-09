/// One work in full: AO3 details, my reading, notes and downloads.
///
/// There is no delete or remove-bookmark action anywhere on this screen, by
/// design (MASTER_PROMPT.md). A work AO3 removed is flagged and kept.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/models/enums.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../theme/palettes.dart';
import '../../theme/status_colors.dart';
import '../common/status_chip.dart';
import 'work_edit_screen.dart';
import 'work_format.dart';

class WorkDetailScreen extends StatefulWidget {
  const WorkDetailScreen({super.key, required this.workId});

  final int workId;

  @override
  State<WorkDetailScreen> createState() => _WorkDetailScreenState();
}

class _WorkDetailScreenState extends State<WorkDetailScreen> {
  Work? _work;
  bool _loading = true;
  bool _started = false;
  String? _error;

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
      if (!mounted) {
        return;
      }
      setState(() {
        _work = work;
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
        appBar: AppBar(title: const Text('Work')),
        body: EmptyState(
          icon: Icons.search_off,
          title: 'This work is not in your library',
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
    final AppPalette palette = AppScope.of(context).themes.paletteFor(theme.brightness);

    return Scaffold(
      appBar: AppBar(
        title: Text(work.title, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            tooltip: work.isFavorite ? 'Remove from favourites' : 'Add to favourites',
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
            tooltip: 'Edit this work',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _edit,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          _Header(work: work),
          const SizedBox(height: 12),
          _workSection(context, work),
          _readingSection(context, work, palette),
          _notesSection(context, work),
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
      title: 'The work',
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
        if (work.fandoms.isNotEmpty)
          _TagRow(label: 'Fandoms', tags: work.fandoms, emphasis: true),
        if (work.relationships.isNotEmpty)
          _TagRow(
            label: 'Relationships',
            tags: work.relationships,
            mainPairing: work.mainPairing,
          ),
        if (characters.isNotEmpty) _TagRow(label: 'Characters', tags: characters),
        if (freeform.isNotEmpty) _TagRow(label: 'Additional tags', tags: freeform),
        if (warnings.isNotEmpty) _TagRow(label: 'Warnings', tags: warnings),
        _InfoRow(label: 'Rating', value: work.rating ?? 'Not rated'),
        _InfoRow(label: 'Language', value: work.language ?? 'Unknown'),
        _InfoRow(label: 'Words', value: formatWordCount(work.wordCount)),
        _InfoRow(
          label: 'Chapters',
          value: work.chapterLabel.isEmpty ? 'Unknown' : work.chapterLabel,
        ),
        _InfoRow(label: 'Work status', value: work.workStatus.label),
        _InfoRow(label: 'Last updated', value: formatDate(work.lastUpdated)),
        if (work.isExternal) const _InfoRow(label: 'Kind', value: 'External bookmark'),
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
          _TagRow(label: 'Bookmark tags', tags: work.bookmarkTags, emphasis: true),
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
    return _Section(
      title: 'Downloads',
      children: <Widget>[
        _InfoRow(label: 'Downloaded', value: work.isDownloaded ? 'Yes' : 'Not yet'),
        _InfoRow(
          label: 'Format',
          value: work.downloadFormat?.label ?? '-',
        ),
        _InfoRow(label: 'Downloaded on', value: formatDate(work.downloadedAt)),
        _InfoRow(
          label: 'File location',
          value: (work.filePath == null || work.filePath!.trim().isEmpty)
              ? '-'
              : work.filePath!,
        ),
        const SizedBox(height: 4),
        Text(
          'Downloading arrives in a later stage. Files you already have can be '
          'linked then.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette = AppScope.of(context).themes.paletteFor(theme.brightness);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(work.title, style: theme.textTheme.headlineSmall),
        ),
        const SizedBox(height: 4),
        Text(work.authorLine, style: theme.textTheme.titleSmall),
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
        if (work.summary != null && work.summary!.trim().isNotEmpty) ...<Widget>[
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
    final AppPalette palette = AppScope.of(context).themes.paletteFor(theme.brightness);
    final TextStyle? labelStyle =
        theme.textTheme.bodySmall?.copyWith(color: palette.mutedText);
    final bool narrow = MediaQuery.sizeOf(context).width < 480;

    final Widget labelWidget = Text(label, style: labelStyle);
    final Widget valueWidget = SelectableText(value, style: theme.textTheme.bodyMedium);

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
    final AppPalette palette = AppScope.of(context).themes.paletteFor(theme.brightness);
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
                    'Work link',
                    style: theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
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
  });

  final String label;
  final List<Tag> tags;
  final bool emphasis;
  final Tag? mainPairing;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette = AppScope.of(context).themes.paletteFor(theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: tags
                .map(
                  (Tag tag) => TagPill(
                    label: mainPairing != null && tag.name == mainPairing!.name
                        ? '${tag.name} (main pairing)'
                        : tag.name,
                    emphasis: emphasis,
                  ),
                )
                .toList(),
          ),
        ],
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
