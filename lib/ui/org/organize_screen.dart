/// Stage 9: shelves, picks, clean up, series, copies, and blocked names.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/library/pick_hide.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/org/org_store.dart';
import '../../core/tags/tag_group_store.dart';
import '../bulk/screen_selection.dart';
import '../work/work_detail_screen.dart';

/// Opens the organize screen.
class OrganizeScreen extends StatefulWidget {
  const OrganizeScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
            builder: (BuildContext _) => const OrganizeScreen()),
      );

  @override
  State<OrganizeScreen> createState() => _OrganizeScreenState();
}

class _OrganizeScreenState extends State<OrganizeScreen> {
  late OrgStore _store;
  List<Shelf> _shelves = const <Shelf>[];
  List<SeriesGroup> _series = const <SeriesGroup>[];
  List<List<Work>> _copies = const <List<Work>>[];
  List<Work> _sitting = const <Work>[];
  List<Work> _stale = const <Work>[];
  List<String> _blockedAuthors = const <String>[];
  List<String> _blockedTags = const <String>[];
  int _months = 12;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store =
        OrgStore(AppScope.of(context).database, AppScope.of(context).workDao);
    if (_loading) {
      _load();
    }
  }

  Future<void> _load() async {
    final List<Shelf> shelves = await _store.shelves();
    final List<SeriesGroup> series = await _store.series();
    final List<List<Work>> copies = await _store.duplicates();
    final List<Work> sitting = await _store.sittingUnread(months: _months);
    final List<Work> stale = await _store.staleInProgress(months: _months ~/ 2);
    final List<String> authors = await _store.blocked('author');
    final List<String> tags = await _store.blocked('tag');
    if (!mounted) {
      return;
    }
    setState(() {
      _shelves = shelves;
      _series = series;
      _copies = copies;
      _sitting = sitting;
      _stale = stale;
      _blockedAuthors = authors;
      _blockedTags = tags;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Organize')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                _shelfCard(),
                _pickCard(),
                _seriesCard(),
                _copiesCard(),
                _cleanUpCard(),
                _blockedCard(),
                const SizedBox(height: 24),
              ],
            ),
    );
  }

  Widget _section(
      {required String title, required List<Widget> children, Widget? action}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                if (action != null) action,
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      );

  // ------------------------------------------------------------------ shelves

  Widget _shelfCard() {
    return _section(
      title: 'Shelves',
      action: TextButton.icon(
        onPressed: _newShelf,
        icon: const Icon(Icons.add),
        label: const Text('New shelf'),
      ),
      children: <Widget>[
        if (_shelves.isEmpty)
          _empty('No shelves yet. A shelf is a list you keep yourself, like '
              '"Rainy day". A smart shelf fills itself from rules you choose.')
        else
          for (int i = 0; i < _shelves.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(_shelves[i].isSmart
                  ? Icons.auto_awesome_outlined
                  : Icons.shelves),
              title: Text(_shelves[i].name),
              subtitle: Text(_shelves[i].isSmart
                  ? _shelves[i].rules!.describe()
                  : '${_shelves[i].count} fic${_shelves[i].count == 1 ? '' : 's'}'),
              onTap: () => _openShelf(_shelves[i]),
              trailing: PopupMenuButton<String>(
                tooltip: 'Shelf actions',
                onSelected: (String choice) async {
                  if (choice == 'rename') {
                    await _renameShelf(_shelves[i]);
                  } else if (choice == 'delete') {
                    await _deleteShelf(_shelves[i]);
                  } else if (choice == 'up') {
                    await _store.moveShelf(_shelves[i].id, -1);
                    await _load();
                  } else if (choice == 'down') {
                    await _store.moveShelf(_shelves[i].id, 1);
                    await _load();
                  }
                },
                itemBuilder: (BuildContext _) => const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(value: 'rename', child: Text('Rename')),
                  PopupMenuItem<String>(value: 'up', child: Text('Move up')),
                  PopupMenuItem<String>(
                      value: 'down', child: Text('Move down')),
                  PopupMenuItem<String>(
                      value: 'delete', child: Text('Delete shelf')),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _newShelf() async {
    final _ShelfDraft? draft = await showDialog<_ShelfDraft>(
      context: context,
      builder: (BuildContext _) => const _ShelfDialog(),
    );
    if (draft == null) {
      return;
    }
    await _store.createShelf(draft.name, rules: draft.rules);
    await _load();
  }

  Future<void> _renameShelf(Shelf shelf) async {
    final TextEditingController controller =
        TextEditingController(text: shelf.name);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Shelf name'),
        content: TextField(controller: controller, autofocus: true),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true && controller.text.trim().isNotEmpty) {
      await _store.renameShelf(shelf.id, controller.text);
      await _load();
    }
  }

  Future<void> _deleteShelf(Shelf shelf) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('Delete "${shelf.name}"?'),
        content: const Text('The shelf goes away. The fics and your bookmarks '
            'stay in the library.'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete shelf'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _store.deleteShelf(shelf.id);
      await _load();
    }
  }

  Future<void> _openShelf(Shelf shelf) async {
    final List<Work> works = shelf.isSmart
        ? await _store.worksForRules(shelf.rules!)
        : await _store.worksInShelf(shelf.id);
    if (!mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => _ShelfWorksScreen(
          shelf: shelf,
          works: works,
          initialWorks: works,
        ),
      ),
    );
    await _load();
  }

  // -------------------------------------------------------------------- pick

  Widget _pickCard() {
    return _section(
      title: 'Pick my next read',
      children: <Widget>[
        _empty('One random fic from the ones you have not started.'),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.casino_outlined),
            label: const Text('Pick for me'),
          ),
        ),
      ],
    );
  }

  Future<void> _pick() async {
    final Set<int> hidden = await PickHideStore(
      AppScope.of(context).settingsDao,
    ).ids();
    final Work? first = await _store.pickNextRead(skip: hidden);
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => Builder(
        builder: (BuildContext context) {
          final Work? work = first;
          return AlertDialog(
            title: const Text('Your next read'),
            content: work == null
                ? const Text('No unread fic in the library yet.')
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(work.title,
                          style: Theme.of(context).textTheme.titleMedium),
                      if (work.authors.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'by ${work.authors.map((a) => a.name).join(', ')}',
                          ),
                        ),
                      if (work.wordCount != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('${work.wordCount} words'),
                        ),
                      if (work.fandoms.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(work.fandoms.first.name),
                        ),
                    ],
                  ),
            actions: <Widget>[
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close')),
              if (work != null)
                FilledButton(
                  onPressed: () {
                    Navigator.pop(context);
                    // A fresh pick replaces the card.
                    _pick();
                  },
                  child: const Text('Pick again'),
                ),
            ],
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ series

  Widget _seriesCard() {
    return _section(
      title: 'Series',
      children: <Widget>[
        if (_series.isEmpty)
          _empty('No series in the library yet.')
        else
          for (final SeriesGroup group in _series)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(group.name),
              subtitle: Text(<String>[
                '${group.works.length} in the library',
                if (group.missing.isNotEmpty)
                  'missing part${group.missing.length == 1 ? '' : 's'} ${group.missing.join(', ')}',
                if (group.nextToRead != null)
                  'next: ${group.nextToRead!.title}',
              ].join(' · ')),
              children: <Widget>[
                for (final Work work in group.works)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Text('${work.seriesPosition ?? '–'}'),
                    title: Text(work.title),
                    subtitle: Text(work.readingStatus.label),
                  ),
              ],
            ),
      ],
    );
  }

  // ------------------------------------------------------------------ copies

  Widget _copiesCard() {
    return _section(
      title: 'Copies of the same fic',
      children: <Widget>[
        if (_copies.isEmpty)
          _empty('No copies found. Fic Tracker looks for the same AO3 id, or '
              'the same title and author.')
        else
          for (final List<Work> group in _copies) _copyGroup(group),
      ],
    );
  }

  Widget _copyGroup(List<Work> group) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(group.first.title,
              style: Theme.of(context).textTheme.titleSmall),
          for (final Work work in group)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(<String>[
                work.title,
                if (work.authors.isNotEmpty) work.authors.first.name,
                if (work.wordCount != null) '${work.wordCount} words',
                work.readingStatus.label,
              ].join(' · ')),
              subtitle: Text(<String>[
                if (work.notes != null && work.notes!.trim().isNotEmpty)
                  'has notes',
                if (work.currentChapter != null)
                  'at chapter ${work.currentChapter}',
              ].join(' · ')),
              trailing: FilledButton.tonal(
                onPressed: () => _mergeInto(group, work),
                child: const Text('Keep this one'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _mergeInto(List<Work> group, Work keep) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Join these copies?'),
        content: const Text('Fic Tracker keeps this one. Notes are joined, the '
            'further reading place stays, and the other copy goes to the hidden '
            'list. No bookmark is deleted from AO3.'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Join'),
          ),
        ],
      ),
    );
    if (ok != true) {
      return;
    }
    for (final Work other in group) {
      if (other.id != keep.id) {
        await _store.mergeDuplicates(keep, other);
      }
    }
    await _load();
  }

  // ---------------------------------------------------------------- clean up

  Widget _cleanUpCard() {
    return _section(
      title: 'Clean up',
      children: <Widget>[
        Row(
          children: <Widget>[
            const Expanded(child: Text('Look back over')),
            DropdownButton<int>(
              value: _months,
              items: const <DropdownMenuItem<int>>[
                DropdownMenuItem<int>(value: 6, child: Text('6 months')),
                DropdownMenuItem<int>(value: 12, child: Text('12 months')),
                DropdownMenuItem<int>(value: 24, child: Text('24 months')),
              ],
              onChanged: (int? value) async {
                if (value == null) {
                  return;
                }
                _months = value;
                await _load();
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Unread for a long time (${_sitting.length})',
            style: Theme.of(context).textTheme.titleSmall),
        if (_sitting.isEmpty) _empty('Nothing here.'),
        for (final Work work in _sitting.take(20))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(work.title),
            subtitle: Text(work.createdAt == null
                ? 'No date'
                : 'Added ${_date(work.createdAt!)}'),
          ),
        const SizedBox(height: 8),
        Text('In progress, no update for a long time (${_stale.length})',
            style: Theme.of(context).textTheme.titleSmall),
        if (_stale.isEmpty) _empty('Nothing here.'),
        for (final Work work in _stale.take(20))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(work.title),
            subtitle: Text(work.lastUpdated == null
                ? 'Unknown last update'
                : 'Last updated ${_date(work.lastUpdated!)}'),
          ),
        const SizedBox(height: 4),
        Text('This list is for review only. Nothing is changed or deleted.',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  static String _date(DateTime when) =>
      '${when.day.toString().padLeft(2, '0')}/${when.month.toString().padLeft(2, '0')}/${when.year}';

  // ----------------------------------------------------------------- blocked

  Widget _blockedCard() {
    return _section(
      title: 'Blocked authors and tags',
      action: TextButton(
        onPressed: _editBlocked,
        child: const Text('Change'),
      ),
      children: <Widget>[
        if (_blockedAuthors.isEmpty && _blockedTags.isEmpty)
          _empty('Nothing blocked. Blocking hides a fic here; it never deletes '
              'your bookmark and never changes anything on AO3.')
        else ...<Widget>[
          for (final String name in _blockedAuthors) Text('Author: $name'),
          for (final String name in _blockedTags) Text('Tag: $name'),
        ],
      ],
    );
  }

  Future<void> _editBlocked() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => _BlockedScreen(
          authors: _blockedAuthors,
          tags: _blockedTags,
        ),
      ),
    );
    await _load();
  }
}

/// A shelf being made: name plus optional smart rules.
class _ShelfDraft {
  const _ShelfDraft(this.name, this.rules);
  final String name;
  final ShelfRules? rules;
}

class _ShelfDialog extends StatefulWidget {
  const _ShelfDialog();

  @override
  State<_ShelfDialog> createState() => _ShelfDialogState();
}

class _ShelfDialogState extends State<_ShelfDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _tag = TextEditingController();
  final TextEditingController _min = TextEditingController();
  final TextEditingController _max = TextEditingController();
  bool _smart = false;
  ReadingStatus? _status;
  List<TagGroup> _groups = const <TagGroup>[];
  String? _group;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _readGroups());
  }

  Future<void> _readGroups() async {
    if (!mounted) {
      return;
    }
    final List<TagGroup> groups =
        await TagGroupStore.fromAppDatabase(AppScope.of(context).database)
            .all();
    if (mounted) {
      setState(() => _groups = groups);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _tag.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New shelf'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _smart,
              onChanged: (bool value) => setState(() => _smart = value),
              title: const Text('Smart shelf'),
              subtitle: const Text('Fills itself from rules you choose.'),
            ),
            if (_smart) ...<Widget>[
              DropdownButtonFormField<ReadingStatus?>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Reading status'),
                items: <DropdownMenuItem<ReadingStatus?>>[
                  const DropdownMenuItem<ReadingStatus?>(
                    value: null,
                    child: Text('Any status'),
                  ),
                  for (final ReadingStatus status in ReadingStatus.values)
                    DropdownMenuItem<ReadingStatus?>(
                      value: status,
                      child: Text(status.label),
                    ),
                ],
                onChanged: (ReadingStatus? value) =>
                    setState(() => _status = value),
              ),
              TextField(
                controller: _tag,
                decoration: const InputDecoration(
                  labelText: 'A tag or fandom',
                  helperText: 'Leave empty for no tag rule.',
                ),
              ),
              if (_groups.isNotEmpty)
                DropdownButtonFormField<String?>(
                  key: const ValueKey<String>('shelf-group-rule'),
                  initialValue: _group,
                  decoration: const InputDecoration(
                    labelText: 'One of my tag groups',
                    helperText: 'The fic must have at least one tag of it.',
                  ),
                  items: <DropdownMenuItem<String?>>[
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('No group'),
                    ),
                    for (final TagGroup group in _groups)
                      DropdownMenuItem<String?>(
                        value: group.name,
                        child: Text(
                          '${group.name} (${group.tags.length} tags)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (String? value) => setState(() => _group = value),
                ),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _min,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Least words'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _max,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Most words'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final String name = _name.text.trim();
            if (name.isEmpty) {
              return;
            }
            final ShelfRules? rules = _smart
                ? ShelfRules(
                    status: _status,
                    tag: _tag.text.trim().isEmpty ? null : _tag.text.trim(),
                    group: _group,
                    minWords: int.tryParse(_min.text.trim()),
                    maxWords: int.tryParse(_max.text.trim()),
                  )
                : null;
            Navigator.pop(context, _ShelfDraft(name, rules));
          },
          child: const Text('Make shelf'),
        ),
      ],
    );
  }
}

