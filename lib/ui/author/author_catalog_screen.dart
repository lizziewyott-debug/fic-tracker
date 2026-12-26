/// An author's catalog: their fics on AO3, with my own markers.
///
/// The page is read only when I open it. It is one AO3 request at a time, at
/// least 5 seconds apart, and AO3's "retry later" is obeyed. Adding a fic to
/// the TBR reads that fic's page through the same queue. Nothing is changed on
/// AO3, and no fic is ever deleted.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/ao3/author_catalog.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/models/work.dart';
import '../../core/sync/sync_service.dart';
import '../../theme/palettes.dart';
import '../bulk/screen_selection.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class AuthorCatalogScreen extends StatefulWidget {
  const AuthorCatalogScreen({super.key, required this.authorName});

  /// The author's AO3 name, as it appears in a link.
  final String authorName;

  static Future<void> open(BuildContext context, String authorName) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            AuthorCatalogScreen(authorName: authorName),
      ),
    );
  }

  @override
  State<AuthorCatalogScreen> createState() => _AuthorCatalogScreenState();
}

class _AuthorCatalogScreenState extends State<AuthorCatalogScreen>
    with BulkListSelection<AuthorCatalogScreen> {
  final List<AuthorCatalogRow> _rows = <AuthorCatalogRow>[];

  /// Fics I added during this visit, so the marker shows without a new read.
  final Set<String> _addedIds = <String>{};

  late String _name = widget.authorName;
  int _page = 1;
  bool _hasNext = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  bool _adding = false;
  bool _stop = false;
  int _done = 0;
  int _toAdd = 0;
  String? _addNote;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(1));
  }

  SyncService? get _sync {
    if (!mounted) {
      return null;
    }
    return AppScope.of(context).syncService;
  }

  Future<void> _load(int page, {bool more = false}) async {
    final SyncService? sync = _sync;
    if (sync == null) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = tr('screen.common.quick.add.dialog.ao3_is_not_switched_on_in');
      });
      return;
    }
    setState(() {
      if (more) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
      _error = null;
    });
    try {
      final AuthorCatalogPage result = await AuthorCatalog(
        sync: sync,
        works: AppScope.of(context).workDao,
      ).load(widget.authorName, page: page);
      if (!mounted) {
        return;
      }
      setState(() {
        _name = result.authorName;
        if (!more) {
          _rows.clear();
        }
        _rows.addAll(result.rows);
        _page = page;
        _hasNext = result.hasNextPage;
        _loading = false;
        _loadingMore = false;
        if (result.notFound) {
          _error = tr(
              'screen.author.author.catalog.screen.ao3_does_not_show_an_author',
              <String, String>{'value1': widget.authorName});
        }
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = _plain(error);
      });
    }
  }

  /// The same words a reader can understand, for each AO3 problem.
  String _plain(Object error) {
    if (error is Ao3RateLimited) {
      return tr('screen.common.quick.add.dialog.ao3_asked_the_app_to_wait');
    }
    if (error is Ao3NeedsSignIn) {
      return tr('screen.common.quick.add.dialog.ao3_needs_you_to_sign_in');
    }
    if (error is Ao3NotFound) {
      return tr(
          'screen.author.author.catalog.screen.ao3_does_not_show_this_page');
    }
    if (error is Ao3NetworkError) {
      return tr(
          'screen.author.author.catalog.screen.ao3_could_not_be_reached_check');
    }
    return tr('screen.author.author.catalog.screen.the_page_could_not_be_read',
        <String, String>{'value1': describeProblem(error).message});
  }

  List<AuthorCatalogRow> get _newRows => <AuthorCatalogRow>[
        for (final AuthorCatalogRow row in _rows)
          if (!row.inLibrary && !_addedIds.contains(row.item.ao3Id)) row,
      ];

  Future<void> _addRows(List<AuthorCatalogRow> targets) async {
    final SyncService? sync = _sync;
    if (sync == null) {
      _say(tr('screen.common.quick.add.dialog.ao3_is_not_switched_on_in'));
      return;
    }
    if (targets.isEmpty) {
      _say(tr('screen.author.author.catalog.screen.every_fic_on_this_page_is'));
      return;
    }
    setState(() {
      _adding = true;
      _stop = false;
      _done = 0;
      _toAdd = targets.length;
      _addNote = null;
    });

    int added = 0;
    int failed = 0;
    String? firstProblem;
    for (final AuthorCatalogRow row in targets) {
      if (_stop) {
        break;
      }
      try {
        final Work? work = await sync.addByLink(
          'https://archiveofourown.org/works/${row.item.ao3Id}',
        );
        if (work == null) {
          failed++;
        } else {
          added++;
          _addedIds.add(row.item.ao3Id);
        }
      } on Ao3RateLimited {
        firstProblem =
            tr('screen.author.author.catalog.screen.ao3_asked_the_app_to_wait');
        break;
      } on Ao3NeedsSignIn {
        firstProblem =
            tr('screen.author.author.catalog.screen.ao3_needs_you_to_sign_in');
        break;
      } on Object catch (error) {
        failed++;
        firstProblem ??= tr(
            'screen.author.author.catalog.screen.one_fic_could_not_be_read',
            <String, String>{'value1': describeProblem(error).message});
      }
      if (!mounted) {
        return;
      }
      setState(() => _done++);
    }

    if (!mounted) {
      return;
    }
    final List<String> parts = <String>[
      added == 1
          ? tr('screen.author.author.catalog.screen.added_fic_to_the_tbr')
          : tr(
              'screen.author.author.catalog.screen.added_value1_fics_to_the_tbr',
              <String, String>{'value1': '$added'}),
      if (failed > 0)
        tr('screen.author.author.catalog.screen.value1_fic_could_not_be_added',
            <String, String>{'value1': '$failed'}),
      if (firstProblem != null) firstProblem,
      if (_stop)
        tr('screen.author.author.catalog.screen.stopped_the_fics_added_so_far'),
    ];
    setState(() {
      _adding = false;
      _addNote = parts.join(' ');
    });
  }

  @override
  Future<void> onBulkDone() async {
    // The page stays as it was read: no new AO3 request. Only the markers
    // that come from this device can change.
    if (mounted) {
      setState(() {});
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _openRow(AuthorCatalogRow row) {
    final int? workId = row.workId;
    if (workId == null) {
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => WorkDetailScreen(workId: workId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
            tr('screen.author.author.catalog.screen.author_value1',
                <String, String>{'value1': _name}),
            overflow: TextOverflow.ellipsis),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _rows.isEmpty
              ? _problem(theme)
              : _catalog(theme),
    );
  }

  Widget _problem(ThemeData theme) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.cloud_off_outlined, size: 40),
              const SizedBox(height: 12),
              Text(
                _error ?? '',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const ValueKey<String>('author-try-again'),
                onPressed: () => _load(_page),
                child: Text(tr('common.tryAgain')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _catalog(ThemeData theme) {
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final NumberFormat number = NumberFormat.decimalPattern();
    final int newCount = _newRows.length;
    bindShown(<int>[
      for (final AuthorCatalogRow row in _rows)
        if (row.workId != null) row.workId!,
    ]);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: <Widget>[
            bulkBar(),
            Text(
              tr('screen.author.author.catalog.screen.fic_tracker_reads_this_page_only'),
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('author-add-all'),
                  onPressed: _adding || newCount == 0
                      ? null
                      : () => _addRows(_newRows),
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: Text(
                    newCount == 0
                        ? tr(
                            'screen.author.author.catalog.screen.all_on_this_page_are_in')
                        : tr(
                            'screen.author.author.catalog.screen.add_value1_new_fic_to_the',
                            <String, String>{'value1': '$newCount'}),
                  ),
                ),
                if (_adding)
                  TextButton.icon(
                    key: const ValueKey<String>('author-stop'),
                    onPressed: () => setState(() => _stop = true),
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: Text(tr('screen.author.author.catalog.screen.stop')),
                  ),
              ],
            ),
            if (_adding) ...<Widget>[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  tr('screen.author.author.catalog.screen.adding_fics_value1_of_value2',
                      <String,
                          String>{'value1': '$_done', 'value2': '$_toAdd'}),
                  key: const ValueKey<String>('author-progress'),
                ),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: _toAdd == 0 ? null : _done / _toAdd,
              ),
            ],
            if (_addNote != null) ...<Widget>[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _addNote!,
                  key: const ValueKey<String>('author-note'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_rows.isEmpty)
              Text(
                tr('screen.author.author.catalog.screen.ao3_shows_no_fics_for_this'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: palette.mutedText),
              ),
            for (final AuthorCatalogRow row in _rows) _rowCard(theme, row),
            if (_hasNext) ...<Widget>[
              const SizedBox(height: 12),
              Center(
                child: OutlinedButton(
                  key: const ValueKey<String>('author-more'),
                  onPressed:
                      _loadingMore ? null : () => _load(_page + 1, more: true),
                  child: Text(
                    _loadingMore
                        ? tr(
                            'screen.author.author.catalog.screen.reading_the_next_page')
                        : tr(
                            'screen.author.author.catalog.screen.more_fics_from_this_author'),
                  ),
                ),
              ),
            ],
            if (_rows.isNotEmpty) const SizedBox(height: 8),
            if (_rows.isNotEmpty)
              Text(
                tr('screen.author.author.catalog.screen.value1_fic_on_this_visit',
                    <String, String>{'value1': number.format(_rows.length)}),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
              ),
          ],
        ),
      ),
    );
  }

  Widget _rowCard(ThemeData theme, AuthorCatalogRow row) {
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final bool inLibrary = row.inLibrary || _addedIds.contains(row.item.ao3Id);
    final List<String> facts = <String>[
      if (row.item.wordCount != null)
        tr('screen.reader.reader.screen.value1_words', <String, String>{
          'value1': NumberFormat.decimalPattern().format(row.item.wordCount)
        }),
      if (row.item.chaptersTotal != null && row.item.chaptersPosted != null)
        tr(
            'screen.author.author.catalog.screen.chapters_value1_value2',
            <String, String>{
              'value1': '${row.item.chaptersPosted}',
              'value2': '${row.item.chaptersTotal}'
            })
      else if (row.item.chaptersPosted != null)
        tr('screen.author.author.catalog.screen.value1_chapter',
            <String, String>{'value1': '${row.item.chaptersPosted}'})
      else if (row.item.isComplete)
        'complete',
    ];
    final bool selected = selection.contains(row.workId ?? -1);
    final Widget card = Card(
      color: selected ? palette.surfaceAlt : palette.surface,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: row.workId == null ? null : () => _openRow(row),
              child: Text(
                row.item.title,
                key: ValueKey<String>('author-title-${row.item.ao3Id}'),
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (row.item.fandoms.isNotEmpty) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                row.item.fandoms,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
              ),
            ],
            if (facts.isNotEmpty) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                facts.join(' · '),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (row.workId != null)
                  Checkbox(
                    key: ValueKey<String>('author-tick-${row.item.ao3Id}'),
                    value: selected,
                    semanticLabel: tr(
                        'screen.author.author.catalog.screen.tick_value1',
                        <String, String>{'value1': row.item.title}),
                    onChanged: (bool? value) {
                      selection.toggle(row.workId!);
                      loadSelected();
                    },
                  ),
                if (inLibrary)
                  _Marker(
                      tr('screen.author.author.catalog.screen.in_my_library'))
                else
                  _Marker(tr(
                      'screen.author.author.catalog.screen.not_in_my_library')),
                if (row.isRead)
                  _Marker(tr('screen.author.author.catalog.screen.read'))
                else if (inLibrary)
                  _Marker(tr('screen.bulk.bulk.bar.unread')),
                if (row.gone)
                  _Marker(
                      tr('screen.author.author.catalog.screen.gone_from_ao3'),
                      strong: true),
                if (!inLibrary) ...<Widget>[
                  const SizedBox(width: 4),
                  TextButton.icon(
                    key: ValueKey<String>('author-add-${row.item.ao3Id}'),
                    onPressed: _adding
                        ? null
                        : () => _addRows(<AuthorCatalogRow>[row]),
                    icon: const Icon(Icons.playlist_add, size: 18),
                    label: Text(
                        tr('screen.author.author.catalog.screen.add_to_tbr')),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
    if (row.workId == null) {
      return card;
    }
    return dragItem(row.workId!, card);
  }
}

/// A small word with a soft background, such as "Read".
class _Marker extends StatelessWidget {
  const _Marker(this.text, {this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: strong ? scheme.errorContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: strong ? scheme.onErrorContainer : scheme.onSurface,
            ),
      ),
    );
  }
}
