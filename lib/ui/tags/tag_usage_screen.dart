/// Tag usage: how often each bookmark tag is used, tags used once, and tags
/// never used. The list can be sorted, and each used tag can open the fics
/// that have it.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';
import '../../core/tags/tag_batch_store.dart';
import '../../core/tags/tag_edit_store.dart';
import '../../core/tags/tag_workshop.dart';
import '../home/home_common.dart';

enum _UsageFilter { all, once, never }

class TagUsageScreen extends StatefulWidget {
  const TagUsageScreen({super.key});

  @override
  State<TagUsageScreen> createState() => _TagUsageScreenState();
}

class _TagUsageScreenState extends State<TagUsageScreen> {
  List<TagUsage> _usage = const <TagUsage>[];
  TagUsageSort _sort = TagUsageSort.countHigh;
  _UsageFilter _filter = _UsageFilter.all;
  bool _loading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final List<Work> works = await scope.workDao.all();
      final List<String> extra = <String>[
        ...await TagPresetStore.fromAppDatabase(scope.database).allTags(),
        ...await TagLocalHistoryStore.fromAppDatabase(scope.database)
            .knownTagNames(),
        ...await _ao3HistoryNames(scope),
      ];
      final List<TagUsage> usage = collectTagUsage(works, extraNames: extra);
      if (!mounted) {
        return;
      }
      setState(() {
        _usage = usage;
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

  Future<List<String>> _ao3HistoryNames(AppScope scope) async {
    try {
      final List<TagHistoryEntry> history =
          await TagEditStore.fromAppDatabase(scope.database)
              .history(limit: 200);
      return <String>[
        for (final TagHistoryEntry entry in history) ...entry.before,
        for (final TagHistoryEntry entry in history) ...entry.after,
      ];
    } on Object {
      return const <String>[];
    }
  }

  List<TagUsage> get _shown {
    final List<TagUsage> filtered = _usage.where((TagUsage tag) {
      switch (_filter) {
        case _UsageFilter.all:
          return true;
        case _UsageFilter.once:
          return tag.count == 1;
        case _UsageFilter.never:
          return tag.count == 0;
      }
    }).toList();
    return sortTagUsage(filtered, _sort);
  }

  String _sortLabel(TagUsageSort sort) {
    switch (sort) {
      case TagUsageSort.countHigh:
        return tr('tag.usage.sort.count_high');
      case TagUsageSort.countLow:
        return tr('tag.usage.sort.count_low');
      case TagUsageSort.nameAZ:
        return tr('tag.usage.sort.name_az');
      case TagUsageSort.nameZA:
        return tr('tag.usage.sort.name_za');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<TagUsage> shown = _shown;
    return Scaffold(
      appBar: AppBar(title: Text(tr('tag.usage.title'))),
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
                            tr('tag.tools.problem',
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
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        ChoiceChip(
                          key: const ValueKey<String>('tag-usage-filter-all'),
                          label: Text(tr('tag.usage.filter_all')),
                          selected: _filter == _UsageFilter.all,
                          onSelected: (_) =>
                              setState(() => _filter = _UsageFilter.all),
                        ),
                        ChoiceChip(
                          key: const ValueKey<String>(
                              'tag-usage-filter-used-once'),
                          label: Text(tr('tag.usage.filter_used_once')),
                          selected: _filter == _UsageFilter.once,
                          onSelected: (_) =>
                              setState(() => _filter = _UsageFilter.once),
                        ),
                        ChoiceChip(
                          key: const ValueKey<String>(
                              'tag-usage-filter-never-used'),
                          label: Text(tr('tag.usage.filter_never_used')),
                          selected: _filter == _UsageFilter.never,
                          onSelected: (_) =>
                              setState(() => _filter = _UsageFilter.never),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<TagUsageSort>(
                      key: const ValueKey<String>('tag-usage-sort'),
                      initialValue: _sort,
                      decoration: InputDecoration(
                        labelText: tr('tag.usage.sort_label'),
                        border: const OutlineInputBorder(),
                      ),
                      items: <DropdownMenuItem<TagUsageSort>>[
                        for (final TagUsageSort sort in TagUsageSort.values)
                          DropdownMenuItem<TagUsageSort>(
                            value: sort,
                            child: Text(_sortLabel(sort)),
                          ),
                      ],
                      onChanged: (TagUsageSort? value) {
                        if (value != null) {
                          setState(() => _sort = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    if (shown.isEmpty)
                      Text(
                        tr('tag.usage.none'),
                        key: const ValueKey<String>('tag-usage-none'),
                        style: theme.textTheme.bodyMedium,
                      )
                    else
                      for (final TagUsage tag in shown)
                        ListTile(
                          key: ValueKey<String>('tag-usage-row-${tag.name}'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(tag.name),
                          subtitle: Text(tag.count == 0
                              ? tr('tag.usage.never')
                              : tr('tag.usage.count', <String, String>{
                                  'value1': '${tag.count}',
                                  'value2': tag.count == 1 ? '' : 's',
                                })),
                          trailing: TextButton(
                            key: ValueKey<String>('tag-usage-open-${tag.name}'),
                            onPressed: tag.count == 0
                                ? null
                                : () => openHomeLibrary(
                                      context,
                                      WorkQuery(
                                        bookmarkTags: <String>{tag.name},
                                      ),
                                      tag.name,
                                    ),
                            child: Text(tr('tag.usage.open_fics')),
                          ),
                        ),
                  ],
                ),
    );
  }
}