/// The works of one shelf, with their order.
class _ShelfWorksScreen extends StatefulWidget {
  const _ShelfWorksScreen({
    required this.shelf,
    required this.works,
    required this.initialWorks,
  });

  final Shelf shelf;
  final List<Work> works;
  final List<Work> initialWorks;

  @override
  State<_ShelfWorksScreen> createState() => _ShelfWorksScreenState();
}

class _ShelfWorksScreenState extends State<_ShelfWorksScreen>
    with BulkListSelection<_ShelfWorksScreen> {
  late List<Work> _works = widget.works;

  @override
  Future<void> onBulkDone() => _reload();

  Future<void> _reload() async {
    final AppScope scope = AppScope.of(context);
    final OrgStore store = OrgStore(scope.database, scope.workDao);
    final List<Work> next = widget.shelf.isSmart
        ? await store.worksForRules(widget.shelf.rules!)
        : await store.worksInShelf(widget.shelf.id);
    if (mounted) {
      setState(() => _works = next);
    }
  }

  Future<void> _open(Work work) async {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (BuildContext context) => WorkDetailScreen(workId: id),
    ));
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    bindShown(<int>[
      for (final Work work in _works)
        if (work.id != null) work.id!,
    ]);
    return Scaffold(
      appBar: AppBar(title: Text(widget.shelf.name)),
      floatingActionButton: widget.shelf.isSmart
          ? null
          : FloatingActionButton.extended(
              onPressed: _addWorks,
              icon: const Icon(Icons.add),
              label: const Text('Add fics'),
            ),
      body: dragRegion(ListView(
        children: <Widget>[
          bulkBar(),
          if (widget.shelf.isSmart)
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: Text(widget.shelf.rules!.describe()),
              subtitle:
                  const Text('This shelf fills itself. To take a fic out, '
                      'change the fic or the rules.'),
            ),
          if (_works.isEmpty) const ListTile(title: Text('No fics here yet.')),
          for (int i = 0; i < _works.length; i++)
            dragItem(
              _works[i].id ?? -1,
              ListTile(
                leading: Checkbox(
                  value: selection.contains(_works[i].id ?? -1),
                  semanticLabel: 'Tick ${_works[i].title}',
                  onChanged: (bool? value) => toggleBulk(_works[i]),
                ),
                selected: selection.contains(_works[i].id ?? -1),
                title: Text(_works[i].title),
                subtitle: Text(<String>[
                  if (_works[i].authors.isNotEmpty)
                    _works[i].authors.first.name,
                  _works[i].readingStatus.label,
                ].join(' · ')),
                onTap: () {
                  if (!tapOpens(_works[i])) {
                    return;
                  }
                  _open(_works[i]);
                },
                onLongPress: () => toggleBulk(_works[i]),
                trailing: widget.shelf.isSmart
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          IconButton(
                            tooltip: 'Move up',
                            onPressed: i == 0 ? null : () => _move(i, -1),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                          IconButton(
                            tooltip: 'Move down',
                            onPressed: i == _works.length - 1
                                ? null
                                : () => _move(i, 1),
                            icon: const Icon(Icons.arrow_downward),
                          ),
                          IconButton(
                            tooltip: 'Take out of this shelf',
                            onPressed: () => _remove(_works[i]),
                            icon: const Icon(Icons.playlist_remove),
                          ),
                        ],
                      ),
              ),
            ),
        ],
      )),
    );
  }

  Future<void> _addWorks() async {
    final List<Work> all = await AppScope.of(context).workDao.all();
    if (!mounted) {
      return;
    }
    final Set<int> chosen = <int>{
      for (final Work work in _works)
        if (work.id != null) work.id!,
    };
    final List<Work>? picked = await showDialog<List<Work>>(
      context: context,
      builder: (BuildContext context) =>
          _AddWorksDialog(works: all, already: chosen),
    );
    if (picked == null || picked.isEmpty || !mounted) {
      return;
    }
    final OrgStore store =
        OrgStore(AppScope.of(context).database, AppScope.of(context).workDao);
    for (final Work work in picked) {
      if (work.id != null) {
        await store.addToShelf(widget.shelf.id, work.id!);
      }
    }
    final List<Work> next = await store.worksInShelf(widget.shelf.id);
    if (!mounted) {
      return;
    }
    setState(() => _works = next);
  }

  Future<void> _move(int index, int delta) async {
    final Work work = _works[index];
    if (work.id == null) {
      return;
    }
    await OrgStore(AppScope.of(context).database, AppScope.of(context).workDao)
        .moveInShelf(widget.shelf.id, work.id!, delta);
    final List<Work> next = List<Work>.of(_works);
    next.removeAt(index);
    next.insert(index + delta, work);
    setState(() => _works = next);
  }

  Future<void> _remove(Work work) async {
    if (work.id == null) {
      return;
    }
    await OrgStore(AppScope.of(context).database, AppScope.of(context).workDao)
        .removeFromShelf(widget.shelf.id, work.id!);
    if (!mounted) {
      return;
    }
    setState(() => _works = <Work>[
          for (final Work w in _works)
            if (w.id != work.id) w,
        ]);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${work.title} is out of ${widget.shelf.name}.')),
    );
  }
}

