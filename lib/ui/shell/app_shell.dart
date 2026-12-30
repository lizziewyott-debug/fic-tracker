/// The new app shell: a resizable side rail on Windows and tablets, and a
/// bottom bar with More on phones.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/org/org_store.dart';
import '../../core/profiles/profile_store.dart';
import '../../core/shell/shell_state.dart';
import '../../core/tags/tag_edit_store.dart';
import '../command/command_palette_screen.dart';
import '../search/search_screen.dart';
import '../settings/profiles_screen.dart';
import '../work/work_detail_screen.dart';
import 'shell_pages.dart';
import 'shell_tour.dart';
import 'sync_button.dart';

const double _kRailBreakpoint = 700;

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final GlobalKey<SyncButtonState> _syncKey = GlobalKey<SyncButtonState>();
  final Map<ShellPageId, Widget> _cache = <ShellPageId, Widget>{};

  ShellState _state = ShellState();
  ShellPageId _page = ShellPageId.home;
  bool _loaded = false;
  bool _tourShown = false;
  int _refreshCount = 0;
  List<Shelf> _shelves = const <Shelf>[];
  Map<int, int> _shelfCounts = const <int, int>{};
  int _unreadNotices = 0;
  int _pendingEdits = 0;
  Timer? _badgeTimer;

  ShellStateStore get _store =>
      ShellStateStore(AppScope.of(context).settingsDao);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _loadState();
      _badgeTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) {
          _loadBadges();
          _loadShelfData();
        }
      });
    }
  }

  @override
  void dispose() {
    _badgeTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadState() async {
    final ShellState loaded = await _store.load();
    if (!mounted) {
      return;
    }
    setState(() => _state = loaded);
    await _loadShelfData();
    await _loadBadges();
    if (!loaded.tourDone && !_tourShown && mounted) {
      _tourShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) {
          return;
        }
        await ShellTourDialog.show(context);
        if (!mounted) {
          return;
        }
        _update(_state.copyWith(tourDone: true));
      });
    }
  }

  Future<void> _loadShelfData() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    try {
      final OrgStore org = OrgStore(scope.database, scope.workDao);
      final List<Shelf> shelves = await org.shelves();
      final Map<int, int> counts = <int, int>{};
      for (final Shelf shelf in shelves) {
        if (shelf.rules != null) {
          try {
            counts[shelf.id] = (await org.worksForRules(shelf.rules!)).length;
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
        _shelfCounts = counts;
      });
    } on Object {
      // A shelf list that cannot be read only leaves the section short.
    }
  }

  Future<void> _loadBadges() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    int unread = 0;
    int pending = 0;
    try {
      unread = await scope.syncService?.unreadNoticeCount() ?? 0;
    } on Object {
      unread = 0;
    }
    try {
      pending =
          (await TagEditStore.fromAppDatabase(scope.database).waiting()).length;
    } on Object {
      pending = 0;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _unreadNotices = unread;
      _pendingEdits = pending;
    });
  }

  void _update(ShellState next, {bool save = true}) {
    if (!mounted) {
      return;
    }
    setState(() => _state = next);
    if (save) {
      unawaited(_store.save(next));
    }
  }

  void _select(ShellPageId page) {
    if (!mounted) {
      return;
    }
    setState(() {
      _page = page;
      _state = _state.visited(page.key);
    });
    unawaited(_store.save(_state));
    if (page == ShellPageId.shelves) {
      _loadShelfData();
    }
    _loadBadges();
  }

  /// Goes back to Home, the same place the phone Back button goes.
  void _goBack() {
    if (_page != ShellPageId.home) {
      _select(ShellPageId.home);
    }
  }

  Future<void> _phoneOpen(ShellPageId page) async {
    if (page == ShellPageId.home || page == ShellPageId.libraryAll) {
      _select(page);
      return;
    }
    _update(_state.visited(page.key));
    await pushShellPage(context, page);
    if (!mounted) {
      return;
    }
    await _loadShelfData();
    await _loadBadges();
  }

  Future<void> _refreshCurrent() async {
    if (!mounted) {
      return;
    }
    setState(() {
      _cache.remove(_page);
      _refreshCount++;
    });
    await _loadShelfData();
    await _loadBadges();
  }

  Widget _pageWidget(ShellPageId page) {
    return _cache.putIfAbsent(
      page,
      () => KeyedSubtree(
        key: ValueKey<String>('shell-page-${page.key}-$_refreshCount'),
        child: shellPageFor(page),
      ),
    );
  }

  String _titleFor(BuildContext context, String page) {
    final AppScope scope = AppScope.of(context);
    final String? name = scope.profile?.name.trim();
    if (name == null || name.isEmpty) {
      return page;
    }
    final bool saysSomething = scope.profiles.length > 1 || name != 'Main';
    return saysSomething
        ? tr('screen.app.value1_value2',
            <String, String>{'value1': page, 'value2': name})
        : page;
  }

  // --------------------------------------------------------------- keyboard

  ShortcutActivator? _activatorFor(String token) {
    if (token.isEmpty || token == 'none' || token == 'unset') {
      return null;
    }
    bool ctrl = false;
    bool shift = false;
    bool alt = false;
    String last = '';
    for (final String part in token.split('+')) {
      switch (part) {
        case 'ctrl':
          ctrl = true;
        case 'shift':
          shift = true;
        case 'alt':
          alt = true;
        default:
          last = part;
      }
    }
    LogicalKeyboardKey? key;
    if (last.length == 1 && RegExp(r'[0-9]').hasMatch(last)) {
      key = LogicalKeyboardKey(
        LogicalKeyboardKey.digit0.keyId + int.parse(last),
      );
    } else if (last.length == 1 && RegExp(r'[a-zA-Z]').hasMatch(last)) {
      key = LogicalKeyboardKey(
        LogicalKeyboardKey.keyA.keyId +
            last.toUpperCase().codeUnitAt(0) -
            'A'.codeUnitAt(0),
      );
    } else if (last == '/') {
      key = LogicalKeyboardKey.slash;
    }
    if (key == null) {
      return null;
    }
    return SingleActivator(key, control: ctrl, shift: shift, alt: alt);
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts(BuildContext context) {
    final Map<ShortcutActivator, VoidCallback> bindings =
        <ShortcutActivator, VoidCallback>{};
    for (final ShellShortcutAction action in ShellShortcutAction.values) {
      final ShortcutActivator? activator =
          _activatorFor(_state.shortcutFor(action));
      if (activator == null) {
        continue;
      }
      bindings[activator] = () {
        switch (action) {
          case ShellShortcutAction.home:
            _select(ShellPageId.home);
          case ShellShortcutAction.library:
            _select(ShellPageId.libraryAll);
          case ShellShortcutAction.search:
            SearchScreen.open(context);
          case ShellShortcutAction.commandPalette:
            CommandPaletteScreen.open(context);
          case ShellShortcutAction.sync:
            _syncKey.currentState?.triggerSync();
          case ShellShortcutAction.refresh:
            _refreshCurrent();
          case ShellShortcutAction.shortcutsHelp:
            _showShortcutsHelp();
        }
      };
    }
    return bindings;
  }

  Future<void> _showShortcutsHelp() async {
    final List<Widget> rows = <Widget>[];
    for (final ShellShortcutAction action in ShellShortcutAction.values) {
      final String token = _state.shortcutFor(action);
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(tr(action.labelKey))),
            Text(shortcutLabel(token)),
          ],
        ),
      ));
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const ValueKey<String>('shortcuts-help'),
        title: Text(tr('shell.shortcuts.title')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.close')),
          ),
          FilledButton(
            key: const ValueKey<String>('shortcuts-edit'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _showShortcutEditor();
            },
            child: Text(tr('shell.shortcuts.edit')),
          ),
        ],
      ),
    );
  }

  Future<void> _showShortcutEditor() async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) {
          return AlertDialog(
            key: const ValueKey<String>('shortcuts-editor'),
            title: Text(tr('shell.shortcuts.title')),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final ShellShortcutAction action
                        in ShellShortcutAction.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: <Widget>[
                            Expanded(child: Text(tr(action.labelKey))),
                            DropdownButton<String>(
                              key: ValueKey<String>('shortcut-${action.key}'),
                              value: _state.shortcutFor(action),
                              items: <DropdownMenuItem<String>>[
                                for (final String token in kShortcutTokens)
                                  DropdownMenuItem<String>(
                                    value: token,
                                    child: Text(
                                      token == 'none' || token == 'unset'
                                          ? tr('shell.shortcuts.unset')
                                          : shortcutLabel(token),
                                    ),
                                  ),
                              ],
                              onChanged: (String? value) {
                                if (value == null) {
                                  return;
                                }
                                _update(_state.assignShortcut(action, value));
                                setDialogState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                key: const ValueKey<String>('shortcuts-reset'),
                onPressed: () {
                  _update(_state.resetShortcuts());
                  setDialogState(() {});
                },
                child: Text(tr('shell.shortcuts.reset')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(tr('common.close')),
              ),
            ],
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------ section edit

  Future<void> _editSections() async {
    final List<ShellSection> editable = <ShellSection>[
      ShellSection.library,
      ShellSection.shelves,
      ShellSection.browse,
      ShellSection.track,
      ShellSection.tools,
    ];
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) {
          return AlertDialog(
            key: const ValueKey<String>('sections-editor'),
            title: Text(tr('shell.sections.edit')),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final ShellSection section in editable)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(_sectionLabel(section)),
                        leading: Checkbox(
                          key: ValueKey<String>('section-show-${section.key}'),
                          value: !_state.hiddenSections.contains(section),
                          onChanged: (bool? value) {
                            _update(_state.withSectionHidden(
                                section, value != true));
                            setDialogState(() {});
                          },
                        ),
                        trailing: IconButton(
                          key:
                              ValueKey<String>('section-rename-${section.key}'),
                          tooltip: tr('shell.sections.rename'),
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () async {
                            final String? name = await _askText(
                              title: tr('shell.sections.rename'),
                              initial: _state.sectionNames[section] ??
                                  tr(section.labelKey),
                            );
                            if (name == null) {
                              return;
                            }
                            _update(_state.withSectionName(
                                section, name.trim().isEmpty ? null : name));
                            setDialogState(() {});
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                key: const ValueKey<String>('sections-reset-names'),
                onPressed: () {
                  _update(_state.copyWith(
                    sectionNames: <ShellSection, String>{},
                    hiddenSections: <ShellSection>{},
                  ));
                  setDialogState(() {});
                },
                child: Text(tr('shell.sections.reset')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(tr('common.close')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<String?> _askText({required String title, String initial = ''}) {
    final TextEditingController text = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: text,
          autofocus: true,
          decoration: InputDecoration(labelText: title),
          onSubmitted: (String value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('shell-text-save'),
            onPressed: () => Navigator.of(dialogContext).pop(text.text),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
  }

  String _sectionLabel(ShellSection section) {
    final String value = _state.sectionLabel(section);
    return value.startsWith('shell.') ? tr(value) : value;
  }

  String _pageLabel(ShellPageId page) => tr(page.labelKey);

  String _keyLabel(String key) {
    if (key.startsWith('shelf:')) {
      final int? id = int.tryParse(key.substring('shelf:'.length));
      for (final Shelf shelf in _shelves) {
        if (shelf.id == id) {
          return shelf.name;
        }
      }
      return tr('shell.rail.shelf');
    }
    final ShellPageId? page =
        ShellPageId.values.where((ShellPageId p) => p.key == key).firstOrNull;
    return page == null ? key : _pageLabel(page);
  }

  int _badgeFor(ShellPageId page) {
    if (page == ShellPageId.libraryAll) {
      return _unreadNotices;
    }
    if (page == ShellPageId.bookmarkTagEdits) {
      return _pendingEdits;
    }
    return 0;
  }

  IconData _sectionIcon(ShellSection section) {
    switch (section) {
      case ShellSection.home:
        return Icons.home_outlined;
      case ShellSection.library:
        return Icons.local_library_outlined;
      case ShellSection.shelves:
        return Icons.collections_bookmark_outlined;
      case ShellSection.browse:
        return Icons.explore_outlined;
      case ShellSection.track:
        return Icons.insights_outlined;
      case ShellSection.tools:
        return Icons.build_outlined;
      case ShellSection.account:
        return Icons.settings_outlined;
    }
  }

  IconData _pageIcon(ShellPageId page) {
    switch (page) {
      case ShellPageId.home:
        return Icons.home_outlined;
      case ShellPageId.libraryAll:
        return Icons.local_library_outlined;
      case ShellPageId.libraryReading:
        return Icons.auto_stories_outlined;
      case ShellPageId.libraryTbr:
        return Icons.bookmark_border;
      case ShellPageId.libraryUpNext:
        return Icons.playlist_play;
      case ShellPageId.libraryWaitComplete:
        return Icons.hourglass_empty;
      case ShellPageId.libraryFavorites:
        return Icons.favorite_border;
      case ShellPageId.libraryDownloaded:
        return Icons.download_outlined;
      case ShellPageId.libraryDeleted:
        return Icons.link_off;
      case ShellPageId.shelves:
        return Icons.collections_bookmark_outlined;
      case ShellPageId.fandoms:
        return Icons.tag;
      case ShellPageId.ships:
        return Icons.favorite_outline;
      case ShellPageId.authors:
        return Icons.people_outline;
      case ShellPageId.tags:
        return Icons.sell_outlined;
      case ShellPageId.series:
        return Icons.library_books_outlined;
      case ShellPageId.collections:
        return Icons.emoji_events_outlined;
      case ShellPageId.wipTracker:
        return Icons.pending_actions_outlined;
      case ShellPageId.goals:
        return Icons.flag_outlined;
      case ShellPageId.bingo:
        return Icons.grid_on;
      case ShellPageId.calendar:
        return Icons.calendar_month_outlined;
      case ShellPageId.stats:
        return Icons.bar_chart;
      case ShellPageId.yearReview:
        return Icons.auto_awesome_outlined;
      case ShellPageId.importSync:
        return Icons.sync;
      case ShellPageId.downloads:
        return Icons.download_outlined;
      case ShellPageId.backups:
        return Icons.backup_outlined;
      case ShellPageId.bookmarkTagEdits:
        return Icons.sell_outlined;
      case ShellPageId.health:
        return Icons.health_and_safety_outlined;
      case ShellPageId.activityLog:
        return Icons.history;
      case ShellPageId.trash:
        return Icons.delete_outline;
      case ShellPageId.settings:
        return Icons.settings_outlined;
      case ShellPageId.help:
        return Icons.help_outline;
    }
  }

  // ------------------------------------------------------------------ rail

  Widget _railDestination({
    required BuildContext context,
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool expanded = true,
    Widget? trailing,
    int badge = 0,
    Key? key,
    String? tip,
  }) {
    final ThemeData theme = Theme.of(context);
    final Color iconColor = selected
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurfaceVariant;
    final Widget iconWidget = badge > 0
        ? Badge.count(
            count: badge, child: Icon(icon, size: 20, color: iconColor))
        : Icon(icon, size: 20, color: iconColor);
    final Widget content;
    if (!expanded) {
      content = Container(
        width: 64,
        height: 44,
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primaryContainer : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(child: iconWidget),
      );
    } else {
      content = Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primaryContainer : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: <Widget>[
            iconWidget,
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Semantics(
        key: key,
        button: true,
        selected: selected,
        label: label,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Tooltip(
            message: expanded ? '' : (tip ?? label),
            waitDuration: const Duration(milliseconds: 500),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onTap,
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _railPageRow(
    BuildContext context,
    ShellPageId page, {
    bool expanded = true,
    bool showPinMenu = true,
  }) {
    final bool selected = _page == page;
    final bool pinned = _state.pinned.contains(page.key);
    return _railDestination(
      context: context,
      key: ValueKey<String>('rail-page-${page.key}'),
      icon: _pageIcon(page),
      label: _pageLabel(page),
      selected: selected,
      expanded: expanded,
      badge: _badgeFor(page),
      tip: _pageLabel(page),
      onTap: () {
        if (page != ShellPageId.home && page != ShellPageId.libraryAll) {
          _update(_state.visited(page.key));
        }
        _select(page);
      },
      trailing: expanded && showPinMenu
          ? PopupMenuButton<String>(
              key: ValueKey<String>('rail-page-menu-${page.key}'),
              padding: EdgeInsets.zero,
              iconSize: 16,
              tooltip: tr('shell.rail.page_options'),
              icon: const Icon(Icons.more_horiz, size: 16),
              onSelected: (String action) {
                if (action == 'pin') {
                  _update(_state.pin(page.key));
                } else if (action == 'unpin') {
                  _update(_state.unpin(page.key));
                }
              },
              itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: pinned ? 'unpin' : 'pin',
                  child: Text(tr(pinned
                      ? 'shell.rail.unpin_page'
                      : 'shell.rail.pin_page')),
                ),
              ],
            )
          : null,
    );
  }

  Widget _railHeaderButton(
      BuildContext context, IconData icon, String tooltip, VoidCallback onTap,
      {Key? key}) {
    return Semantics(
      key: key,
      button: true,
      label: tooltip,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Tooltip(
          message: tooltip,
          excludeFromSemantics: true,
          child: IconButton(
            tooltip: tooltip,
            onPressed: onTap,
            icon: Icon(icon, size: 20),
            visualDensity: VisualDensity.compact,
          ),
        ),
      ),
    );
  }

  Widget _railHeader(BuildContext context, bool expanded) {
    final AppScope scope = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final List<Profile> profiles = scope.profiles;
    final Profile? current = scope.profile;
    final bool showProfile = profiles.length > 1 ||
        (current != null &&
            current.name.trim().isNotEmpty &&
            current.name.trim() != 'Main');
    final Widget mark = Container(
      key: const ValueKey<String>('app-mark'),
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: const Color(0xFF5B2A5E),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Icon(Icons.menu_book, color: Color(0xFFF2B33D), size: 18),
    );
    final Widget toggle = _railHeaderButton(
      context,
      expanded ? Icons.chevron_left : Icons.chevron_right,
      tr(expanded ? 'shell.rail.collapse' : 'shell.rail.expand'),
      () => _update(_state.withRail(expanded: !expanded)),
      key: const ValueKey<String>('rail-toggle'),
    );
    final Widget backButton = _page == ShellPageId.home
        ? const SizedBox.shrink()
        : _railHeaderButton(
            context,
            Icons.arrow_back,
            tr('common.back'),
            _goBack,
            key: const ValueKey<String>('shell-back'),
          );
    Widget profileWidget = const SizedBox.shrink();
    if (showProfile) {
      final Widget label = expanded
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                CircleAvatar(
                  radius: 11,
                  child: Text(
                    (current?.name.trim().isNotEmpty ?? false)
                        ? current!.name.trim()[0].toUpperCase()
                        : '?',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    current?.name.trim().isNotEmpty == true
                        ? current!.name.trim()
                        : tr('shell.rail.profile'),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const Icon(Icons.arrow_drop_down, size: 18),
              ],
            )
          : CircleAvatar(
              radius: 13,
              child: Text(
                (current?.name.trim().isNotEmpty ?? false)
                    ? current!.name.trim()[0].toUpperCase()
                    : '?',
                style: const TextStyle(fontSize: 11),
              ),
            );
      profileWidget = profiles.length > 1
          ? PopupMenuButton<String>(
              key: const ValueKey<String>('profile-switcher'),
              tooltip: tr('shell.rail.switch_profile'),
              onSelected: (String id) {
                if (id == '__manage') {
                  ProfilesScreen.open(context);
                } else if (id != current?.id) {
                  scope.onSwitchProfile?.call(id);
                }
              },
              itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
                for (final Profile profile in profiles)
                  PopupMenuItem<String>(
                    value: profile.id,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          profile.id == current?.id
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Flexible(child: Text(profile.name)),
                      ],
                    ),
                  ),
                const PopupMenuDivider(),
                PopupMenuItem<String>(
                  value: '__manage',
                  child: Text(tr('shell.rail.manage_profiles')),
                ),
              ],
              child: label,
            )
          : Tooltip(message: tr('shell.rail.profile'), child: label);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
      child: Column(
        crossAxisAlignment:
            expanded ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
        children: <Widget>[
          if (expanded)
            Row(
              children: <Widget>[
                if (_page != ShellPageId.home) backButton,
                const SizedBox(width: 4),
                mark,
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('screen.app.fic_tracker'),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                toggle,
              ],
            )
          else
            Column(
              children: <Widget>[
                if (_page != ShellPageId.home) backButton,
                mark,
                const SizedBox(height: 2),
                toggle,
              ],
            ),
          if (showProfile) ...<Widget>[
            const SizedBox(height: 2),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: expanded ? 4 : 0),
              child: Align(
                alignment: expanded ? Alignment.centerLeft : Alignment.center,
                child: profileWidget,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _railSearchRow(BuildContext context, bool expanded) {
    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Column(
          children: <Widget>[
            _railHeaderButton(
              context,
              Icons.search,
              tr('shell.rail.search'),
              () => SearchScreen.open(context),
              key: const ValueKey<String>('rail-search-icon'),
            ),
            _railHeaderButton(
              context,
              Icons.bolt,
              tr('screen.app.quick_actions_ctrl'),
              () => CommandPaletteScreen.open(context),
              key: const ValueKey<String>('open-command-palette-wide'),
            ),
          ],
        ),
      );
    }
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Material(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: const ValueKey<String>('rail-search'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => SearchScreen.open(context),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.search,
                          size: 18, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          tr('shell.rail.search'),
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey<String>('open-command-palette-wide'),
            tooltip: tr('screen.app.quick_actions_ctrl'),
            onPressed: () => CommandPaletteScreen.open(context),
            icon: const Icon(Icons.bolt),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _railHeaderLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }

  List<Widget> _railScrollContent(BuildContext context, bool expanded) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> rows = <Widget>[];
    if (!expanded) {
      // Icons only: pinned first, then every page in non-hidden sections.
      final Set<String> seen = <String>{};
      for (final String key in _state.pinned) {
        final ShellPageId? page = ShellPageId.values
            .where((ShellPageId p) => p.key == key)
            .firstOrNull;
        if (page == null || seen.contains(page.key)) {
          continue;
        }
        rows.add(_railPageRow(context, page, expanded: false));
        seen.add(page.key);
      }
      if (_state.pinned.isNotEmpty) {
        rows.add(const Divider(height: 12));
      }
      for (final ShellSection section in <ShellSection>[
        ShellSection.home,
        ShellSection.library,
        ShellSection.shelves,
        ShellSection.browse,
        ShellSection.track,
        ShellSection.tools,
      ]) {
        if (_state.isHidden(section)) {
          continue;
        }
        for (final ShellPageId page in pagesInSection(section)) {
          if (seen.contains(page.key)) {
            continue;
          }
          seen.add(page.key);
          rows.add(_railPageRow(context, page, expanded: false));
        }
      }
      return rows;
    }

    // Pinned rows.
    if (_state.pinned.isNotEmpty) {
      rows.add(_railHeaderLabel(context, tr('shell.rail.pinned')));
      for (int i = 0; i < _state.pinned.length; i++) {
        final String key = _state.pinned[i];
        final ShellPageId? page = ShellPageId.values
            .where((ShellPageId p) => p.key == key)
            .firstOrNull;
        final bool isShelf = key.startsWith('shelf:');
        if (page == null && !isShelf) {
          continue;
        }
        rows.add(_railDestination(
          context: context,
          key: ValueKey<String>('rail-pinned-$key'),
          icon:
              isShelf ? Icons.collections_bookmark_outlined : _pageIcon(page!),
          label: _keyLabel(key),
          selected: page != null && _page == page,
          onTap: () {
            if (isShelf) {
              _select(ShellPageId.shelves);
            } else {
              _select(page!);
            }
          },
          trailing: PopupMenuButton<String>(
            key: ValueKey<String>('rail-pinned-menu-$key'),
            padding: EdgeInsets.zero,
            iconSize: 16,
            tooltip: tr('shell.rail.page_options'),
            icon: const Icon(Icons.more_horiz, size: 16),
            onSelected: (String action) {
              final int at = _state.pinned.indexOf(key);
              if (action == 'up' && at > 0) {
                _update(_state.reorderPinned(at, at - 1));
              } else if (action == 'down' && at < _state.pinned.length - 1) {
                _update(_state.reorderPinned(at, at + 2));
              } else if (action == 'unpin') {
                _update(_state.unpin(key));
              }
            },
            itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                  value: 'up', child: Text(tr('shell.rail.move_up'))),
              PopupMenuItem<String>(
                  value: 'down', child: Text(tr('shell.rail.move_down'))),
              PopupMenuItem<String>(
                  value: 'unpin', child: Text(tr('shell.rail.unpin'))),
            ],
          ),
        ));
      }
    }

    // Recent pages, newest first, without pinned ones.
    final List<String> recent = <String>[
      for (final String key in _state.recent)
        if (!_state.pinned.contains(key) &&
            ShellPageId.values
                .any((ShellPageId p) => p.key == key && p != ShellPageId.home))
          key,
    ].take(5).toList();
    if (recent.isNotEmpty) {
      rows.add(_railHeaderLabel(context, tr('shell.rail.recent')));
      for (final String key in recent) {
        final ShellPageId page =
            ShellPageId.values.firstWhere((ShellPageId p) => p.key == key);
        rows.add(_railDestination(
          context: context,
          key: ValueKey<String>('rail-recent-$key'),
          icon: _pageIcon(page),
          label: _pageLabel(page),
          selected: _page == page,
          onTap: () => _select(page),
        ));
      }
    }

    // Sections.
    for (final ShellSection section in <ShellSection>[
      ShellSection.home,
      ShellSection.library,
      ShellSection.shelves,
      ShellSection.browse,
      ShellSection.track,
      ShellSection.tools,
    ]) {
      if (_state.isHidden(section)) {
        continue;
      }
      final bool collapsed = _state.collapsedSections.contains(section);
      final bool isHome = section == ShellSection.home;
      final Widget chevron = Icon(
        collapsed ? Icons.chevron_right : Icons.expand_more,
        size: 18,
      );
      final Widget sectionIcon = Icon(_sectionIcon(section), size: 18);
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 6, 0),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Semantics(
                key: ValueKey<String>('rail-section-${section.key}'),
                button: true,
                selected: isHome && _page == ShellPageId.home,
                label: _sectionLabel(section),
                excludeSemantics: true,
                onTap: isHome
                    ? () => _select(ShellPageId.home)
                    : () => _update(
                        _state.withSectionCollapsed(section, !collapsed)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: isHome
                      ? () => _select(ShellPageId.home)
                      : () => _update(
                          _state.withSectionCollapsed(section, !collapsed)),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: isHome && _page == ShellPageId.home
                          ? theme.colorScheme.primaryContainer
                          : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: <Widget>[
                        sectionIcon,
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _sectionLabel(section),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (isHome)
                          _badgeFor(ShellPageId.home) > 0
                              ? Badge.count(count: _badgeFor(ShellPageId.home))
                              : const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (!isHome)
              PopupMenuButton<String>(
                key: ValueKey<String>('rail-section-menu-${section.key}'),
                padding: EdgeInsets.zero,
                iconSize: 16,
                tooltip: tr('shell.rail.section_options'),
                icon: const Icon(Icons.more_horiz, size: 16),
                onSelected: (String action) async {
                  if (action == 'toggle') {
                    _update(_state.withSectionCollapsed(section, !collapsed));
                  } else if (action == 'hide') {
                    _update(_state.withSectionHidden(section, true));
                  } else if (action == 'rename') {
                    final String? name = await _askText(
                      title: tr('shell.sections.rename'),
                      initial:
                          _state.sectionNames[section] ?? tr(section.labelKey),
                    );
                    if (name != null) {
                      _update(_state.withSectionName(
                          section, name.trim().isEmpty ? null : name));
                    }
                  } else if (action == 'all') {
                    _editSections();
                  }
                },
                itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: isHome ? 'hide' : 'toggle',
                    enabled: !isHome,
                    child: Text(tr(collapsed
                        ? 'shell.rail.expand_section'
                        : 'shell.rail.collapse_section')),
                  ),
                  PopupMenuItem<String>(
                    value: 'rename',
                    child: Text(tr('shell.sections.rename')),
                  ),
                  if (!isHome)
                    PopupMenuItem<String>(
                      value: 'hide',
                      child: Text(tr('shell.rail.hide_section')),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(
                    value: 'all',
                    child: Text(tr('shell.sections.edit')),
                  ),
                ],
              ),
            if (isHome)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: IconButton(
                  key: const ValueKey<String>('rail-home-toggle'),
                  tooltip: tr('shell.rail.collapse_section'),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  icon: chevron,
                  onPressed: () =>
                      _update(_state.withSectionCollapsed(section, !collapsed)),
                ),
              ),
          ],
        ),
      ));
      if (collapsed) {
        continue;
      }
      if (isHome) {
        continue;
      }
      if (section == ShellSection.shelves) {
        for (int i = 0; i < _shelves.length; i++) {
          final Shelf shelf = _shelves[i];
          final int count = _shelfCounts[shelf.id] ?? shelf.count;
          final bool pinned = _state.pinned.contains('shelf:${shelf.id}');
          rows.add(_railDestination(
            context: context,
            key: ValueKey<String>('rail-shelf-${shelf.id}'),
            icon: shelf.isSmart
                ? Icons.auto_awesome_outlined
                : Icons.collections_bookmark_outlined,
            label: shelf.name,
            selected: false,
            onTap: () => _select(ShellPageId.shelves),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('$count', style: theme.textTheme.bodySmall),
                PopupMenuButton<String>(
                  key: ValueKey<String>('rail-shelf-menu-${shelf.id}'),
                  padding: EdgeInsets.zero,
                  iconSize: 16,
                  tooltip: tr('shell.rail.page_options'),
                  icon: const Icon(Icons.more_horiz, size: 16),
                  onSelected: (String action) async {
                    final AppScope shelfScope = AppScope.of(context);
                    if (action == 'up' && i > 0) {
                      await OrgStore(shelfScope.database, shelfScope.workDao)
                          .moveShelf(shelf.id, -1);
                      await _loadShelfData();
                    } else if (action == 'down' && i < _shelves.length - 1) {
                      await OrgStore(shelfScope.database, shelfScope.workDao)
                          .moveShelf(shelf.id, 1);
                      await _loadShelfData();
                    } else if (action == 'pin') {
                      _update(_state.pin('shelf:${shelf.id}'));
                    } else if (action == 'unpin') {
                      _update(_state.unpin('shelf:${shelf.id}'));
                    }
                  },
                  itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: pinned ? 'unpin' : 'pin',
                      child: Text(tr(pinned
                          ? 'shell.rail.unpin_page'
                          : 'shell.rail.pin_page')),
                    ),
                    PopupMenuItem<String>(
                        value: 'up', child: Text(tr('shell.rail.move_up'))),
                    PopupMenuItem<String>(
                        value: 'down', child: Text(tr('shell.rail.move_down'))),
                  ],
                ),
              ],
            ),
          ));
        }
        rows.add(_railDestination(
          context: context,
          key: const ValueKey<String>('rail-shelves-manage'),
          icon: Icons.settings_suggest_outlined,
          label: tr(ShellPageId.shelves.labelKey),
          selected: _page == ShellPageId.shelves,
          onTap: () => _select(ShellPageId.shelves),
          trailing: IconButton(
            key: const ValueKey<String>('rail-shelf-create'),
            tooltip: tr('shell.pages.shelves.create'),
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            icon: const Icon(Icons.add),
            onPressed: _createShelfFromRail,
          ),
        ));
        continue;
      }
      for (final ShellPageId page in pagesInSection(section)) {
        rows.add(_railPageRow(context, page));
      }
    }
    return rows;
  }

  Future<void> _createShelfFromRail() async {
    final String? name = await _askText(
      title: tr('shell.pages.shelves.create'),
    );
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await OrgStore(scope.database, scope.workDao).createShelf(name.trim());
    await _loadShelfData();
  }

  Widget _railFooter(BuildContext context, bool expanded) {
    final bool settingsSelected = _page == ShellPageId.settings;
    final bool helpSelected = _page == ShellPageId.help;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: <Widget>[
              _railDestination(
                context: context,
                key: const ValueKey<String>('rail-page-settings'),
                icon: Icons.settings_outlined,
                label: tr(ShellPageId.settings.labelKey),
                selected: settingsSelected,
                expanded: expanded,
                tip: tr(ShellPageId.settings.labelKey),
                onTap: () => _select(ShellPageId.settings),
                trailing: PopupMenuButton<String>(
                  key: const ValueKey<String>('rail-menu'),
                  padding: EdgeInsets.zero,
                  iconSize: 16,
                  tooltip: tr('shell.rail.more'),
                  icon: const Icon(Icons.more_horiz, size: 16),
                  onSelected: (String action) async {
                    if (action == 'sections') {
                      await _editSections();
                    } else if (action == 'shortcuts') {
                      await _showShortcutEditor();
                    } else if (action == 'tour') {
                      await showShellTour(context);
                    } else if (action == 'profiles') {
                      await ProfilesScreen.open(context);
                    }
                  },
                  itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'sections',
                      child: Text(tr('shell.sections.edit')),
                    ),
                    PopupMenuItem<String>(
                      value: 'shortcuts',
                      child: Text(tr('shell.shortcuts.edit')),
                    ),
                    PopupMenuItem<String>(
                      value: 'tour',
                      child: Text(tr('shell.tour.show')),
                    ),
                    if (AppScope.of(context).profileStore != null)
                      PopupMenuItem<String>(
                        value: 'profiles',
                        child: Text(tr('shell.rail.manage_profiles')),
                      ),
                  ],
                ),
              ),
              _railDestination(
                context: context,
                key: const ValueKey<String>('rail-page-help'),
                icon: Icons.help_outline,
                label: tr(ShellPageId.help.labelKey),
                selected: helpSelected,
                expanded: expanded,
                tip: tr(ShellPageId.help.labelKey),
                onTap: () => _select(ShellPageId.help),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRail(BuildContext context) {
    final bool expanded = _state.railExpanded;
    final double width = expanded ? _state.railWidth : 72;
    final ThemeData theme = Theme.of(context);
    return Container(
      key: const ValueKey<String>('app-rail'),
      width: width,
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment:
            expanded ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
        children: <Widget>[
          _railHeader(context, expanded),
          _railSearchRow(context, expanded),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 4),
            child: SyncButton(
              key: _syncKey,
              compact: !expanded,
              showStatusLine: expanded,
            ),
          ),
          const SizedBox(height: 6),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              key: const ValueKey<String>('rail-scroll'),
              padding: const EdgeInsets.only(bottom: 12),
              children: _railScrollContent(context, expanded),
            ),
          ),
          _railFooter(context, expanded),
        ],
      ),
    );
  }

  Widget _resizeHandle(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        key: const ValueKey<String>('rail-resize-handle'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (DragUpdateDetails details) {
          _update(
            _state.withRail(
              width: _state.railWidth + details.delta.dx,
            ),
            save: false,
          );
        },
        onHorizontalDragEnd: (_) => _update(_state),
        child: const SizedBox(width: 6, height: double.infinity),
      ),
    );
  }

  Widget _buildWide(BuildContext context) {
    final Widget page = _pageWidget(_page);
    return Scaffold(
      body: Row(
        children: <Widget>[
          _buildRail(context),
          _resizeHandle(context),
          const VerticalDivider(width: 1),
          Expanded(
            child: Focus(
              autofocus: true,
              child: page,
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- phone

  PreferredSizeWidget _phoneTopBar(BuildContext context) {
    final String title = _titleFor(context, tr(_page.titleKey));
    return AppBar(
      leading: _page == ShellPageId.home
          ? null
          : IconButton(
              key: const ValueKey<String>('shell-back'),
              tooltip: tr('common.back'),
              onPressed: _goBack,
              icon: const Icon(Icons.arrow_back),
            ),
      title: Text(title, overflow: TextOverflow.ellipsis),
      actions: const <Widget>[
        SyncBarButton(),
        SizedBox(width: 4),
        Padding(
          padding: EdgeInsets.only(right: 4),
          child: _PhonePaletteButton(),
        ),
      ],
    );
  }

  Widget _buildPhone(BuildContext context) {
    final Widget body = IndexedStack(
      index: _page == ShellPageId.home ? 0 : 1,
      children: <Widget>[
        _pageWidget(ShellPageId.home),
        _pageWidget(ShellPageId.libraryAll),
      ],
    );
    return PopScope<Object?>(
      canPop: _page == ShellPageId.home,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) {
          return;
        }
        _select(ShellPageId.home);
      },
      child: Scaffold(
        appBar: _phoneTopBar(context),
        body: body,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _phoneIndex(),
          onDestinationSelected: (int index) {
            switch (index) {
              case 0:
                _select(ShellPageId.home);
              case 1:
                _select(ShellPageId.libraryAll);
              case 2:
                _phoneOpen(ShellPageId.fandoms);
              case 3:
                _phoneOpen(ShellPageId.goals);
              case 4:
                _showMore();
            }
          },
          destinations: <NavigationDestination>[
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home),
              label: tr(ShellPageId.home.labelKey),
            ),
            NavigationDestination(
              icon: _unreadNotices > 0
                  ? Badge.count(
                      count: _unreadNotices,
                      child: const Icon(Icons.local_library_outlined),
                    )
                  : const Icon(Icons.local_library_outlined),
              selectedIcon: const Icon(Icons.local_library),
              label: tr(ShellPageId.libraryAll.labelKey),
            ),
            NavigationDestination(
              icon: const Icon(Icons.tag),
              selectedIcon: const Icon(Icons.tag),
              label: tr(ShellPageId.fandoms.labelKey),
            ),
            NavigationDestination(
              icon: const Icon(Icons.flag_outlined),
              selectedIcon: const Icon(Icons.flag),
              label: tr(ShellPageId.goals.labelKey),
            ),
            NavigationDestination(
              icon: const Icon(Icons.menu),
              selectedIcon: const Icon(Icons.menu),
              label: tr('shell.rail.more'),
            ),
          ],
        ),
      ),
    );
  }

  int _phoneIndex() => _page == ShellPageId.home ? 0 : 1;

  Future<void> _showMore() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        final ThemeData theme = Theme.of(sheetContext);
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.82,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          tr('shell.more.title'),
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        key: const ValueKey<String>('more-close'),
                        tooltip: tr('common.close'),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: SyncButton(showStatusLine: true),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    key: const ValueKey<String>('more-list'),
                    padding: const EdgeInsets.only(bottom: 16),
                    children: <Widget>[
                      for (final ShellSection section in ShellSection.values)
                        if (!_state.isHidden(section)) ...<Widget>[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Text(
                              _sectionLabel(section),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          for (final ShellPageId page
                              in pagesInSection(section))
                            ListTile(
                              key: ValueKey<String>('more-page-${page.key}'),
                              dense: true,
                              leading: _badgeFor(page) > 0
                                  ? Badge.count(
                                      count: _badgeFor(page),
                                      child: Icon(_pageIcon(page)),
                                    )
                                  : Icon(_pageIcon(page)),
                              title: Text(_pageLabel(page)),
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                if (page == ShellPageId.home ||
                                    page == ShellPageId.libraryAll) {
                                  _select(page);
                                } else {
                                  _phoneOpen(page);
                                }
                              },
                            ),
                          if (section == ShellSection.shelves)
                            for (final Shelf shelf in _shelves)
                              ListTile(
                                key: ValueKey<String>('more-shelf-${shelf.id}'),
                                dense: true,
                                leading: Icon(shelf.isSmart
                                    ? Icons.auto_awesome_outlined
                                    : Icons.collections_bookmark_outlined),
                                title: Text(shelf.name),
                                trailing: Text(
                                    '${_shelfCounts[shelf.id] ?? shelf.count}'),
                                onTap: () {
                                  Navigator.of(sheetContext).pop();
                                  _phoneOpen(ShellPageId.shelves);
                                },
                              ),
                        ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= _kRailBreakpoint;
    final Widget shell = CallbackShortcuts(
      bindings: _shortcuts(context),
      child: wide ? _buildWide(context) : _buildPhone(context),
    );
    return shell;
  }
}

class _PhonePaletteButton extends StatelessWidget {
  const _PhonePaletteButton();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const ValueKey<String>('open-command-palette'),
      tooltip: tr('screen.app.quick_actions'),
      onPressed: () => CommandPaletteScreen.open(context),
      icon: const Icon(Icons.bolt),
    );
  }
}

/// Opens a work's own page by id, for shelves or a list that needs it.
Future<void> openWorkById(BuildContext context, int id) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext _) => WorkDetailScreen(workId: id),
    ),
  );
}
