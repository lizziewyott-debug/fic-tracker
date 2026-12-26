/// The library: search, filters, sort and the list of works.
///
/// Rules from MASTER_PROMPT.md kept here:
/// - offline only: nothing leaves the device;
/// - wide tables only on wide windows, cards on phones and tablets;
/// - keyboard use and screen reader labels;
/// - no delete or remove action exists anywhere on this screen.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/ao3/extras/work_extras.dart';
import '../../core/db/dao/work_dao.dart';
import '../../core/ao3/gone/gone_check.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/org/org_store.dart';
import '../../core/library/bulk_actions.dart';
import '../../core/library/bulk_edit.dart';
import '../../core/library/library_columns.dart';
import '../../core/library/library_display.dart';
import '../../core/library/library_screen_prefs.dart';
import '../../core/library/selection.dart';
import '../../core/models/work_query.dart';
import '../../theme/palettes.dart';
import '../bulk/bulk_bar.dart';
import '../bulk/drag_select.dart';
import '../common/quick_add_dialog.dart';
import '../common/status_chip.dart';
import '../settings/ao3_screen.dart';
import '../search/search_screen.dart';
import '../work/work_detail_screen.dart';
import 'bulk_edit_bar.dart';
import 'column_chooser_dialog.dart';
import 'column_values.dart';
import 'library_controller.dart';
import 'library_display_dialog.dart';
import 'quick_filter_bar.dart';
import 'saved_search_store.dart';
import 'work_cover_card.dart';
import 'saved_searches_sheet.dart';
import 'tag_filter_bar.dart';
import 'work_card.dart';
import 'work_row.dart';
import '../../core/i18n/strings.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.initialQuery, this.screenId});

  /// A filter to start with, such as one tag from a work page. Back returns to
  /// the screen that opened this one.
  final WorkQuery? initialQuery;

  /// Which shell page this is, such as `library.reading`. When set, the sort
  /// and filters are remembered for this screen. Null leaves them unremembered.
  final String? screenId;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'library-search');
  final FocusNode _listFocus = FocusNode(debugLabel: 'library-list');
  final ScrollController _scroll = ScrollController();
  final GlobalKey _selectedKey = GlobalKey();

  LibraryController? _controller;
  Timer? _debounce;
  int _selectedIndex = -1;
  bool _started = false;

  // Which fics I ticked. It keeps them while I scroll, search or filter.
  final SelectionModel _selection = SelectionModel();

  // The ticked fics, read with their authors and tags for the action dialogs.
  List<Work> _bulkWorks = const <Work>[];

  // How many fics the current list holds, including the ones not on screen.
  int _selectableCount = 0;

  // The last bulk change, kept until another one replaces it or I undo it.
  BulkUndo? _lastUndo;

  // A mouse drag over the list ticks each fic it passes.
  late final DragSelectController _drag =
      DragSelectController(onSelect: _dragSelected);

  // Works the last AO3 check found gone. They stay in the list with a badge.
  Set<int> _goneWorks = <int>{};

  // True once the stores have dropped notes for works that left the library.
  bool _pruned = false;

  // The columns I chose, and the words in my own columns.
  LibraryColumnStore? _columnStore;
  ColumnConfig _columns = ColumnConfig.defaults();
  Map<String, Map<String, String>> _customValues =
      <String, Map<String, String>>{};

  // Display choices: row size and grouping, plus saved layouts.
  LibraryDisplayStore? _displayStore;
  LibraryDisplay _display = const LibraryDisplay();

  // Remembered sort and filters for this screen.
  LibraryScreenPrefsStore? _prefsStore;
  bool _prefsReady = false;
  String _lastPrefsSignature = '';

  // Bumped when saved filters change, so the quick filter bar reads them again.
  int _savedFilterVersion = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    final AppScope scope = AppScope.of(context);
    final OrgStore org = OrgStore(scope.database, scope.workDao);
    final LibraryController controller = LibraryController(
      dao: scope.workDao,
      revision: scope.libraryRevision,
      blockLoader: org.blockFilter,
    );
    controller.addListener(_onControllerChanged);
    _controller = controller;
    _loadGoneWorks();
    _scroll.addListener(_onScroll);
    controller.initialize().then((_) async {
      if (!mounted) {
        return;
      }
      final LibraryColumnStore store = LibraryColumnStore(scope.settingsDao);
      final LibraryDisplayStore displayStore =
          LibraryDisplayStore(scope.settingsDao);
      final LibraryScreenPrefsStore prefsStore =
          LibraryScreenPrefsStore(scope.settingsDao);
      final ColumnConfig config = await store.load();
      final Map<String, Map<String, String>> values = await store.allValues();
      final LibraryDisplay display = await displayStore.loadDisplay();
      WorkQuery? start = widget.initialQuery;
      if (widget.screenId != null) {
        final WorkQuery? remembered = await prefsStore.load(widget.screenId!);
        if (remembered != null) {
          start = remembered;
        }
      }
      if (start != null) {
        await controller.setQuery(start);
      } else if (widget.screenId == null) {
        // The last chosen sort is used again next time.
        final String? saved = await scope.settingsDao.read(kTagSortKey);
        if (saved != null && mounted) {
          for (final WorkSort sort in WorkSort.values) {
            if (sort.name == saved && sort != controller.query.sort) {
              await controller.setSort(sort);
            }
          }
        }
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _columnStore = store;
        _displayStore = displayStore;
        _prefsStore = prefsStore;
        _columns = config;
        _customValues = values;
        _display = display;
        _lastPrefsSignature = jsonEncode(libraryQueryToJson(controller.query));
        _prefsReady = true;
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _listFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Reads which works the last check found gone, so a badge can show.
  Future<void> _loadGoneWorks() async {
    final Map<int, GoneCheck> checks =
        await GoneCheckStore(AppScope.of(context).settingsDao).all();
    if (!mounted) {
      return;
    }
    final Set<int> gone = <int>{
      for (final MapEntry<int, GoneCheck> entry in checks.entries)
        if (entry.value.isGone) entry.key,
    };
    if (gone.length == _goneWorks.length && gone.containsAll(_goneWorks)) {
      return;
    }
    setState(() => _goneWorks = gone);
  }

  void _onControllerChanged() {
    if (!mounted) {
      return;
    }
    _loadGoneWorks();
    _pruneStoresOnce();
    final LibraryController? current = _controller;
    if (current != null) {
      // A range and "select all on screen" follow the order I see.
      _selection.setVisible(<int>[
        for (final Work work in current.works)
          if (work.id != null) work.id!,
      ]);
    }
    final LibraryController? latest = _controller;
    if (_prefsReady &&
        widget.screenId != null &&
        latest != null &&
        _prefsStore != null) {
      final String signature = jsonEncode(libraryQueryToJson(latest.query));
      if (signature != _lastPrefsSignature) {
        _lastPrefsSignature = signature;
        unawaited(_prefsStore!.save(widget.screenId!, latest.query));
      }
    }
    final int length = _controller?.works.length ?? 0;
    setState(() {
      // A cheap number until a selection starts; the exact list count is read
      // when the selection bar opens.
      _selectableCount = length;
      if (_selectedIndex >= length) {
        _selectedIndex = length - 1;
      }
    });
  }

  /// Drops extra facts and my own column values for works that are no longer
  /// here. It runs once, and only when the list holds every work, so a filter
  /// or a half-loaded list can never remove a note that is still in use.
  Future<void> _pruneStoresOnce() async {
    if (_pruned || _controller == null) {
      return;
    }
    final LibraryController controller = _controller!;
    if (controller.hasMore || controller.query.hasFilters) {
      return;
    }
    if (controller.works.isEmpty) {
      return;
    }
    _pruned = true;
    final Set<int> live = <int>{
      for (final Work work in controller.works)
        if (work.id != null) work.id!,
    };
    if (live.isEmpty) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await WorkExtrasStore(scope.settingsDao).prune(live);
    final LibraryColumnStore? columns = _columnStore;
    if (columns != null) {
      await columns.pruneValues(live);
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) {
      return;
    }
    if (_scroll.position.extentAfter < 700) {
      _controller?.loadMore();
    }
  }

  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _controller?.setSearch(text);
    });
  }

  void _focusSearch() {
    _searchFocus.requestFocus();
    _search.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _search.text.length,
    );
  }

  void _clearSearch() {
    _debounce?.cancel();
    if (_search.text.isEmpty) {
      _searchFocus.unfocus();
      _listFocus.requestFocus();
      return;
    }
    _search.clear();
    _controller?.setSearch('');
    _listFocus.requestFocus();
  }

  void _moveSelection(int delta) {
    // While I type in the search box, the arrow keys belong to the text.
    if (_searchFocus.hasFocus) {
      return;
    }
    final LibraryController? controller = _controller;
    if (controller == null || controller.works.isEmpty) {
      return;
    }
    setState(() {
      final int next =
          (_selectedIndex + delta).clamp(0, controller.works.length - 1);
      _selectedIndex = next;
    });
    if (controller.hasMore && _selectedIndex >= controller.works.length - 5) {
      controller.loadMore();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? target = _selectedKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.35,
          duration: const Duration(milliseconds: 120),
        );
      }
    });
  }

  void _openSelected() {
    if (_searchFocus.hasFocus || _selectedIndex < 0) {
      return;
    }
    final LibraryController? controller = _controller;
    if (controller == null || _selectedIndex >= controller.works.length) {
      return;
    }
    _openWork(controller.works[_selectedIndex]);
  }

  Future<void> _openWork(Work work) async {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    // AppScope sits above MaterialApp, so the pushed screen can read it.
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => WorkDetailScreen(workId: id),
      ),
    );
    if (mounted) {
      // Details may have changed while the work was open.
      await _controller?.refresh();
    }
  }

  /// Keeps the "Select all in this list (N)" number up to date.
  Future<void> _refreshSelectable() async {
    final LibraryController? controller = _controller;
    if (controller == null || !mounted) {
      return;
    }
    try {
      final int total =
          await AppScope.of(context).workDao.count(controller.query);
      if (mounted && total != _selectableCount) {
        setState(() => _selectableCount = total);
      }
    } on Object {
      // A count that cannot be read only leaves the old number.
    }
  }

  /// Ticks the fics a mouse drag passed over.
  void _dragSelected(Set<int> ids) {
    bool added = false;
    for (final int id in ids) {
      if (!_selection.contains(id)) {
        _selection.add(id);
        added = true;
      }
    }
    if (added) {
      _loadSelection();
      _refreshSelectable();
    }
  }

  /// Ticks or unticks a work for a bulk change. Nothing is changed yet.
  void _toggleBulk(Work work) {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    final bool first = !_selection.isActive;
    _selection.toggle(id);
    _loadSelection();
    if (first) {
      _refreshSelectable();
    }
  }

  /// One tap on a fic: open it, or tick it when a selection is on.
  ///
  /// Ctrl-click (Cmd-click on a Mac) ticks one fic. Shift-click ticks every fic
  /// from the last one I ticked to this one.
  void _onWorkTap(Work work) {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    // A click that ends a drag must not open the fic it lands on.
    if (_drag.justDragged) {
      return;
    }
    final HardwareKeyboard keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed) {
      _selection.selectRangeTo(id);
      _loadSelection();
      return;
    }
    if (keys.isControlPressed || keys.isMetaPressed || _selection.isActive) {
      _toggleBulk(work);
      return;
    }
    _openWork(work);
  }

  /// Reads the ticked fics again, so a dialog can show their values.
  Future<void> _loadSelection() async {
    if (!mounted) {
      return;
    }
    final List<Work> works =
        await AppScope.of(context).workDao.findByIds(_selection.orderedIds());
    if (mounted) {
      setState(() => _bulkWorks = works);
    }
  }

  /// Ticks every fic the current list holds, including the ones not on screen.
  Future<int> _selectAllInList() async {
    final LibraryController? controller = _controller;
    if (controller == null || !mounted) {
      return 0;
    }
    final List<int> ids =
        await AppScope.of(context).workDao.idsFor(controller.query);
    _selection.selectMatching(ids);
    await _loadSelection();
    if (mounted) {
      _say(tr('screen.bulk.bulk.bar.value1_fics_selected',
          <String, String>{'value1': '${ids.length}'}));
    }
    return ids.length;
  }

  /// Ticks fics by a rule, so a big change needs no scrolling.
  Future<void> _selectByRule(String rule) async {
    final LibraryController? controller = _controller;
    if (controller == null || !mounted) {
      return;
    }
    if (rule == 'none') {
      _clearSelection();
      return;
    }
    final WorkDao dao = AppScope.of(context).workDao;
    final WorkQuery query = controller.query;
    List<int> ids;
    if (rule == 'unread-small') {
      ids = await dao.idsFor(
        query.copyWith(statuses: <ReadingStatus>{ReadingStatus.unread}),
      );
      final List<Work> works = await dao.findByIds(ids);
      ids = <int>[
        for (final Work work in works)
          if ((work.wordCount ?? 0) < 10000 && work.id != null) work.id!,
      ];
    } else if (rule == 'tag') {
      final String? name = await _askForTag();
      if (name == null || !mounted) {
        return;
      }
      ids = await dao.idsFor(query.copyWith(tags: <String>{name}));
    } else {
      ids = await dao.idsFor(query);
    }
    _selection.selectMatching(ids);
    await _loadSelection();
    if (mounted) {
      _say(tr('screen.bulk.bulk.bar.value1_fics_selected',
          <String, String>{'value1': '${ids.length}'}));
    }
  }

  Future<String?> _askForTag() async {
    final TextEditingController text = TextEditingController();
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(
            tr('screen.library.library.screen.select_the_fics_with_this_tag')),
        content: TextField(
          key: const ValueKey<String>('select-rule-tag-field'),
          controller: text,
          autofocus: true,
          decoration: InputDecoration(
              labelText: tr('screen.library.library.screen.tag_name')),
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: Text(tr('help.select.topic')),
          ),
        ],
      ),
    );
    final String name = (value ?? '').trim();
    return name.isEmpty ? null : name;
  }

  void _selectAllFromKeyboard() {
    _selectAllInList();
  }

  void _clearSelection() {
    _selection.clear();
    setState(() => _bulkWorks = const <Work>[]);
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Escape: leave the selection first, then clear the search box.
  void _escape() {
    if (_selection.isActive) {
      _clearSelection();
      return;
    }
    _clearSearch();
  }

  /// After a bulk change: read the library again and offer Undo.
  Future<void> _afterBulk(BulkRun run) async {
    await _controller?.refresh();
    if (!mounted) {
      return;
    }
    final BulkUndo? undo = run.undo;
    setState(() {
      _lastUndo = undo;
      _selection.clear();
      _bulkWorks = const <Work>[];
    });
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(run.changed
          ? run.summary
          : tr('screen.bulk.screen.selection.nothing_needed_to_change')),
      action: undo == null
          ? null
          : SnackBarAction(
              label: tr('screen.bulk.bulk.bar.undo'),
              onPressed: () async {
                await undo.apply();
                await _controller?.refresh();
              },
            ),
    ));
  }

  /// Puts the last bulk change back. It stays until another change replaces it.
  Future<void> _undoLast() async {
    final BulkUndo? undo = _lastUndo;
    if (undo == null) {
      return;
    }
    setState(() => _lastUndo = null);
    await undo.apply();
    await _controller?.refresh();
  }

  /// Opens the one search box, which looks in every place a fic keeps words.
  Future<void> _openSearchEverything() async {
    await SearchScreen.open(context, initialQuery: _search.text);
    if (mounted) {
      await _controller?.refresh();
    }
  }

  /// Opens the list of saved searches and puts the one I tap on the library.
  Future<void> _openSavedSearches() async {
    final AppScope scope = AppScope.of(context);
    final SavedSearch? picked = await showSavedSearches(
      context,
      store: SavedSearchStore(scope.database.db),
    );
    if (mounted) {
      setState(() => _savedFilterVersion++);
    }
    final LibraryController? controller = _controller;
    if (picked == null || !mounted || controller == null) {
      return;
    }
    _search.clear();
    await controller.setQuery(picked.applyTo(controller.query));
    await scope.settingsDao.write(kTagSortKey, picked.sort.name);
  }

  Future<void> _openDisplay() async {
    final LibraryDisplayStore? displayStore = _displayStore;
    final LibraryColumnStore? columnStore = _columnStore;
    if (displayStore == null || columnStore == null) {
      return;
    }
    final LibraryDisplayChange? change = await showLibraryDisplayDialog(
      context,
      displayStore: displayStore,
      columnStore: columnStore,
      display: _display,
      columns: _columns,
    );
    if (change == null || !mounted) {
      return;
    }
    Map<String, Map<String, String>> values = _customValues;
    if (change.columns != null) {
      values = await columnStore.allValues();
      if (!mounted) {
        return;
      }
    }
    setState(() {
      _display = change.display;
      if (change.columns != null) {
        _columns = change.columns!;
        _customValues = values;
      }
    });
  }

  Future<void> _chooseColumns() async {
    final LibraryColumnStore? store = _columnStore;
    if (store == null) {
      return;
    }
    final ColumnConfig? result = await showColumnChooser(context, store: store);
    if (result == null || !mounted) {
      return;
    }
    final Map<String, Map<String, String>> values = await store.allValues();
    if (!mounted) {
      return;
    }
    setState(() {
      _columns = result;
      _customValues = values;
    });
  }

  /// The chosen columns that the row and the card do not already show.
  static const Set<String> _alwaysShown = <String>{
    'title',
    'author',
    'status',
    'words',
    'rating',
    'updated',
  };

  List<(String, String)> _extrasFor(Work work) {
    final List<LibraryColumn> extra = <LibraryColumn>[
      for (final LibraryColumn column in _columns.shownColumns)
        if (!_alwaysShown.contains(column.key)) column,
    ];
    if (extra.isEmpty) {
      return const <(String, String)>[];
    }
    return extraColumnPairs(
      work,
      extra,
      _customValues['${work.id}'] ?? <String, String>{},
    );
  }

  @override
  Widget build(BuildContext context) {
    final LibraryController? controller = _controller;
    if (controller == null) {
      return const SizedBox.shrink();
    }
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final MediaQueryData media = MediaQuery.of(context);
    final double width = media.size.width;
    final bool wide = width >= 900;
    final bool compact = width < 760;
    final bool landscape = media.orientation == Orientation.landscape;
    final int columns = wide ? 1 : (width >= 600 ? 2 : 1);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.escape): _escape,
        const SingleActivator(LogicalKeyboardKey.keyA, control: true):
            _selectAllFromKeyboard,
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveSelection(-1),
        if (_display.view ==
            LibraryView.grid) ...<ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _moveSelection(1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _moveSelection(-1),
        },
        const SingleActivator(LogicalKeyboardKey.enter): _openSelected,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _openSelected,
      },
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _Toolbar(
              controller: controller,
              wide: wide,
              compact: compact,
              search: _search,
              searchFocus: _searchFocus,
              onSearchChanged: _onSearchChanged,
              onClearSearch: _clearSearch,
              onChooseColumns: _chooseColumns,
              onChooseDisplay: _openDisplay,
              onOpenSaved: _openSavedSearches,
              onSearchEverything: _openSearchEverything,
              onSelectRule: _selectByRule,
            ),
            const SizedBox(height: 8),
            _StatusFilters(controller: controller),
            QuickFilterBar(
              key: ValueKey<String>('quick-filters-$_savedFilterVersion'),
              controller: controller,
              onSearchCleared: _search.clear,
            ),
            if (_hasTagFilter(controller.query))
              TagFilterBar(controller: controller),
            if (_lastUndo != null && !_selection.isActive)
              BulkUndoBar(
                undo: _lastUndo!,
                onUndo: _undoLast,
                onDismiss: () => setState(() => _lastUndo = null),
              ),
            if (_selection.isActive)
              BulkBar(
                selection: _selection,
                works: _bulkWorks,
                columnNames: _columns.custom,
                selectAllCount: _selectableCount,
                onSelectAll: _selectAllInList,
                onRun: _afterBulk,
                onClear: _clearSelection,
              ),
            Divider(height: 1, color: palette.border),
            if (wide && _display.view == LibraryView.list)
              const LibraryTableHeader(),
            Expanded(
              child: Focus(
                focusNode: _listFocus,
                autofocus: landscape || wide,
                child: DragSelectRegion(
                  controller: _drag,
                  child: _buildBody(context, controller,
                      wide: wide, columns: columns),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static bool _hasTagFilter(WorkQuery query) =>
      query.allTags.isNotEmpty ||
      query.tags.isNotEmpty ||
      query.excludedTags.isNotEmpty ||
      query.bookmarkTags.isNotEmpty ||
      query.excludedBookmarkTags.isNotEmpty;

  Widget _buildBody(
    BuildContext context,
    LibraryController controller, {
    required bool wide,
    required int columns,
  }) {
    if (controller.loading && controller.works.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.error != null && controller.works.isEmpty) {
      return EmptyState(
        icon: Icons.error_outline,
        title: tr('screen.library.library.screen.the_library_did_not_open'),
        message: controller.error!,
        action: FilledButton(
          onPressed: controller.refresh,
          child: Text(tr('common.tryAgain')),
        ),
      );
    }
    if (controller.works.isEmpty) {
      if (controller.query.hasFilters) {
        return EmptyState(
          icon: Icons.search_off,
          title: tr('screen.library.library.screen.no_fics_match'),
          message: tr(
              'screen.library.library.screen.nothing_in_your_library_matches_this'),
          action: FilledButton.tonal(
            onPressed: () {
              _search.clear();
              controller.clearFilters();
            },
            child: Text(tr('screen.library.library.screen.clear_filters')),
          ),
        );
      }
      // A new person starts here, so the three ways in are one press away.
      final AppScope scope = AppScope.of(context);
      return EmptyState(
        icon: Icons.local_library_outlined,
        title: tr('screen.library.library.screen.your_library_is_empty'),
        message: tr('screen.library.library.screen.sign_in_and_sync_from_ao3'),
        action: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: <Widget>[
            FilledButton.icon(
              key: const ValueKey<String>('empty-sign-in'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => const Ao3Screen(),
                ),
              ),
              icon: const Icon(Icons.login, size: 18),
              label: Text(tr('screen.auth.sign.in.screen.sign_in_to_ao3')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('empty-add-link'),
              onPressed: () => showQuickAddDialog(context, scope.syncService),
              icon: const Icon(Icons.add_link, size: 18),
              label: Text(tr('screen.library.library.screen.add_fic_by_link')),
            ),
            if (scope.onEnterDemo != null)
              TextButton.icon(
                key: const ValueKey<String>('empty-demo'),
                onPressed: () => scope.onEnterDemo?.call(),
                icon: const Icon(Icons.science_outlined, size: 18),
                label: Text(
                    tr('screen.library.library.screen.try_the_demo_library')),
              ),
          ],
        ),
      );
    }

    final Map<int, int> indexById = <int, int>{
      for (int i = 0; i < controller.works.length; i++)
        if (controller.works[i].id != null) controller.works[i].id!: i,
    };
    if (_display.groupBy != LibraryGroupBy.none) {
      final List<LibraryGroup> groups =
          groupLibraryWorks(controller.works, _display.groupBy);
      if (_display.view == LibraryView.grid) {
        return ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          children: <Widget>[
            for (final LibraryGroup group in groups) ...<Widget>[
              _groupHeader(context, group),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) {
                  final int gridColumns = _gridColumns(box.maxWidth);
                  final double cellWidth =
                      (box.maxWidth - (gridColumns - 1) * 10) / gridColumns;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: <Widget>[
                      for (final Work work in group.works)
                        SizedBox(
                          width: cellWidth,
                          height: _kCoverCellHeight,
                          child:
                              _coverCard(controller, indexById[work.id] ?? 0),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
            ],
            if (controller.hasMore) const _LoadingMore(),
          ],
        );
      }
      if (wide) {
        final List<Widget> entries = <Widget>[];
        for (final LibraryGroup group in groups) {
          entries.add(_groupHeader(context, group));
          for (final Work work in group.works) {
            final int index = indexById[work.id] ?? 0;
            final Widget row = DragSelectItem(
              controller: _drag,
              id: work.id ?? -1,
              child: WorkRow(
                work: work,
                selected: index == _selectedIndex,
                bulkSelected: _selection.contains(work.id ?? -1),
                goneFromAo3: _goneWorks.contains(work.id),
                onLongPress: () => _toggleBulk(work),
                extra: _extrasFor(work),
                onTap: () => _onWorkTap(work),
                rowSize: _display.rowSize,
              ),
            );
            entries.add(index == _selectedIndex
                ? KeyedSubtree(key: _selectedKey, child: row)
                : row);
          }
        }
        return ListView(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: 24),
          children: <Widget>[
            ...entries,
            if (controller.hasMore) const _LoadingMore(),
          ],
        );
      }
      return ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: <Widget>[
          for (final LibraryGroup group in groups) ...<Widget>[
            _groupHeader(context, group),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) {
                final double width =
                    (box.maxWidth - (columns - 1) * 10) / columns;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    for (final Work work in group.works)
                      SizedBox(
                        width: width,
                        child: _card(controller, indexById[work.id] ?? 0),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
          ],
          if (controller.hasMore) const _LoadingMore(),
        ],
      );
    }

    if (_display.view == LibraryView.grid) {
      return LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final int gridColumns = _gridColumns(box.maxWidth - 24);
          return GridView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: gridColumns,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: _kCoverCellHeight,
            ),
            itemCount: controller.works.length + (controller.hasMore ? 1 : 0),
            itemBuilder: (BuildContext context, int index) {
              if (index >= controller.works.length) {
                return const _LoadingMore();
              }
              return _coverCard(controller, index);
            },
          );
        },
      );
    }

    if (wide) {
      return ListView.builder(
        controller: _scroll,
        itemCount: controller.works.length + (controller.hasMore ? 1 : 0),
        itemBuilder: (BuildContext context, int index) {
          if (index >= controller.works.length) {
            return const _LoadingMore();
          }
          final Work work = controller.works[index];
          final Widget row = DragSelectItem(
            controller: _drag,
            id: work.id ?? -1,
            child: WorkRow(
              work: work,
              selected: index == _selectedIndex,
              bulkSelected: _selection.contains(work.id ?? -1),
              goneFromAo3: _goneWorks.contains(work.id),
              onLongPress: () => _toggleBulk(work),
              extra: _extrasFor(work),
              onTap: () => _onWorkTap(work),
              rowSize: _display.rowSize,
            ),
          );
          return index == _selectedIndex
              ? KeyedSubtree(key: _selectedKey, child: row)
              : row;
        },
      );
    }

    final List<Work> works = controller.works;
    final int rowCount = (works.length / columns).ceil();
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: rowCount + (controller.hasMore ? 1 : 0),
      itemBuilder: (BuildContext context, int index) {
        if (index >= rowCount) {
          return const _LoadingMore();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (int column = 0; column < columns; column++)
                Expanded(
                  child: Padding(
                    padding:
                        EdgeInsets.only(right: column == columns - 1 ? 0 : 10),
                    child: _card(controller, index * columns + column),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  static const double _kCoverCellHeight = 238;

  int _gridColumns(double width) {
    if (width >= 1100) {
      return 5;
    }
    if (width >= 820) {
      return 4;
    }
    if (width >= 560) {
      return 3;
    }
    return 2;
  }

  Widget _coverCard(LibraryController controller, int index) {
    if (index >= controller.works.length) {
      return const SizedBox.shrink();
    }
    final Work work = controller.works[index];
    final Widget card = DragSelectItem(
      controller: _drag,
      id: work.id ?? -1,
      child: WorkCoverCard(
        work: work,
        selected: index == _selectedIndex,
        bulkSelected: _selection.contains(work.id ?? -1),
        goneFromAo3: _goneWorks.contains(work.id),
        onLongPress: () => _toggleBulk(work),
        onTap: () => _onWorkTap(work),
      ),
    );
    return index == _selectedIndex
        ? KeyedSubtree(key: _selectedKey, child: card)
        : card;
  }

  Widget _groupHeader(BuildContext context, LibraryGroup group) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Container(
      key: ValueKey<String>('library-group-${group.label}'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      color: palette.surfaceAlt,
      child: Text(
        '${group.label} (${group.works.length})',
        style: theme.textTheme.labelLarge?.copyWith(
          color: palette.text,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _card(LibraryController controller, int index) {
    if (index >= controller.works.length) {
      return const SizedBox.shrink();
    }
    final Work work = controller.works[index];
    final Widget card = DragSelectItem(
      controller: _drag,
      id: work.id ?? -1,
      child: WorkCard(
        work: work,
        selected: index == _selectedIndex,
        bulkSelected: _selection.contains(work.id ?? -1),
        goneFromAo3: _goneWorks.contains(work.id),
        onLongPress: () => _toggleBulk(work),
        extra: _extrasFor(work),
        onTap: () => _onWorkTap(work),
        rowSize: _display.rowSize,
      ),
    );
    return index == _selectedIndex
        ? KeyedSubtree(key: _selectedKey, child: card)
        : card;
  }
}

class _LoadingMore extends StatelessWidget {
  const _LoadingMore();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.controller,
    required this.wide,
    required this.compact,
    required this.search,
    required this.searchFocus,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onChooseColumns,
    required this.onChooseDisplay,
    required this.onOpenSaved,
    required this.onSearchEverything,
    required this.onSelectRule,
  });

  final LibraryController controller;
  final bool wide;
  final bool compact;
  final TextEditingController search;
  final FocusNode searchFocus;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onChooseColumns;
  final VoidCallback onChooseDisplay;
  final VoidCallback onOpenSaved;
  final VoidCallback onSearchEverything;
  final ValueChanged<String> onSelectRule;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final WorkQuery query = controller.query;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (wide && MediaQuery.sizeOf(context).width >= 1250) ...<Widget>[
                Text(
                  tr('screen.app.my_library'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: palette.text,
                  ),
                ),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: TextField(
                  controller: search,
                  focusNode: searchFocus,
                  onChanged: onSearchChanged,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: tr(
                        'screen.library.library.screen.search_title_author_notes_or_tag'),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: tr(
                                'screen.library.library.screen.clear_search'),
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: onClearSearch,
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const ValueKey<String>('library-search-everything'),
                tooltip: tr('help.finding.title'),
                onPressed: onSearchEverything,
                icon: const Icon(Icons.manage_search, size: 20),
              ),
              PopupMenuButton<String>(
                key: const ValueKey<String>('library-select-rule'),
                tooltip:
                    tr('screen.library.library.screen.select_fics_by_rule'),
                onSelected: onSelectRule,
                itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'all',
                    child: Text(tr(
                        'screen.library.library.screen.select_all_in_this_list')),
                  ),
                  PopupMenuItem<String>(
                    value: 'unread-small',
                    child: Text(tr(
                        'screen.library.library.screen.select_unread_fics_under_10k_words')),
                  ),
                  PopupMenuItem<String>(
                    value: 'tag',
                    child: Text(tr(
                        'screen.library.library.screen.select_fics_with_tag')),
                  ),
                  PopupMenuItem<String>(
                    value: 'none',
                    child: Text(tr(
                        'screen.library.library.screen.clear_the_selection')),
                  ),
                ],
                icon: const Icon(Icons.checklist, size: 20),
              ),
              const SizedBox(width: 8),
              _SortControl(controller: controller, compact: compact),
              IconButton(
                tooltip: query.ascending
                    ? tr(
                        'screen.library.library.screen.sorted_value1_first_switch_to_first',
                        <String, String>{
                            'value1': query.sort.label
                          })
                    : tr(
                        'screen.library.library.screen.sorted_value1_first_switch_to_first_20',
                        <String, String>{'value1': query.sort.label}),
                onPressed: () =>
                    controller.setSort(query.sort, ascending: !query.ascending),
                icon: Icon(
                  query.ascending ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 20,
                ),
              ),
              _MoreFiltersMenu(controller: controller),
              IconButton(
                key: const ValueKey<String>('library-saved-searches'),
                tooltip: tr('screen.library.library.screen.saved_searches'),
                onPressed: onOpenSaved,
                icon: const Icon(Icons.bookmark_outline, size: 20),
              ),
              if (compact)
                PopupMenuButton<String>(
                  key: const ValueKey<String>('library-display'),
                  tooltip: tr('library.display.title'),
                  icon:
                      const Icon(Icons.dashboard_customize_outlined, size: 20),
                  onSelected: (String value) {
                    if (value == 'columns') {
                      onChooseColumns();
                    } else {
                      onChooseDisplay();
                    }
                  },
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'display',
                      child: Text(tr('library.display.title')),
                    ),
                    PopupMenuItem<String>(
                      key: const ValueKey<String>('library-columns'),
                      value: 'columns',
                      child: Text(tr(
                          'screen.library.library.screen.choose_which_columns_show')),
                    ),
                  ],
                )
              else ...<Widget>[
                IconButton(
                  key: const ValueKey<String>('library-display'),
                  tooltip: tr('library.display.title'),
                  onPressed: onChooseDisplay,
                  icon:
                      const Icon(Icons.dashboard_customize_outlined, size: 20),
                ),
                IconButton(
                  key: const ValueKey<String>('library-columns'),
                  tooltip: tr(
                      'screen.library.library.screen.choose_which_columns_show'),
                  onPressed: onChooseColumns,
                  icon: const Icon(Icons.view_column_outlined, size: 20),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  controller.total == 1 ? '1 fic' : '${controller.total} fics',
                  key: const Key('library-count'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: palette.mutedText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!compact && controller.works.isNotEmpty) ...<Widget>[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    tr(
                        'screen.library.library.screen.showing_value1',
                        <String, String>{
                          'value1': '${controller.works.length}'
                        }),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: palette.mutedText),
                  ),
                ),
              ],
            ],
          ),
          if (query.hasFilters)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  search.clear();
                  controller.clearFilters();
                },
                icon: const Icon(Icons.filter_alt_off, size: 16),
                label: Text(tr('screen.library.library.screen.clear_filters')),
              ),
            ),
        ],
      ),
    );
  }
}

