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
import '../../core/i18n/strings.dart';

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
          _problem = tr(
              'screen.browse.tag.page.screen.this_page_could_not_be_read',
              <String, String>{'value1': describeProblem(error).message});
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
      SnackBar(
          content: Text(
              tr('screen.browse.tag.page.screen.the_ao3_link_is_copied_to'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final TagPageData? data = _data;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isShip
              ? tr('screen.browse.tag.page.screen.ship_value1',
                  <String, String>{'value1': widget.name})
              : tr('screen.browse.tag.page.screen.fandom_value1',
                  <String, String>{'value1': widget.name}),
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('tag-page-copy-link'),
            tooltip: tr('screen.browse.tag.page.screen.copy_the_ao3_tag_link'),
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
                tr('screen.browse.tag.page.screen.no_fic_in_your_library_has'),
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
          title: widget.isShip
              ? tr('screen.browse.tag.page.screen.this_ship')
              : tr('screen.browse.tag.page.screen.this_fandom'),
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                _Fact(
                    label: tr('screen.browse.tag.page.screen.fics'),
                    value: number.format(data.total)),
                _Fact(
                    label: tr('screen.browse.tag.page.screen.words'),
                    value: number.format(data.words)),
                _Fact(
                    label: tr('screen.browse.tag.page.screen.favourites'),
                    value: number.format(data.favourites)),
                _Fact(
                    label: tr('screen.author.author.catalog.screen.read'),
                    value: number.format(data.read)),
                _Fact(
                    label: tr('help.reading.topic'),
                    value: number.format(data.reading)),
                _Fact(
                    label: tr('screen.bulk.bulk.bar.unread'),
                    value: number.format(data.unread)),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              label: tr('screen.browse.tag.page.screen.reading_progress'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    tr(
                        'screen.browse.tag.page.screen.you_have_finished_value1_of_these',
                        <String, String>{
                          'value1': '${(data.readShare * 100).round()}'
                        }),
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
            title: tr('screen.browse.tag.page.screen.authors_here'),
            note: tr(
                'screen.browse.tag.page.screen.favourites_first_then_the_most_fics'),
            children: <Widget>[
              for (final AuthorShare author in data.authors)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline, size: 20),
                  title: Text(author.name),
                  subtitle: Text(
                    author.favourites > 0
                        ? tr(
                            'screen.browse.tag.page.screen.value1_fics_value2_favourite',
                            <String, String>{
                                'value1': '${author.fics}',
                                'value2': '${author.favourites}'
                              })
                        : tr('screen.notes.author.notes.screen.value1_fics',
                            <String, String>{'value1': '${author.fics}'}),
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
            title: tr('screen.browse.tag.page.screen.tags_these_fics_share'),
            children: <Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final TagCount tag in data.topTags)
                    Chip(
                      label: Text(tr(
                          'screen.app.value1_value2', <String, String>{
                        'value1': tag.name,
                        'value2': '${tag.count}'
                      })),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
          ),
        if (data.notes.isNotEmpty)
          _Card(
            title: tr('screen.browse.tag.page.screen.my_notes_here'),
            note:
                tr('screen.browse.tag.page.screen.private_on_this_device_only'),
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
                    tr(
                        'screen.export.import.screen.value1_value2',
                        <String, String>{
                          'value1': note.isReview
                              ? tr('screen.browse.tag.page.screen.my_review')
                              : '',
                          'value2': note.text
                        }),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _openWork(note.workId),
                ),
            ],
          ),
        _Card(
          title: tr('screen.browse.tag.page.screen.my_fics'),
          note: tr('screen.browse.tag.page.screen.reading_first_then_the_rest'),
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
                      tr(
                          'screen.reader.reader.screen.value1_words',
                          <String, String>{
                            'value1': number.format(work.wordCount)
                          }),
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
          title: tr('screen.browse.tag.page.screen.on_ao3'),
          children: <Widget>[
            SelectableText(
              data.ao3Url,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _copyLink,
              icon: const Icon(Icons.copy, size: 18),
              label: Text(
                  tr('screen.browse.tag.page.screen.copy_the_ao3_tag_link')),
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
      case ReadingStatus.pending:
        return Icons.hourglass_empty;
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
      child: Text(
          tr('screen.app.value1_value2',
              <String, String>{'value1': label, 'value2': value}),
          style: theme.textTheme.labelMedium),
    );
  }
}
