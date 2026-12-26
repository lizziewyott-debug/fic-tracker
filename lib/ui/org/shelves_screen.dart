/// Shelves: my shelves and smart shelves, in my order.
///
/// I can reorder them, create a plain shelf, or open the full shelves screen
/// for smart shelves and their fics. No fic is changed or deleted here.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work.dart';
import '../../core/org/org_store.dart';
import '../../core/tags/tag_group_store.dart';
import '../share/shelf_share_screen.dart';
import 'organize_screen.dart';

class ShelvesScreen extends StatefulWidget {
  const ShelvesScreen({super.key});

  @override
  State<ShelvesScreen> createState() => _ShelvesScreenState();
}

class _ShelvesScreenState extends State<ShelvesScreen> {
  bool _loading = true;
  String? _problem;
  List<Shelf> _shelves = const <Shelf>[];
  List<Work> _active = const <Work>[];
  Map<String, List<String>> _groups = const <String, List<String>>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final OrgStore store = OrgStore(scope.database, scope.workDao);
      final List<Shelf> shelves = await store.shelves();
      final List<Work> all = await scope.workDao.all();
      final List<Work> active = <Work>[
        for (final Work work in all)
          if (!work.isHidden && !work.isDeletedOnAo3) work,
      ];
      Map<String, List<String>> groups = const <String, List<String>>{};
      if (shelves
          .any((Shelf shelf) => shelf.rules?.allGroups.isNotEmpty ?? false)) {
        try {
          groups = await TagGroupStore.fromAppDatabase(scope.database).map();
        } on Object {
          groups = const <String, List<String>>{};
        }
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _shelves = shelves;
        _active = active;
        _groups = groups;
        _loading = false;
        _problem = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _problem = describeProblem(error).message;
      });
    }
  }

  int _countFor(Shelf shelf) {
    final ShelfRules? rules = shelf.rules;
    if (rules == null) {
      return shelf.count;
    }
    return _active
        .where((Work work) => rules.matches(work, tagGroups: _groups))
        .length;
  }

  Future<void> _create() async {
    final TextEditingController controller = TextEditingController();
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('shelves.screen.create.title')),
        content: TextField(
          key: const ValueKey<String>('shelf-name-field'),
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: tr('shelves.screen.create.hint'),
          ),
          onSubmitted: (String value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('shelf-create-save'),
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || name == null || name.trim().isEmpty) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await OrgStore(scope.database, scope.workDao).createShelf(name.trim());
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('shelves.screen.created'))),
      );
    }
  }

  Future<void> _move(Shelf shelf, int delta) async {
    final AppScope scope = AppScope.of(context);
    await OrgStore(scope.database, scope.workDao).moveShelf(shelf.id, delta);
    await _load();
  }

  Future<void> _openOrganize() async {
    await OrganizeScreen.open(context);
    if (mounted) {
      await _load();
    }
  }

  Future<void> _share(Shelf shelf) async {
    await ShelfShareScreen.open(context, shelf);
    if (mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('shelves.screen.title')),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('shelves-manage'),
            tooltip: tr('shelves.screen.manage'),
            onPressed: _openOrganize,
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey<String>('shelves-create'),
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: Text(tr('shelves.screen.create')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _problem != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                            tr('shelves.screen.problem',
                                <String, String>{'value1': _problem!}),
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(tr('common.tryAgain')),
                        ),
                      ],
                    ),
                  ),
                )
              : _shelves.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          tr('shelves.screen.empty'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 88),
                      itemCount: _shelves.length,
                      itemBuilder: (BuildContext context, int index) {
                        final Shelf shelf = _shelves[index];
                        final bool smart = shelf.rules != null;
                        return ListTile(
                          key: ValueKey<String>('shelf-row-${shelf.id}'),
                          leading: Icon(smart
                              ? Icons.auto_awesome_outlined
                              : Icons.collections_bookmark_outlined),
                          title: Row(
                            children: <Widget>[
                              Expanded(child: Text(shelf.name)),
                              if (smart)
                                Chip(
                                  label: Text(tr('shelves.screen.smart')),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                          subtitle:
                              Text(tr('shelves.screen.count', <String, String>{
                            'value1': '${_countFor(shelf)}',
                          })),
                          onTap: _openOrganize,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                key:
                                    ValueKey<String>('shelf-share-${shelf.id}'),
                                tooltip: tr('shelves.screen.share'),
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                    minWidth: 36, minHeight: 36),
                                padding: EdgeInsets.zero,
                                onPressed: () => _share(shelf),
                                icon: const Icon(Icons.share_outlined),
                              ),
                              IconButton(
                                key: ValueKey<String>('shelf-up-${shelf.id}'),
                                tooltip: tr('shelves.screen.move_up'),
                                onPressed:
                                    index == 0 ? null : () => _move(shelf, -1),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                key: ValueKey<String>('shelf-down-${shelf.id}'),
                                tooltip: tr('shelves.screen.move_down'),
                                onPressed: index == _shelves.length - 1
                                    ? null
                                    : () => _move(shelf, 1),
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
