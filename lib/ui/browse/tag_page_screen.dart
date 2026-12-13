/// One page for a fandom or a ship.
///
/// It is built from my own library: my fics, the authors I marked favourite,
/// the numbers, how much I have read, my notes and reviews, and a link to AO3's
/// own page for the tag. Nothing is sent anywhere.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/browse/tag_page.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/reviews/work_review.dart';
import '../../core/tags/tag_merge_store.dart';
import '../../core/tags/tag_rules.dart';
import '../../theme/palettes.dart';
import '../author/author_catalog_screen.dart';
import '../work/work_detail_screen.dart';

class TagPageScreen extends StatefulWidget {
  const TagPageScreen({
    super.key,
    required this.name,
    required this.isShip,
  });

  final String name;

  /// True for a relationship tag, false for a fandom.
  final bool isShip;

  static Future<void> open(
    BuildContext context,
    String name, {
    required bool isShip,
  }) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (BuildContext _) => TagPageScreen(name: name, isShip: isShip),
      ));

  @override
  State<TagPageScreen> createState() => _TagPageScreenState();
}

class _TagPageScreenState extends State<TagPageScreen> {
  TagPageData? _data;
  bool _loading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final List<Work> works = await scope.workDao.all();
      final Map<int, WorkReview> reviews =
          await ReviewStore(scope.settingsDao).all();
      final Map<int, String> reviewText = <int, String>{};
      for (final MapEntry<int, WorkReview> entry in reviews.entries) {
        final List<String> parts = <String>[
          if (entry.value.verdict != null) entry.value.verdict!.label,
          if (entry.value.liked.trim().isNotEmpty) entry.value.liked.trim(),
          if (entry.value.notWorked.trim().isNotEmpty)
            entry.value.notWorked.trim(),
        ];
        if (parts.isNotEmpty) {
          reviewText[entry.key] = parts.join(' · ');
        }
      }
      final Map<String, String> merges =
          await TagMergeStore.fromAppDatabase(scope.database).tagGroupMap();
      final TagPageData data = TagPageData.of(
        works,
        name: widget.name,
        isShip: widget.isShip,
        reviews: reviewText,
        tagMerges: merges,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _data = data;
        _loading = false;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _problem = 'This page could not be read: $error';
        });
      }
    }
  }

  Future<void> _openWork(int workId) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext _) => WorkDetailScreen(workId: workId),
    ));
    if (mounted) {
      await _load();
    }
  }

  Future<void> _copyLink() async {
    final TagPageData? data = _data;
    if (data == null) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: data.ao3Url));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('The AO3 link is copied to the clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final TagPageData? data = _data;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isShip ? 'Ship: ${widget.name}' : 'Fandom: ${widget.name}',
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('tag-page-copy-link'),
            tooltip: 'Copy the AO3 tag link',
            onPressed: _copyLink,
            icon: const Icon(Icons.link),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _problem != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_problem!, textAlign: TextAlign.center),
                  ),
                )
              : _body(context, data!),
    );
  }

  Widget _body(BuildContext context, TagPageData data) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final NumberFormat number = NumberFormat.decimalPattern();
    if (data.total == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.sell_outlined, size: 40, color: palette.mutedText),
              const SizedBox(height: 10),
              Text(
                'No fic in your library has this tag yet.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 6),
              Text(
                data.ao3Url,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        _Card(
          title: widget.isShip ? 'This ship' : 'This fandom',
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                _Fact(label: 'Fics', value: number.format(data.total)),
                _Fact(label: 'Words', value: number.format(data.words)),
                _Fact(
                    label: 'Favourites', value: number.format(data.favourites)),
                _Fact(label: 'Read', value: number.format(data.read)),
                _Fact(label: 'Reading', value: number.format(data.reading)),
                _Fact(label: 'Unread', value: number.format(data.unread)),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              label: 'Reading progress',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'You have finished ${(data.readShare * 100).round()}% of '
                    'these fics.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: data.readShare,
                      minHeight: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (data.authors.isNotEmpty)
          _Card(
            title: 'Authors here',
            note: 'Favourites first, then the most fics.',
            children: <Widget>[
              for (final AuthorShare author in data.authors)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline, size: 20),
                  title: Text(author.name),
                  subtitle: Text(
                    author.favourites > 0
                        ? '${author.fics} fics · ${author.favourites} favourite'
                        : '${author.fics} fics',
                  ),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  onTap: () => AuthorCatalogScreen.open(
                    context,
                    author.name,
                  ),
                ),
            ],
          ),
        if (data.topTags.isNotEmpty)
          _Card(
            title: 'Tags these fics share',
            children: <Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final TagCount tag in data.topTags)
                    Chip(
                      label: Text('${tag.name} · ${tag.count}'),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
          ),
        if (data.notes.isNotEmpty)
          _Card(
            title: 'My notes here',
            note: 'Private, on this device only.',
            children: <Widget>[
              for (final TagPageNote note in data.notes.take(12))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    note.isReview
                        ? Icons.rate_review_outlined
                        : Icons.sticky_note_2_outlined,
                    size: 20,
                  ),
                  title: Text(note.title),
                  subtitle: Text(
                    '${note.isReview ? 'My review · ' : ''}${note.text}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _openWork(note.workId),
                ),
            ],
          ),
        _Card(
          title: 'My fics',
          note: 'Reading first, then the rest.',
          children: <Widget>[
            for (final Work work in data.works)
              ListTile(
                key: ValueKey<String>('tag-page-fic-${work.id}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_statusIcon(work.readingStatus), size: 20),
                title: Text(work.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  <String>[
                    if (work.authorLine.isNotEmpty) work.authorLine,
                    work.readingStatus.label,
                    if ((work.wordCount ?? 0) > 0)
                      '${number.format(work.wordCount)} words',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: work.isFavorite
                    ? Icon(Icons.star, size: 16, color: palette.accent)
                    : null,
                onTap: () => _openWork(work.id!),
              ),
          ],
        ),
        _Card(
          title: 'On AO3',
          children: <Widget>[
            SelectableText(
              data.ao3Url,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _copyLink,
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy the AO3 tag link'),
            ),
          ],
        ),
      ],
    );
  }

  static IconData _statusIcon(ReadingStatus status) {
    switch (status) {
      case ReadingStatus.reading:
      case ReadingStatus.rereading:
        return Icons.chrome_reader_mode_outlined;
      case ReadingStatus.read:
        return Icons.check_circle_outline;
      case ReadingStatus.toBeRead:
        return Icons.bookmark_border;
      case ReadingStatus.onHold:
        return Icons.pause_circle_outline;
      case ReadingStatus.dropped:
        return Icons.remove_circle_outline;
      case ReadingStatus.unread:
        return Icons.radio_button_unchecked;
    }
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.children,
    this.note,
  });

  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (note != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(note!, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text('$label · $value', style: theme.textTheme.labelMedium),
    );
  }
}
