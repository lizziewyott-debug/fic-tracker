/// One search box for the whole library.
///
/// It looks in titles, authors, tags, my notes, my highlights and quotes, my
/// reviews, and the words of the stories saved on this device. Each result says
/// where it matched, and a tap opens that fic.
///
/// It only reads. It never changes a fic, and nothing leaves the device.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/search/global_search.dart';
import '../../core/search/text_index.dart';
import '../../theme/palettes.dart';
import '../bulk/screen_selection.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialQuery = ''});

  /// Words to look for at once, when the library search box sent them here.
  final String initialQuery;

  static Future<void> open(BuildContext context, {String initialQuery = ''}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => SearchScreen(initialQuery: initialQuery),
      ),
    );
  }

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with BulkListSelection<SearchScreen> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _debounce;

  Set<SearchKind> _kinds = GlobalSearch.allKinds;
  bool _includeHidden = false;

  List<SearchHit> _hits = const <SearchHit>[];
  bool _searching = false;
  String? _problem;
  int _asked = 0;

  int _notIndexed = 0;
  bool _indexing = false;
  bool _stopIndex = false;
  int _indexDone = 0;
  int _indexTotal = 0;

  @override
  void initState() {
    super.initState();
    _text.text = widget.initialQuery;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _countFiles();
      if (_text.text.trim().isNotEmpty) {
        _run();
      } else {
        _focus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _countFiles() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    try {
      final int count = await TextIndex(scope.database).unindexedFileCount();
      if (mounted) {
        setState(() => _notIndexed = count);
      }
    } on Object {
      // A count that cannot be read only hides the offer; search still works.
    }
  }

  void _onChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _run);
  }

  Future<void> _run() async {
    final String query = _text.text.trim();
    final int asked = ++_asked;
    if (query.isEmpty) {
      setState(() {
        _hits = const <SearchHit>[];
        _searching = false;
        _problem = null;
      });
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() {
      _searching = true;
      _problem = null;
    });
    try {
      final List<SearchHit> hits = await GlobalSearch(scope.database).search(
        query,
        kinds: _kinds,
        includeHidden: _includeHidden,
      );
      if (!mounted || asked != _asked) {
        return;
      }
      setState(() {
        _hits = hits;
        _searching = false;
      });
    } on Object catch (error) {
      if (!mounted || asked != _asked) {
        return;
      }
      setState(() {
        _searching = false;
        _problem = tr(
            'screen.search.search.screen.the_search_could_not_finish_value1',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  /// Reads the saved story files once, so a later search can look inside them.
  Future<void> _prepareFiles() async {
    if (_indexing) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() {
      _indexing = true;
      _stopIndex = false;
      _indexDone = 0;
      _indexTotal = _notIndexed;
    });
    try {
      final TextIndexReport report =
          await TextIndex(scope.database).buildMissing(
        onProgress: (int done, int total) {
          if (mounted) {
            setState(() {
              _indexDone = done;
              _indexTotal = total;
            });
          }
        },
        stop: () => _stopIndex,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _indexing = false;
        _problem = report.problems.isEmpty
            ? null
            : tr('screen.search.search.screen.some_files_could_not_be_read',
                <String, String>{'value1': report.problems.first});
      });
      await _countFiles();
      if (_text.text.trim().isNotEmpty) {
        await _run();
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _indexing = false;
          _problem = tr(
              'screen.search.search.screen.the_saved_files_could_not_be',
              <String, String>{'value1': describeProblem(error).message});
        });
      }
    }
  }

  void _toggleKind(SearchKind kind, bool on) {
    setState(() {
      if (on) {
        _kinds = <SearchKind>{..._kinds, kind};
      } else {
        _kinds = <SearchKind>{..._kinds}..remove(kind);
      }
    });
    _run();
  }

  @override
  Future<void> onBulkDone() => _run();

  Future<void> _openHit(SearchHit hit) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => WorkDetailScreen(workId: hit.workId),
      ),
    );
    if (mounted) {
      _run();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);

    return Scaffold(
      appBar: AppBar(title: Text(tr('help.finding.title'))),
      body: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _focus.requestFocus,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              _focus.requestFocus,
        },
        child: Focus(
          autofocus: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: TextField(
                  key: const ValueKey<String>('search-everything-field'),
                  controller: _text,
                  focusNode: _focus,
                  autofocus: true,
                  onChanged: _onChanged,
                  onSubmitted: (String _) => _run(),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: tr(
                        'screen.search.search.screen.title_author_tag_note_quote_review'),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _text.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: tr(
                                'screen.search.search.screen.clear_the_search'),
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _text.clear();
                              _run();
                              _focus.requestFocus();
                            },
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final SearchKind kind in SearchKind.values)
                      FilterChip(
                        key: ValueKey<String>('search-kind-${kind.name}'),
                        label: Text(kind.label),
                        selected: _kinds.contains(kind),
                        onSelected: (bool on) => _toggleKind(kind, on),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        tr('screen.search.search.screen.blocked_tags_and_spoiler_control_apply'),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: palette.mutedText),
                      ),
                    ),
                    Checkbox(
                      key: const ValueKey<String>('search-include-hidden'),
                      value: _includeHidden,
                      onChanged: (bool? value) {
                        setState(() => _includeHidden = value ?? false);
                        _run();
                      },
                    ),
                    Flexible(
                      child: Text(
                        tr('screen.search.search.screen.include_hidden_and_removed_fics'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              if (_kinds.contains(SearchKind.fileText) && _notIndexed > 0)
                _fileNotice(theme, palette),
              const Divider(height: 12),
              Expanded(child: _results(theme, palette)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fileNotice(ThemeData theme, AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: palette.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _indexing
                  ? tr(
                      'screen.search.search.screen.reading_saved_fics_value1_of_value2',
                      <String, String>{
                          'value1': '$_indexDone',
                          'value2': '$_indexTotal'
                        })
                  : tr(
                      'screen.search.search.screen.value1_saved_fics_are_not_ready',
                      <String, String>{'value1': '$_notIndexed'}),
              key: const ValueKey<String>('search-index-line'),
              style: theme.textTheme.bodySmall,
            ),
            if (_indexing) ...<Widget>[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: _indexTotal <= 0 ? null : _indexDone / _indexTotal,
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => setState(() => _stopIndex = true),
                child: Text(tr('screen.author.author.catalog.screen.stop')),
              ),
            ] else
              TextButton(
                key: const ValueKey<String>('search-prepare-files'),
                onPressed: _prepareFiles,
                child: Text(
                    tr('screen.search.search.screen.read_the_saved_files_now')),
              ),
          ],
        ),
      ),
    );
  }

  Widget _results(ThemeData theme, AppPalette palette) {
    if (_problem != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          _problem!,
          key: const ValueKey<String>('search-problem'),
          style: TextStyle(color: theme.colorScheme.error),
        ),
      );
    }
    if (_searching && _hits.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_text.text.trim().isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          tr('screen.search.search.screen.type_word_to_look_in_your'),
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    if (_hits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          tr('screen.search.search.screen.no_fic_matched_value1_try_fewer',
              <String, String>{'value1': _text.text.trim()}),
          key: const ValueKey<String>('search-empty'),
        ),
      );
    }
    final int fics = _hits.map((SearchHit h) => h.workId).toSet().length;
    final Set<int> seen = <int>{};
    bindShown(<int>[
      for (final SearchHit hit in _hits)
        if (seen.add(hit.workId)) hit.workId,
    ]);
    return Column(
      children: <Widget>[
        bulkBar(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Semantics(
            liveRegion: true,
            child: Text(
              tr(
                  'screen.search.search.screen.value1_results_in_value2_fics',
                  <String, String>{
                    'value1': '${_hits.length}',
                    'value2': '$fics'
                  }),
              key: const ValueKey<String>('search-count'),
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _hits.length,
            itemBuilder: (BuildContext context, int index) {
              final SearchHit hit = _hits[index];
              return dragItem(
                hit.workId,
                ListTile(
                  key: ValueKey<String>('search-hit-${hit.kind.name}-$index'),
                  selected: selection.contains(hit.workId),
                  leading: Icon(_iconFor(hit.kind), size: 20),
                  title: Text(
                    hit.ficTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    <String>[
                      hit.kind.label,
                      if (hit.authorName.trim().isNotEmpty) hit.authorName,
                      if (hit.chapter != null) hit.chapter!,
                      if (hit.matchText.trim().isNotEmpty) hit.matchText,
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: hit.matchText.trim().isNotEmpty,
                  onTap: () {
                    if (!tapOpensId(hit.workId)) {
                      return;
                    }
                    _openHit(hit);
                  },
                  onLongPress: () {
                    selection.toggle(hit.workId);
                    loadSelected();
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  static IconData _iconFor(SearchKind kind) {
    switch (kind) {
      case SearchKind.title:
        return Icons.title;
      case SearchKind.author:
        return Icons.person_outline;
      case SearchKind.tag:
        return Icons.sell_outlined;
      case SearchKind.note:
        return Icons.sticky_note_2_outlined;
      case SearchKind.quote:
        return Icons.format_quote;
      case SearchKind.review:
        return Icons.rate_review_outlined;
      case SearchKind.fileText:
        return Icons.description_outlined;
      case SearchKind.tagGroup:
        return Icons.folder_special_outlined;
    }
  }
}
