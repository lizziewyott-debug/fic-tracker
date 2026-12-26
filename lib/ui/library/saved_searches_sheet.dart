/// The sheet of saved searches: read one back, or delete one.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../theme/palettes.dart';
import 'saved_search_store.dart';
import '../../core/i18n/strings.dart';

/// Shows my saved searches. Returns the one I tap, or null.
Future<SavedSearch?> showSavedSearches(
  BuildContext context, {
  required SavedSearchStore store,
}) {
  return showModalBottomSheet<SavedSearch>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext context) => _SavedSearchesSheet(store: store),
  );
}

class _SavedSearchesSheet extends StatefulWidget {
  const _SavedSearchesSheet({required this.store});

  final SavedSearchStore store;

  @override
  State<_SavedSearchesSheet> createState() => _SavedSearchesSheetState();
}

class _SavedSearchesSheetState extends State<_SavedSearchesSheet> {
  List<SavedSearch>? _searches;
  String? _error;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final List<SavedSearch> list = await widget.store.all();
      if (!mounted) {
        return;
      }
      setState(() => _searches = list);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = tr(
          'screen.library.saved.searches.sheet.your_saved_searches_could_not_be',
          <String, String>{'value1': describeProblem(error).message}));
    }
  }

  Future<void> _delete(SavedSearch search) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.library.saved.searches.sheet.delete_value1',
            <String, String>{'value1': search.name})),
        content: Text(
          tr('screen.library.saved.searches.sheet.this_removes_only_the_saved_search'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.library.saved.searches.sheet.delete_it')),
          ),
        ],
      ),
    );
    if (yes != true) {
      return;
    }
    await widget.store.delete(search.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _searches = <SavedSearch>[
        for (final SavedSearch item in _searches ?? const <SavedSearch>[])
          if (item.id != search.id) item,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final List<SavedSearch>? searches = _searches;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        tr('screen.library.library.screen.saved_searches'),
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('common.close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (searches == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child:
                      Text(_error!, style: TextStyle(color: palette.mutedText)),
                ),
              )
            else if (searches!.isEmpty)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  child: Text(
                    tr('screen.library.saved.searches.sheet.you_have_no_saved_searches_yet'),
                    style: TextStyle(color: palette.mutedText, height: 1.45),
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  key: const ValueKey<String>('saved-search-list'),
                  shrinkWrap: true,
                  itemCount: searches.length,
                  itemBuilder: (BuildContext context, int index) {
                    final SavedSearch search = searches[index];
                    return ListTile(
                      key: ValueKey<String>('saved-search-${search.id}'),
                      leading: const Icon(Icons.bookmark_outline),
                      title: Text(search.name),
                      subtitle: Text(
                        search.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        key: ValueKey<String>(
                            'saved-search-delete-${search.id}'),
                        tooltip: tr(
                            'screen.library.saved.searches.sheet.delete_this_saved_search'),
                        onPressed: () => _delete(search),
                        icon: const Icon(Icons.delete_outline),
                      ),
                      onTap: () => Navigator.of(context).pop(search),
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