class _SortControl extends StatelessWidget {
  const _SortControl({required this.controller, required this.compact});

  final LibraryController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final WorkQuery query = controller.query;
    if (compact) {
      return PopupMenuButton<WorkSort>(
        tooltip: tr('screen.library.library.screen.sort_the_list_now_value1',
            <String, String>{'value1': query.sort.label}),
        icon: const Icon(Icons.sort, size: 20),
        initialValue: query.sort,
        onSelected: (WorkSort value) => controller.setSort(value),
        itemBuilder: (BuildContext context) => WorkSort.values
            .map(
              (WorkSort sort) => PopupMenuItem<WorkSort>(
                value: sort,
                child: Text(tr('screen.library.library.screen.sort_value1',
                    <String, String>{'value1': sort.label})),
              ),
            )
            .toList(),
      );
    }
    return Tooltip(
      message: tr('screen.library.library.screen.sort_the_list'),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<WorkSort>(
          value: query.sort,
          borderRadius: BorderRadius.circular(10),
          items: WorkSort.values
              .map(
                (WorkSort sort) => DropdownMenuItem<WorkSort>(
                  value: sort,
                  child: Text(tr('screen.library.library.screen.sort_value1',
                      <String, String>{'value1': sort.label})),
                ),
              )
              .toList(),
          onChanged: (WorkSort? value) {
            if (value != null) {
              controller.setSort(value);
            }
          },
        ),
      ),
    );
  }
}