/// Picks works to put on a shelf, with a search box.
class _AddWorksDialog extends StatefulWidget {
  const _AddWorksDialog({required this.works, required this.already});

  final List<Work> works;
  final Set<int> already;

  @override
  State<_AddWorksDialog> createState() => _AddWorksDialogState();
}

class _AddWorksDialogState extends State<_AddWorksDialog> {
  final TextEditingController _search = TextEditingController();
  final Set<int> _chosen = <int>{};
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final List<Work> shown = <Work>[
      for (final Work work in widget.works)
        if (work.id != null &&
            !widget.already.contains(work.id) &&
            (_text.isEmpty ||
                work.title.toLowerCase().contains(_text) ||
                work.authors.any((a) => a.name.toLowerCase().contains(_text))))
          work,
    ]..sort((Work a, Work b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return AlertDialog(
      title: const Text('Add fics to this shelf'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: <Widget>[
            TextField(
              controller: _search,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Search by title or author',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (String value) =>
                  setState(() => _text = value.toLowerCase().trim()),
            ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('No fic matches.'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (BuildContext context, int i) {
                        final Work work = shown[i];
                        return CheckboxListTile(
                          value: _chosen.contains(work.id),
                          title:
                              Text(work.title, overflow: TextOverflow.ellipsis),
                          subtitle:
                              Text(work.authors.map((a) => a.name).join(', ')),
                          onChanged: (bool? value) => setState(() {
                            if (value == true) {
                              _chosen.add(work.id!);
                            } else {
                              _chosen.remove(work.id);
                            }
                          }),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.pop(context, <Work>[
                    for (final Work work in widget.works)
                      if (work.id != null && _chosen.contains(work.id)) work,
                  ]),
          child: Text('Add ${_chosen.length}'),
        ),
      ],
    );
  }
}

/// Blocked authors and tags. Hiding only.
class _BlockedScreen extends StatefulWidget {
  const _BlockedScreen({required this.authors, required this.tags});

  final List<String> authors;
  final List<String> tags;

  @override
  State<_BlockedScreen> createState() => _BlockedScreenState();
}

class _BlockedScreenState extends State<_BlockedScreen> {
  late List<String> _authors = widget.authors;
  late List<String> _tags = widget.tags;

  OrgStore get _store => OrgStore(
        AppScope.of(context).database,
        AppScope.of(context).workDao,
      );

  Future<void> _add(String kind) async {
    final TextEditingController controller = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(kind == 'author' ? 'Block an author' : 'Block a tag'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: kind == 'author' ? 'Author name' : 'Tag',
          ),
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Block'),
          ),
        ],
      ),
    );
    if (ok == true && controller.text.trim().isNotEmpty) {
      await _store.block(kind, controller.text);
      await _reload();
    }
  }

  Future<void> _reload() async {
    final List<String> authors = await _store.blocked('author');
    final List<String> tags = await _store.blocked('tag');
    if (!mounted) {
      return;
    }
    setState(() {
      _authors = authors;
      _tags = tags;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked authors and tags')),
      body: ListView(
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.all(16),
            child:
                Text('Blocking hides a fic from your library lists. It never '
                    'deletes your bookmark and never changes anything on AO3.'),
          ),
          ListTile(
            leading: const Icon(Icons.person_off_outlined),
            title: const Text('Block an author'),
            onTap: () => _add('author'),
          ),
          for (final String name in _authors)
            ListTile(
              title: Text(name),
              trailing: IconButton(
                tooltip: 'Stop blocking',
                icon: const Icon(Icons.close),
                onPressed: () async {
                  await _store.unblock('author', name);
                  await _reload();
                },
              ),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.label_off_outlined),
            title: const Text('Block a tag'),
            onTap: () => _add('tag'),
          ),
          for (final String name in _tags)
            ListTile(
              title: Text(name),
              trailing: IconButton(
                tooltip: 'Stop blocking',
                icon: const Icon(Icons.close),
                onPressed: () async {
                  await _store.unblock('tag', name);
                  await _reload();
                },
              ),
            ),
        ],
      ),
    );
  }
}
