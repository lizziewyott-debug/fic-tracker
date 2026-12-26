/// Maps each rail destination to its screen, and holds the small pages that
/// have no screen of their own yet: Up next, shelves, and browse lists.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/home/home_insights.dart';
import '../../core/models/enums.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';
import '../../core/org/org_store.dart';
import '../../core/reading/up_next_store.dart';
import '../author/author_catalog_screen.dart';
import '../bingo/bingo_screen.dart';
import '../browse/tag_page_screen.dart';
import '../bulk/trash_screen.dart';
import '../command/command_palette_screen.dart';
import '../dashboard/removed_fics_screen.dart';
import '../downloads/downloads_screen.dart';
import '../goals/goals_screen.dart';
import '../help/help_screen.dart';
import '../home/home_screen.dart';
import '../library/library_screen.dart';
import '../looking/reading_calendar_screen.dart';
import '../looking/year_in_review_screen.dart';
import '../org/organize_screen.dart';
import '../search/search_screen.dart';
import '../series/series_screen.dart';
import '../settings/activity_log_screen.dart';
import '../settings/ao3_screen.dart';
import '../settings/backup_screen.dart';
import '../settings/health_check_screen.dart';
import '../settings/settings_screen.dart';
import '../stats/fandom_stats_screen.dart';
import '../tags/bookmark_tag_edit_list_screen.dart';
import '../wip/wip_tracker_screen.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';
import '../../core/shell/shell_state.dart';

/// The body for a rail page. Home and Library are body-only; the other
/// screens bring their own app bar.
Widget shellPageFor(ShellPageId page) {
  switch (page) {
    case ShellPageId.home:
      return const HomeScreen();
    case ShellPageId.libraryAll:
      return const LibraryScreen(screenId: 'library.all');
    case ShellPageId.libraryReading:
      return const LibraryScreen(
        screenId: 'library.reading',
        initialQuery: WorkQuery(
          statuses: <ReadingStatus>{
            ReadingStatus.reading,
            ReadingStatus.rereading,
          },
        ),
      );
    case ShellPageId.libraryTbr:
      return const LibraryScreen(
        screenId: 'library.tbr',
        initialQuery:
            WorkQuery(statuses: <ReadingStatus>{ReadingStatus.toBeRead}),
      );
    case ShellPageId.libraryUpNext:
      return const UpNextPage();
    case ShellPageId.libraryWaitComplete:
      return const LibraryScreen(
        screenId: 'library.wait_complete',
        initialQuery: WorkQuery(
          statuses: <ReadingStatus>{
            ReadingStatus.toBeRead,
            ReadingStatus.onHold,
            ReadingStatus.unread,
          },
          workStatuses: <WorkStatus>{WorkStatus.wip},
        ),
      );
    case ShellPageId.libraryFavorites:
      return const LibraryScreen(
        screenId: 'library.favorites',
        initialQuery: WorkQuery(favoritesOnly: true),
      );
    case ShellPageId.libraryDownloaded:
      return const LibraryScreen(
        screenId: 'library.downloaded',
        initialQuery: WorkQuery(downloadedOnly: true),
      );
    case ShellPageId.libraryDeleted:
      return const RemovedFicsScreen();
    case ShellPageId.shelves:
      return const ShelvesPage();
    case ShellPageId.fandoms:
      return const BrowsePage(kind: BrowseKind.fandoms);
    case ShellPageId.ships:
      return const BrowsePage(kind: BrowseKind.ships);
    case ShellPageId.authors:
      return const BrowsePage(kind: BrowseKind.authors);
    case ShellPageId.tags:
      return const BrowsePage(kind: BrowseKind.tags);
    case ShellPageId.series:
      return const SeriesScreen();
    case ShellPageId.collections:
      return const BrowsePage(kind: BrowseKind.collections);
    case ShellPageId.wipTracker:
      return const WipTrackerScreen();
    case ShellPageId.goals:
      return const GoalsScreen();
    case ShellPageId.bingo:
      return const BingoScreen();
    case ShellPageId.calendar:
      return const ReadingCalendarScreen();
    case ShellPageId.stats:
      return const FandomStatsScreen();
    case ShellPageId.yearReview:
      return const YearInReviewScreen();
    case ShellPageId.importSync:
      return const Ao3Screen();
    case ShellPageId.downloads:
      return const DownloadsScreen();
    case ShellPageId.backups:
      return const BackupScreen();
    case ShellPageId.bookmarkTagEdits:
      return const BookmarkTagEditListScreen();
    case ShellPageId.health:
      return const HealthCheckScreen();
    case ShellPageId.activityLog:
      return const ActivityLogScreen();
    case ShellPageId.trash:
      return const TrashScreen();
    case ShellPageId.settings:
      return const SettingsScreen();
    case ShellPageId.help:
      return const HelpScreen();
  }
}

