/// Actions for a tag: open the library filtered by it, save a smart shelf, hide
/// it, or find other tags to add.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/db/app_database.dart';
import '../../core/models/work_query.dart';
import '../../core/org/org_store.dart';
import '../library/library_screen.dart';
import '../../core/i18n/strings.dart';

/// Opens the library filtered to one tag. Back returns to the screen that
/// called it, because the library is pushed on top.
Future<void> openLibraryForTag(
  BuildContext context,
  String tag, {
  bool exclude = false,
  bool bookmark = false,
}) {
  final WorkQuery query = bookmark
      ? WorkQuery(
          bookmarkTags: exclude ? const <String>{} : <String>{tag},
          excludedBookmarkTags: exclude ? <String>{tag} : const <String>{},
        )
      : WorkQuery(
          allTags: exclude ? const <String>{} : <String>{tag},
          excludedTags: exclude ? <String>{tag} : const <String>{},
        );
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (BuildContext _) => Scaffold(
        body: SafeArea(
          child: LibraryScreen(initialQuery: query),
        ),
      ),
    ),
  );
}

/// A tag name with how many works have it.
class TagSuggestion {
  const TagSuggestion(this.name, this.count, {this.kind = 'tag'});

  final String name;
  final int count;

  /// The tag's kind in the database, for example "bookmark".
  final String kind;

  bool get isBookmark => kind == 'bookmark';
}

/// Every tag name in the library, with the number of works that have it, most
/// used first. Read only.
Future<List<TagSuggestion>> tagSuggestions(AppDatabase database,
    {int limit = 200}) async {
  // One tag row is shared by every work that has it, so the count comes from
  // the links between works and tags, not from the tags table.
  final List<Map<String, Object?>> rows = await database.db.rawQuery(
    'SELECT t.name AS name, t.kind AS kind, COUNT(DISTINCT wt.work_id) AS n '
    'FROM tags t LEFT JOIN work_tags wt ON wt.tag_id = t.id '
    'GROUP BY t.name COLLATE NOCASE, t.kind '
    'ORDER BY n DESC, t.name COLLATE NOCASE LIMIT ?',
    <Object?>[limit],
  );
  return <TagSuggestion>[
    for (final Map<String, Object?> row in rows)
      TagSuggestion(
        row['name']! as String,
        (row['n'] as num).toInt(),
        kind: (row['kind'] as String?) ?? 'tag',
      ),
  ];
}

/// Saves a smart shelf that shows every work with [tag].
Future<String?> saveSmartShelfForTag(
  BuildContext context,
  String tag, {
  bool bookmark = false,
}) async {
  final AppScope scope = AppScope.of(context);
  final String? name = await _askName(
      context, tr('screen.tags.tag.actions.name_the_shelf'), tag);
  if (name == null || name.trim().isEmpty) {
    return null;
  }
  final OrgStore org = OrgStore(scope.database, scope.workDao);
  await org.createShelf(
    name.trim(),
    rules: ShelfRules(tag: tag, bookmarkTag: bookmark),
  );
  scope.libraryRevision.value++;
  return name.trim();
}

/// Hides a tag. It only hides works; nothing is deleted.
Future<void> hideTag(
  BuildContext context,
  String tag, {
  bool bookmark = false,
}) async {
  final AppScope scope = AppScope.of(context);
  final OrgStore org = OrgStore(scope.database, scope.workDao);
  await org.block(bookmark ? 'bookmark_tag' : 'tag', tag);
  scope.libraryRevision.value++;
}

/// The long-press and right-click menu for a tag.
Future<void> showTagMenu(
  BuildContext context,
  String tag, {
  bool onWorkPage = false,
  bool bookmark = false,
}) async {
  final ThemeData theme = Theme.of(context);
  final RenderBox box = context.findRenderObject()! as RenderBox;
  final Offset at = box.localToGlobal(Offset.zero);
  final String? choice = await showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
    items: <PopupMenuEntry<String>>[
      PopupMenuItem<String>(
        value: 'filter',
        child: Text(
            tr('screen.tags.tag.actions.show_fics_tagged_value1',
                <String, String>{'value1': tag}),
            style: theme.textTheme.bodyMedium),
      ),
      PopupMenuItem<String>(
        value: 'shelf',
        child: Text(tr('screen.tags.tag.actions.save_as_smart_shelf')),
      ),
      PopupMenuItem<String>(
        value: 'hide',
        child: Text(tr('screen.tags.tag.actions.hide_this_tag')),
      ),
    ],
  );
  if (!context.mounted || choice == null) {
    return;
  }
  switch (choice) {
    case 'filter':
      await openLibraryForTag(context, tag, bookmark: bookmark);
    case 'shelf':
      final String? name =
          await saveSmartShelfForTag(context, tag, bookmark: bookmark);
      if (context.mounted && name != null) {
        _say(
            context,
            tr('screen.tags.tag.actions.smart_shelf_value1_saved',
                <String, String>{'value1': name}));
      }
    case 'hide':
      await hideTag(context, tag, bookmark: bookmark);
      if (context.mounted) {
        _say(
            context,
            tr('screen.tags.tag.actions.value1_is_hidden_fics_with_it',
                <String, String>{'value1': tag}));
      }
  }
}

Future<String?> askText(BuildContext context, String title, String start) =>
    _askName(context, title, start);

Future<String?> _askName(BuildContext context, String title, String start) {
  final TextEditingController field = TextEditingController(text: start);
  return showDialog<String>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: field,
        autofocus: true,
        decoration: InputDecoration(labelText: tr('screen.bulk.bulk.bar.name')),
        onSubmitted: (String value) => Navigator.of(context).pop(value),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(field.text),
          child: Text(tr('common.save')),
        ),
      ],
    ),
  );
}

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(text)),
  );
}
