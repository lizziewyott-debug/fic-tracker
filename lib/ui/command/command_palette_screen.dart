/// The command palette: Ctrl+K on Windows, or the search button on Android.
///
/// Type a few letters to find an action, a fic, a shelf, a fandom or ship page
/// or one of my tag groups. Actions that change fics open a picker first, so I
/// see the list, and every change offers Undo. Nothing is sent anywhere.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/command/command_palette.dart';
import '../../core/library/bulk_actions.dart';
import '../../core/library/library_columns.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/reading/up_next_store.dart';
import '../browse/tag_page_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../dashboard/removed_fics_screen.dart';
import '../library/library_screen.dart';
import '../org/organize_screen.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';
import '../tags/tag_groups_screen.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class CommandPaletteScreen extends StatefulWidget {
  const CommandPaletteScreen({super.key});

  /// Opens the palette above the current screen.
  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (BuildContext _) => const CommandPaletteScreen(),
      ));

  @override
  State<CommandPaletteScreen> createState() => _CommandPaletteScreenState();
}

class _CommandPaletteScreenState extends State<CommandPaletteScreen> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode(debugLabel: 'command-palette');
  final ScrollController _scroll = ScrollController();

  CommandCatalog? _catalog;
  List<CommandItem> _items = const <CommandItem>[];
  int _at = 0;
  bool _loading = true;
  String? _problem;

  /// A fic action waiting for its fics.
  CommandAction? _pending;

  /// The fics picked for the pending action.
  final Set<int> _picked = <int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final List<Work> works = await scope.workDao.all();
      final CommandCatalog catalog =
          await CommandCatalog.of(scope.database, works);
      if (!mounted) {
        return;
      }
      setState(() {
        _catalog = catalog;
        _items = catalog.idle;
        _loading = false;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _problem = tr(
              'screen.command.command.palette.screen.the_palette_could_not_be_read',
              <String, String>{'value1': describeProblem(error).message});
        });
      }
    }
  }

  void _onChanged(String value) {
    final CommandCatalog? catalog = _catalog;
    if (catalog == null) {
      return;
    }
    setState(() {
      _items = catalog.search(value);
      _at = 0;
    });
  }

  void _move(int delta) {
    if (_items.isEmpty) {
      return;
    }
    setState(() {
      _at = (_at + delta).clamp(0, _items.length - 1);
    });
  }

  Future<void> _choose(CommandItem item) async {
    final CommandCatalog? catalog = _catalog;
    if (catalog == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    switch (item.kind) {
      case CommandKind.action:
        final CommandAction? action = _actionFor(item.id);
        if (action == null) {
          return;
        }
        if (action.needsFics) {
          setState(() {
            _pending = action;
            _picked.clear();
            _text.clear();
            _items = catalog.fics;
            _at = 0;
          });
          _focus.requestFocus();
          return;
        }
        await CommandRecents(scope.database).remember(action.id);
        await _runSimple(action.id);
      case CommandKind.fic:
        if (_pending != null) {
          _togglePick(item.workId!);
          return;
        }
        await _openWork(item.workId!);
      case CommandKind.shelf:
        await OrganizeScreen.open(context);
      case CommandKind.tagPage:
        final bool isShip = item.id.startsWith('ship-');
        await TagPageScreen.open(context, item.label, isShip: isShip);
      case CommandKind.tagGroup:
        await TagGroupsScreen.open(context);
    }
    if (mounted) {
      await _reloadIdle();
    }
  }

  Future<void> _reloadIdle() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    final CommandCatalog catalog =
        await CommandCatalog.of(scope.database, works);
    if (!mounted) {
      return;
    }
    setState(() {
      _catalog = catalog;
      _items = catalog.idle;
      _at = 0;
      _pending = null;
      _picked.clear();
      _text.clear();
    });
  }

  CommandAction? _actionFor(String id) {
    for (final CommandAction action in kCommandActions) {
      if (action.id == id) {
        return action;
      }
    }
    return null;
  }

  Future<void> _runSimple(String id) async {
    switch (id) {
      case 'open-library':
        await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (BuildContext _) => const LibraryScreen()));
      case 'open-search':
        await SearchScreen.open(context);
      case 'open-dashboard':
      case 'open-up-next':
        await DashboardScreen.open(context);
      case 'open-settings':
        await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (BuildContext _) => const SettingsScreen()));
      case 'open-shelves':
        await OrganizeScreen.open(context);
      case 'open-tag-groups':
        await TagGroupsScreen.open(context);
      case 'open-removed':
        await RemovedFicsScreen.open(context);
    }
  }

  void _togglePick(int? id) {
    if (id == null) {
      return;
    }
    setState(() {
      if (!_picked.remove(id)) {
        _picked.add(id);
      }
    });
  }

  Future<void> _openWork(int id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (BuildContext _) => WorkDetailScreen(workId: id)));
  }

  Future<void> _apply() async {
    final CommandAction? action = _pending;
    if (action == null || _picked.isEmpty) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.findByIds(_picked.toList());
    if (!mounted) {
      return;
    }
    if (action.id == 'open-fic') {
      if (works.length == 1 && works.first.id != null) {
        await _openWork(works.first.id!);
      } else {
        _say(tr(
            'screen.command.command.palette.screen.pick_one_fic_to_open_it'));
      }
      return;
    }
    if (action.id == 'add-up-next') {
      final UpNextStore queue = UpNextStore.fromAppDatabase(scope.database);
      int added = 0;
      for (final Work work in works) {
        if (work.id != null && await queue.add(work.id!)) {
          added++;
        }
      }
      await CommandRecents(scope.database).remember(action.id);
      _say(added == 1
          ? '1 fic is at the end of Up next.'
          : tr(
              'screen.command.command.palette.screen.value1_fics_are_at_the_end',
              <String, String>{'value1': '$added'}));
      if (mounted) {
        await _reloadIdle();
      }
      return;
    }

    final BulkActions bulk = BulkActions(
      database: scope.database,
      works: scope.workDao,
      settings: scope.settingsDao,
      columns: LibraryColumnStore(scope.settingsDao),
    );
    final BulkRun run = action.id == 'mark-read'
        ? await bulk.setReadingStatus(works, ReadingStatus.read)
        : await bulk.setFavourite(works, true);
    await CommandRecents(scope.database).remember(action.id);
    if (!mounted) {
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(run.changed
          ? run.summary
          : tr('screen.bulk.screen.selection.nothing_needed_to_change')),
      action: run.undo == null
          ? null
          : SnackBarAction(
              label: tr('screen.bulk.bulk.bar.undo'),
              onPressed: () async {
                await run.undo!.apply();
              },
            ),
    ));
    await _reloadIdle();
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _back() {
    if (_pending != null) {
      setState(() {
        _pending = null;
        _picked.clear();
        _items = _catalog?.idle ?? const <CommandItem>[];
      });
      return;
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final CommandAction? pending = _pending;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: pending == null
              ? tr('screen.command.command.palette.screen.close_the_palette')
              : tr('screen.command.command.palette.screen.back_to_the_actions'),
          onPressed: _back,
          icon: Icon(pending == null ? Icons.close : Icons.arrow_back),
        ),
        title: Text(
            pending == null ? tr('screen.app.quick_actions') : pending.label),
        actions: <Widget>[
          if (pending != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                key: const ValueKey<String>('command-apply'),
                onPressed: _picked.isEmpty ? null : _apply,
                child: Text(
                  _picked.isEmpty
                      ? tr('screen.command.command.palette.screen.apply')
                      : tr(
                          'screen.command.command.palette.screen.apply_to_value1',
                          <String, String>{'value1': '${_picked.length}'}),
                ),
              ),
            ),
        ],
      ),
      body: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
          const SingleActivator(LogicalKeyboardKey.enter): () {
            if (_items.isEmpty) {
              return;
            }
            final int at = _at.clamp(0, _items.length - 1);
            _choose(_items[at]);
          },
          const SingleActivator(LogicalKeyboardKey.escape): _back,
        },
        child: Focus(
          autofocus: true,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  key: const ValueKey<String>('command-field'),
                  controller: _text,
                  focusNode: _focus,
                  autofocus: true,
                  onChanged: _onChanged,
                  decoration: InputDecoration(
                    hintText: pending == null
                        ? tr(
                            'screen.command.command.palette.screen.type_an_action_fic_shelf_or')
                        : tr(
                            'screen.command.command.palette.screen.find_the_fics_then_tick_them'),
                    prefixIcon: const Icon(Icons.bolt, size: 20),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_problem!,
                      style: TextStyle(color: theme.colorScheme.error)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    pending == null
                        ? tr(
                            'screen.command.command.palette.screen.to_choose_enter_to_run_esc')
                        : tr(
                            'screen.command.command.palette.screen.tick_the_fics_then_press_apply'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
              const Divider(height: 8),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _items.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                tr('screen.command.command.palette.screen.nothing_matches_those_letters'),
                                key: const ValueKey<String>('command-empty'),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scroll,
                            itemCount: _items.length,
                            itemBuilder: (BuildContext context, int index) {
                              final CommandItem item = _items[index];
                              final bool chosen = index == _at;
                              if (pending != null ||
                                  item.kind == CommandKind.fic) {
                                return CheckboxListTile(
                                  key: ValueKey<String>('command-${item.id}'),
                                  value: item.workId == null
                                      ? false
                                      : _picked.contains(item.workId),
                                  selected: chosen,
                                  dense: true,
                                  title: Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: item.hint.isEmpty
                                      ? null
                                      : Text(
                                          item.hint,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                  onChanged: (_) => _choose(item),
                                );
                              }
                              return ListTile(
                                key: ValueKey<String>('command-${item.id}'),
                                selected: chosen,
                                dense: true,
                                leading: Icon(_iconFor(item.kind), size: 20),
                                title: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: item.hint.isEmpty
                                    ? null
                                    : Text(
                                        item.hint,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                onTap: () => _choose(item),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _iconFor(CommandKind kind) {
    switch (kind) {
      case CommandKind.action:
        return Icons.bolt;
      case CommandKind.fic:
        return Icons.menu_book_outlined;
      case CommandKind.shelf:
        return Icons.collections_bookmark_outlined;
      case CommandKind.tagPage:
        return Icons.sell_outlined;
      case CommandKind.tagGroup:
        return Icons.folder_special_outlined;
    }
  }
}