class _MoreFiltersMenu extends StatelessWidget {
  const _MoreFiltersMenu({required this.controller});

  final LibraryController controller;

  @override
  Widget build(BuildContext context) {
    final WorkQuery query = controller.query;
    final int active = query.fandoms.length + (query.showDeleted ? 1 : 0);
    return MenuAnchor(
      builder: (BuildContext context, MenuController menu, Widget? child) {
        return IconButton(
          tooltip: tr('screen.library.library.screen.more_filters'),
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          icon: Badge(
            isLabelVisible: active > 0,
            label: Text('$active'),
            child: const Icon(Icons.tune, size: 20),
          ),
        );
      },
      menuChildren: <Widget>[
        if (controller.fandoms.isEmpty)
          MenuItemButton(
            onPressed: null,
            child: Text(tr(
                'screen.library.library.screen.no_fandoms_in_the_library_yet')),
          )
        else
          for (final String fandom in controller.fandoms.take(25))
            CheckboxMenuButton(
              value: query.fandoms.contains(fandom),
              closeOnActivate: false,
              onChanged: (bool? value) => controller.toggleFandom(fandom),
              child: Text(fandom),
            ),
        const Divider(height: 1),
        CheckboxMenuButton(
          value: query.showDeleted,
          closeOnActivate: false,
          onChanged: (bool? value) => controller.setShowDeleted(value ?? false),
          child: Text(
              tr('screen.library.library.screen.show_removed_and_hidden_fics')),
        ),
      ],
    );
  }
}

class _StatusFilters extends StatelessWidget {
  const _StatusFilters({required this.controller});

  final LibraryController controller;

  @override
  Widget build(BuildContext context) {
    final WorkQuery query = controller.query;
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: <Widget>[
          for (final ReadingStatus status in ReadingStatus.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text(status.label),
                selected: query.statuses.contains(status),
                onSelected: (bool _) => controller.toggleStatus(status),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }
}
