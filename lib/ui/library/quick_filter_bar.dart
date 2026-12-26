/// One-tap filters above the library list: unread, WIP, downloaded,
/// favourites, gone from AO3 and my own saved filters.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/enums.dart';
import '../../core/models/work_query.dart';
import '../tags/tag_actions.dart';
import 'library_controller.dart';
import 'saved_search_store.dart';

class QuickFilterBar extends StatefulWidget {
  const QuickFilterBar({
    super.key,
    required this.controller,
    this.onSearchCleared,
  });

  final LibraryController controller;
  final VoidCallback? onSearchCleared;

  @override
  State<QuickFilterBar> createState() => _QuickFilterBarState();
}

class _QuickFilterBarState extends State<QuickFilterBar> {
  List<SavedSearch> _saved = const <SavedSearch>[];
  SavedSearchStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = SavedSearchStore(AppScope.of(context).database.db);
      _reload();
    }
  }

  Future<void> _reload() async {
    final List<SavedSearch> list = await _store!.all();
    if (!mounted) {
      return;
    }
    setState(() => _saved = list);
  }

  WorkQuery get _query => widget.controller.query;

  Future<void> _set(WorkQuery next) => widget.controller.setQuery(next);

  bool _savedMatches(SavedSearch saved, WorkQuery query) =>
      saved.statuses.length == query.statuses.length &&
      saved.statuses.containsAll(query.statuses) &&
      saved.workStatuses.length == query.workStatuses.length &&
      saved.workStatuses.containsAll(query.workStatuses) &&
      saved.fandoms.length == query.fandoms.length &&
      saved.fandoms.containsAll(query.fandoms) &&
      saved.allTags.length == query.allTags.length &&
      saved.allTags.containsAll(query.allTags) &&
      saved.anyTags.length == query.tags.length &&
      saved.anyTags.containsAll(query.tags) &&
      saved.excludedTags.length == query.excludedTags.length &&
      saved.excludedTags.containsAll(query.excludedTags) &&
      saved.favoritesOnly == query.favoritesOnly &&
      saved.downloadedOnly == query.downloadedOnly &&
      saved.showDeleted == query.showDeleted &&
      saved.deletedOnly == query.deletedOnly;

  Future<void> _applySaved(SavedSearch saved) async {
    widget.onSearchCleared?.call();
    await _set(saved.applyTo(_query));
  }

  Future<void> _saveCurrent() async {
    final String? name = await askText(
      context,
      tr('library.quick_filter.name_saved_filter'),
      '',
    );
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    await _store!.add(name, _query);
    await _reload();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(tr('library.quick_filter.saved_toast',
            <String, String>{'value1': name.trim()})),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final WorkQuery query = _query;
    final bool unread = query.statuses.length == 1 &&
        query.statuses.contains(ReadingStatus.unread);
    final bool wip = query.workStatuses.length == 1 &&
        query.workStatuses.contains(WorkStatus.wip);
    return SizedBox(
      height: 42,
      child: ListView(
        key: const ValueKey<String>('quick-filter-bar'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FilterChip(
              key: const ValueKey<String>('quick-filter-unread'),
              label: Text(tr('library.quick_filter.unread')),
              selected: unread,
              onSelected: (bool _) => _set(query.copyWith(
                statuses: unread
                    ? const <ReadingStatus>{}
                    : <ReadingStatus>{ReadingStatus.unread},
              )),
              visualDensity: VisualDensity.compact,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FilterChip(
              key: const ValueKey<String>('quick-filter-wip'),
              label: Text(tr('library.quick_filter.wip')),
              selected: wip,
              onSelected: (bool _) => _set(query.copyWith(
                workStatuses: <WorkStatus>{
                  ...query.workStatuses,
                }..toggleWip(wip),
              )),
              visualDensity: VisualDensity.compact,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FilterChip(
              key: const ValueKey<String>('quick-filter-downloaded'),
              label: Text(tr('library.quick_filter.downloaded')),
              selected: query.downloadedOnly,
              onSelected: (bool on) => _set(query.copyWith(downloadedOnly: on)),
              visualDensity: VisualDensity.compact,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FilterChip(
              key: const ValueKey<String>('quick-filter-favorites'),
              label: Text(tr('library.quick_filter.favorites')),
              selected: query.favoritesOnly,
              onSelected: (bool on) => _set(query.copyWith(favoritesOnly: on)),
              visualDensity: VisualDensity.compact,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FilterChip(
              key: const ValueKey<String>('quick-filter-gone'),
              label: Text(tr('library.quick_filter.gone')),
              selected: query.deletedOnly,
              onSelected: (bool on) => _set(query.copyWith(deletedOnly: on)),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const VerticalDivider(width: 14, indent: 8, endIndent: 8),
          for (final SavedSearch saved in _saved)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                key: ValueKey<String>('quick-filter-saved-${saved.id}'),
                avatar: const Icon(Icons.bookmark_outline, size: 16),
                label: Text(saved.name),
                selected: _savedMatches(saved, query),
                onSelected: (bool _) => _applySaved(saved),
                visualDensity: VisualDensity.compact,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ActionChip(
              key: const ValueKey<String>('quick-filter-save'),
              avatar: const Icon(Icons.add, size: 16),
              label: Text(tr('library.quick_filter.save_current')),
              onPressed: _saveCurrent,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }
}

extension _WipToggle on Set<WorkStatus> {
  void toggleWip(bool wasSelected) {
    if (wasSelected) {
      remove(WorkStatus.wip);
    } else {
      add(WorkStatus.wip);
    }
  }
}