/// Pages that have no Scaffold of their own.
const Set<ShellPageId> kBodyOnlyPages = <ShellPageId>{
  ShellPageId.home,
  ShellPageId.libraryAll,
  ShellPageId.libraryReading,
  ShellPageId.libraryTbr,
  ShellPageId.libraryWaitComplete,
  ShellPageId.libraryFavorites,
  ShellPageId.libraryDownloaded,
};

/// Opens a page full screen, for the phone layout.
Future<void> pushShellPage(BuildContext context, ShellPageId page) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext _) => kBodyOnlyPages.contains(page)
          ? Scaffold(
              appBar: AppBar(title: Text(tr(page.titleKey))),
              body: shellPageFor(page),
            )
          : shellPageFor(page),
    ),
  );
}

/// A body-only Library inside a Scaffold, for pushes from a browse list.
Future<void> _pushLibraryQuery(
    BuildContext context, WorkQuery query, String title) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext _) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: LibraryScreen(initialQuery: query),
      ),
    ),
  );
}

/// The Up next queue. Drag or use the arrows to reorder, and open a fic.
class UpNextPage extends StatefulWidget {
  const UpNextPage({super.key});

  @override
  State<UpNextPage> createState() => _UpNextPageState();
}

class _UpNextPageState extends State<UpNextPage> {
  List<Work> _queue = const <Work>[];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> all = await scope.workDao.all();
    final Map<int, Work> byId = <int, Work>{
      for (final Work work in all)
        if (work.id != null) work.id!: work,
    };
    final List<UpNextEntry> entries =
        await UpNextStore.fromAppDatabase(scope.database).entries();
    if (!mounted) {
      return;
    }
    setState(() {
      _queue = <Work>[
        for (final UpNextEntry entry in entries)
          if (byId[entry.workId] != null) byId[entry.workId]!,
      ];
      _loading = false;
    });
  }

  Future<void> _move(int index, int delta) async {
    if (_busy) {
      return;
    }
    final int target = index + delta;
    if (target < 0 || target >= _queue.length) {
      return;
    }
    final int? id = _queue[index].id;
    if (id == null) {
      return;
    }
    setState(() => _busy = true);
    final AppScope scope = AppScope.of(context);
    await UpNextStore.fromAppDatabase(scope.database).move(id, target);
    await _load();
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  Future<void> _remove(Work work) async {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await UpNextStore.fromAppDatabase(scope.database).remove(id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(ShellPageId.libraryUpNext.titleKey))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _queue.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      tr('shell.pages.up_next.empty'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _queue.length,
                  itemBuilder: (BuildContext context, int index) {
                    final Work work = _queue[index];
                    return ListTile(
                      key: ValueKey<String>('up-next-${work.id}'),
                      leading: CircleAvatar(child: Text('${index + 1}')),
                      title: Text(work.title),
                      subtitle: work.authors.isEmpty
                          ? null
                          : Text(work.authors
                              .map((dynamic a) => a.name)
                              .join(', ')),
                      onTap: work.id == null
                          ? null
                          : () => Navigator.of(context).push<void>(
                                MaterialPageRoute<void>(
                                  builder: (BuildContext _) =>
                                      WorkDetailScreen(workId: work.id!),
                                ),
                              ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          IconButton(
                            tooltip: tr('shell.pages.up_next.move_up'),
                            onPressed:
                                index == 0 ? null : () => _move(index, -1),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                          IconButton(
                            tooltip: tr('shell.pages.up_next.move_down'),
                            onPressed: index == _queue.length - 1
                                ? null
                                : () => _move(index, 1),
                            icon: const Icon(Icons.arrow_downward),
                          ),
                          IconButton(
                            tooltip: tr('shell.pages.up_next.remove'),
                            onPressed: () => _remove(work),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}

/// My shelves: plain and smart, with counts, reorder arrows and create.
class ShelvesPage extends StatefulWidget {
  const ShelvesPage({super.key});

  @override
  State<ShelvesPage> createState() => _ShelvesPageState();
}

class _ShelvesPageState extends State<ShelvesPage> {
  List<Shelf> _shelves = const <Shelf>[];
  Map<int, int> _counts = const <int, int>{};
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final OrgStore store = OrgStore(scope.database, scope.workDao);
    final List<Shelf> shelves = await store.shelves();
    final Map<int, int> counts = <int, int>{};
    for (final Shelf shelf in shelves) {
      if (shelf.rules != null) {
        try {
          counts[shelf.id] = (await store.worksForRules(shelf.rules!)).length;
        } on Object {
          counts[shelf.id] = shelf.count;
        }
      } else {
        counts[shelf.id] = shelf.count;
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _shelves = shelves;
      _counts = counts;
      _loading = false;
    });
  }

  Future<void> _move(int index, int delta) async {
    if (_busy) {
      return;
    }
    final int target = index + delta;
    if (target < 0 || target >= _shelves.length) {
      return;
    }
    setState(() => _busy = true);
    final AppScope scope = AppScope.of(context);
    await OrgStore(scope.database, scope.workDao)
        .moveShelf(_shelves[index].id, delta);
    await _load();
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final TextEditingController name = TextEditingController();
    final String? chosen = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('shell.pages.shelves.create')),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr('shell.pages.shelves.name'),
          ),
          onSubmitted: (String value) =>
              Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('shelf-create-save'),
            onPressed: () => Navigator.of(dialogContext).pop(name.text.trim()),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await OrgStore(scope.database, scope.workDao).createShelf(chosen);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(ShellPageId.shelves.titleKey)),
        actions: <Widget>[
          TextButton.icon(
            key: const ValueKey<String>('shelf-create'),
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: Text(tr('shell.pages.shelves.create')),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _shelves.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          tr('shell.pages.shelves.empty'),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _create,
                          icon: const Icon(Icons.add),
                          label: Text(tr('shell.pages.shelves.create')),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _shelves.length,
                  itemBuilder: (BuildContext context, int index) {
                    final Shelf shelf = _shelves[index];
                    final int count = _counts[shelf.id] ?? shelf.count;
                    return ListTile(
                      key: ValueKey<String>('shelf-row-${shelf.id}'),
                      leading: Icon(
                        shelf.isSmart
                            ? Icons.auto_awesome_outlined
                            : Icons.collections_bookmark_outlined,
                      ),
                      title: Text(shelf.name),
                      subtitle: Text(
                        shelf.isSmart
                            ? tr('shell.pages.shelves.smart_count',
                                <String, String>{'value1': '$count'})
                            : tr('shell.pages.shelves.count',
                                <String, String>{'value1': '$count'}),
                      ),
                      onTap: () => OrganizeScreen.open(context),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          IconButton(
                            tooltip: tr('shell.pages.up_next.move_up'),
                            onPressed:
                                index == 0 ? null : () => _move(index, -1),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                          IconButton(
                            tooltip: tr('shell.pages.up_next.move_down'),
                            onPressed: index == _shelves.length - 1
                                ? null
                                : () => _move(index, 1),
                            icon: const Icon(Icons.arrow_downward),
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}

enum BrowseKind { fandoms, ships, authors, tags, series, collections }

/// A simple list built from my own library: fandoms, ships, authors, tags and
/// collections. No AO3 request is made to build it.
class BrowsePage extends StatefulWidget {
  const BrowsePage({super.key, required this.kind});

  final BrowseKind kind;

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  bool _loading = true;
  List<NameCount> _names = const <NameCount>[];
  List<CollectionProgress> _collections = const <CollectionProgress>[];
  List<SeriesProgress> _series = const <SeriesProgress>[];

  String get _title {
    switch (widget.kind) {
      case BrowseKind.fandoms:
        return tr(ShellPageId.fandoms.titleKey);
      case BrowseKind.ships:
        return tr(ShellPageId.ships.titleKey);
      case BrowseKind.authors:
        return tr(ShellPageId.authors.titleKey);
      case BrowseKind.tags:
        return tr(ShellPageId.tags.titleKey);
      case BrowseKind.series:
        return tr(ShellPageId.series.titleKey);
      case BrowseKind.collections:
        return tr(ShellPageId.collections.titleKey);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> all = await scope.workDao.all();
    final List<Work> works = <Work>[
      for (final Work work in all)
        if (!work.isHidden && !work.isDeletedOnAo3) work,
    ];
    final Map<String, int> counts = <String, int>{};
    final Map<String, String> names = <String, String>{};
    if (widget.kind == BrowseKind.authors) {
      for (final Work work in works) {
        final Set<String> seen = <String>{};
        for (final dynamic author in work.authors) {
          final String name = '${author.name}'.trim();
          final String key = name.toLowerCase();
          if (key.isEmpty || !seen.add(key)) {
            continue;
          }
          names.putIfAbsent(key, () => name);
          counts[key] = (counts[key] ?? 0) + 1;
        }
      }
    } else if (widget.kind == BrowseKind.collections) {
      final OrgStore org = OrgStore(scope.database, scope.workDao);
      final List<CollectionProgress> collections = buildCollections(works);
      List<SeriesProgress> series = const <SeriesProgress>[];
      try {
        series = buildSeriesProgress(await org.series());
      } on Object {
        series = const <SeriesProgress>[];
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _collections = collections;
        _series = series;
        _loading = false;
      });
      return;
    } else if (widget.kind != BrowseKind.series) {
      final TagKind? kind = switch (widget.kind) {
        BrowseKind.fandoms => TagKind.fandom,
        BrowseKind.ships => TagKind.relationship,
        BrowseKind.tags => TagKind.freeform,
        _ => null,
      };
      if (kind != null) {
        for (final Work work in works) {
          final Set<String> seen = <String>{};
          for (final Tag tag in work.tags) {
            if (tag.kind != kind) {
              continue;
            }
            final String name = tag.name.trim();
            final String key = kind == TagKind.relationship
                ? _pairKey(name)
                : name.toLowerCase();
            if (key.isEmpty || !seen.add(key)) {
              continue;
            }
            names.putIfAbsent(key, () => name);
            counts[key] = (counts[key] ?? 0) + 1;
          }
        }
      }
    }
    final List<NameCount> list = <NameCount>[
      for (final MapEntry<String, int> entry in counts.entries)
        NameCount(names[entry.key] ?? entry.key, entry.value),
    ]..sort((NameCount a, NameCount b) {
        final int by = b.count.compareTo(a.count);
        if (by != 0) {
          return by;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    if (!mounted) {
      return;
    }
    setState(() {
      _names = list;
      _loading = false;
    });
  }

  static String _pairKey(String name) {
    final String clean = name.toLowerCase();
    final String mark =
        clean.contains('/') ? '/' : (clean.contains('&') ? '&' : '');
    if (mark.isEmpty) {
      return clean.replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    final int at = clean.indexOf(mark);
    final List<String> parts = <String>[
      clean.substring(0, at).trim(),
      clean.substring(at + 1).trim(),
    ]..sort();
    return '${parts[0]} $mark ${parts[1]}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : widget.kind == BrowseKind.collections
              ? _collectionsList()
              : _names.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          tr('shell.pages.browse.empty'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: _names.length,
                      itemBuilder: (BuildContext context, int index) {
                        final NameCount item = _names[index];
                        return ListTile(
                          title: Text(item.name),
                          trailing: Text('${item.count}'),
                          onTap: () => _open(item.name),
                        );
                      },
                    ),
    );
  }

  Widget _collectionsList() {
    if (_collections.isEmpty && _series.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr('shell.pages.browse.empty'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        if (_collections.isNotEmpty) ...<Widget>[
          Text(
            tr('shell.pages.collections.collections'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final CollectionProgress collection in _collections)
            Card(
              child: ListTile(
                leading: Icon(collection.isChallenge
                    ? Icons.emoji_events_outlined
                    : Icons.collections_bookmark_outlined),
                title: Text(collection.name),
                subtitle: LinearProgressIndicator(value: collection.fraction),
                trailing: Text('${collection.read}/${collection.total}'),
              ),
            ),
          const SizedBox(height: 16),
        ],
        if (_series.isNotEmpty) ...<Widget>[
          Text(
            tr('shell.pages.collections.series'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final SeriesProgress series in _series)
            Card(
              child: ListTile(
                leading: const Icon(Icons.library_books_outlined),
                title: Text(series.name),
                subtitle: series.next == null ? null : Text(series.next!.title),
                trailing: Text('${series.read}/${series.total}'),
                onTap: () => SeriesScreen.open(context),
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _open(String name) async {
    switch (widget.kind) {
      case BrowseKind.fandoms:
        await TagPageScreen.open(context, name, isShip: false);
      case BrowseKind.ships:
        await TagPageScreen.open(context, name, isShip: true);
      case BrowseKind.authors:
        await AuthorCatalogScreen.open(context, name);
      case BrowseKind.tags:
        await _pushLibraryQuery(
          context,
          WorkQuery(tags: <String>{name}),
          name,
        );
      case BrowseKind.series:
        await SeriesScreen.open(context);
      case BrowseKind.collections:
        break;
    }
  }
}

/// Opens the global search without leaving the shell.
Future<void> openGlobalSearch(BuildContext context) =>
    SearchScreen.open(context);

/// Opens the command palette without leaving the shell.
Future<void> openPalette(BuildContext context) =>
    CommandPaletteScreen.open(context);
