/// Actions for a tag: open the library filtered by it, save a smart shelf, hide
/// it, or find other tags to add.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/db/app_database.dart';
import '../../core/models/work_query.dart';
import '../../core/org/org_store.dart';
import '../library/library_screen.dart';

/// Opens the library filtered to one tag. Back returns to the screen that
/// called it, because the library is pushed on top.
Future<void> openLibraryForTag(
  BuildContext context,
  String tag, {
  bool exclude = false,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (BuildContext _) => Scaffold(
        body: SafeArea(
          child: LibraryScreen(
            initialQuery: WorkQuery(
              allTags: exclude ? const <String>{} : <String>{tag},
              excludedTags: exclude ? <String>{tag} : const <String>{},
            ),
          ),
        ),
      ),
    ),
  );
}

/// A tag name with how many works have it.
class TagSuggestion {
  const TagSuggestion(this.name, this.count);

  final String name;
  final int count;
}

/// Every tag name in the library, with the number of works that have it, most
/// used first. Read only.
Future<List<TagSuggestion>> tagSuggestions(AppDatabase database,
    {int limit = 200}) async {
  // One tag row is shared by every work that has it, so the count comes from
  // the links between works and tags, not from the tags table.
  final List<Map<String, Object?>> rows = await database.db.rawQuery(
    'SELECT t.name AS name, COUNT(DISTINCT wt.work_id) AS n '
    'FROM tags t LEFT JOIN work_tags wt ON wt.tag_id = t.id '
    'GROUP BY t.name COLLATE NOCASE '
    'ORDER BY n DESC, t.name COLLATE NOCASE LIMIT ?',
    <Object?>[limit],
  );
  return <TagSuggestion>[
    for (final Map<String, Object?> row in rows)
      TagSuggestion(row['name']! as String, (row['n'] as num).toInt()),
  ];
}

/// Saves a smart shelf that shows every work with [tag].
Future<String?> saveSmartShelfForTag(BuildContext context, String tag) async {
  final AppScope scope = AppScope.of(context);
  final String? name = await _askName(context, 'Name the shelf', tag);
  if (name == null || name.trim().isEmpty) {
    return null;
  }
  final OrgStore org = OrgStore(scope.database, scope.workDao);
  await org.createShelf(name.trim(), rules: ShelfRules(tag: tag));
  scope.libraryRevision.value++;
  return name.trim();
}

/// Hides a tag. It only hides works; nothing is deleted.
Future<void> hideTag(BuildContext context, String tag) async {
  final AppScope scope = AppScope.of(context);
  final OrgStore org = OrgStore(scope.database, scope.workDao);
  await org.block('tag', tag);
  scope.libraryRevision.value++;
}

/// The long-press and right-click menu for a tag.
Future<void> showTagMenu(
  BuildContext context,
  String tag, {
  bool onWorkPage = false,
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
        child:
            Text('Show works tagged “$tag”', style: theme.textTheme.bodyMedium),
      ),
      const PopupMenuItem<String>(
        value: 'shelf',
        child: Text('Save as smart shelf'),
      ),
      const PopupMenuItem<String>(
        value: 'hide',
        child: Text('Hide this tag'),
      ),
    ],
  );
  if (!context.mounted || choice == null) {
    return;
  }
  switch (choice) {
    case 'filter':
      await openLibraryForTag(context, tag);
    case 'shelf':
      final String? name = await saveSmartShelfForTag(context, tag);
      if (context.mounted && name != null) {
        _say(context, 'Smart shelf “$name” saved.');
      }
    case 'hide':
      await hideTag(context, tag);
      if (context.mounted) {
        _say(context, '“$tag” is hidden. Works with it stay in your library.');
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
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (String value) => Navigator.of(context).pop(value),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(field.text),
          child: const Text('Save'),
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
