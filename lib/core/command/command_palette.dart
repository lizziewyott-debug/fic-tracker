/// The quick actions behind Ctrl+K (Windows) and the search button (Android).
///
/// The palette lists what I can do and what is in my library, filtered as I
/// type with a forgiving match: "mr" finds "Mark as read". It also remembers
/// the actions I used last, so the same four or five are one key away.
///
/// Nothing here changes a fic by itself. An action that would change fics opens
/// a picker first, so I see the list, and every change offers Undo.
library;

import '../db/app_database.dart';
import '../db/dao/work_dao.dart';
import '../db/dao/settings_dao.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../org/org_store.dart';
import '../tags/tag_group_store.dart';

/// What an item in the palette is.
enum CommandKind { action, fic, shelf, tagPage, tagGroup }

/// One row in the palette.
class CommandItem {
  const CommandItem({
    required this.id,
    required this.label,
    this.hint = '',
    this.kind = CommandKind.action,
    this.workId,
  });

  /// Stable name, used for the recent list and for tests.
  final String id;
  final String label;

  /// A short line under the label: what the action does.
  final String hint;

  final CommandKind kind;

  /// The fic to open, for [CommandKind.fic].
  final int? workId;
}

/// One action the palette can run.
class CommandAction {
  const CommandAction({
    required this.id,
    required this.label,
    required this.hint,
    this.needsFics = false,
  });

  final String id;
  final String label;
  final String hint;

  /// True when the action asks for one or more fics first.
  final bool needsFics;

  CommandItem get item =>
      CommandItem(id: id, label: label, hint: hint, kind: CommandKind.action);
}

/// The actions always on offer.
const List<CommandAction> kCommandActions = <CommandAction>[
  CommandAction(
    id: 'open-library',
    label: 'Go to my library',
    hint: 'The list of every fic',
  ),
  CommandAction(
    id: 'open-search',
    label: 'Search everything',
    hint: 'Titles, tags, notes, quotes and saved text',
  ),
  CommandAction(
    id: 'open-dashboard',
    label: 'Go to the Dashboard',
    hint: 'This year, Up next and figures',
  ),
  CommandAction(
    id: 'open-settings',
    label: 'Open settings',
    hint: 'Files, AO3, themes, help',
  ),
  CommandAction(
    id: 'open-shelves',
    label: 'Go to my shelves',
    hint: 'Plain shelves and smart shelves',
  ),
  CommandAction(
    id: 'open-up-next',
    label: 'Go to Up next',
    hint: 'The short queue on the Dashboard',
  ),
  CommandAction(
    id: 'open-tag-groups',
    label: 'My tag groups',
    hint: 'Umbrella names such as Angst',
  ),
  CommandAction(
    id: 'open-removed',
    label: 'Fics AO3 removed',
    hint: 'The fics AO3 no longer shows, kept with your notes',
  ),
  CommandAction(
    id: 'add-up-next',
    label: 'Add fics to Up next',
    hint: 'Pick one or more fics, then add them',
    needsFics: true,
  ),
  CommandAction(
    id: 'mark-read',
    label: 'Mark fics as read',
    hint: 'Pick one or more fics, then change the status',
    needsFics: true,
  ),
  CommandAction(
    id: 'mark-favourite',
    label: 'Mark fics as favourite',
    hint: 'Pick one or more fics, then add the star',
    needsFics: true,
  ),
  CommandAction(
    id: 'open-fic',
    label: 'Open a fic',
    hint: 'Pick a fic and read its page',
    needsFics: true,
  ),
];

/// The actions I used last, newest first, without repeats.
class CommandRecents {
  CommandRecents(this._app);

  final AppDatabase _app;

  static const String key = 'command.recents';
  static const int keep = 6;

  Future<List<String>> read() async {
    final String? raw = await SettingsDao.fromAppDatabase(_app).read(key);
    if (raw == null || raw.trim().isEmpty) {
      return const <String>[];
    }
    final List<String> result = <String>[
      for (final String part in raw.split('\n'))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    return result.take(keep).toList();
  }

  /// Puts [id] at the top. The list stays short and has no repeats.
  Future<List<String>> remember(String id) async {
    final List<String> old = await read();
    final List<String> next = <String>[
      id,
      for (final String item in old)
        if (item != id) item,
    ].take(keep).toList();
    await SettingsDao.fromAppDatabase(_app).write(key, next.join('\n'));
    return next;
  }

  Future<void> clear() => SettingsDao.fromAppDatabase(_app).remove(key);
}

/// Everything the palette can find without typing.
class CommandCatalog {
  const CommandCatalog({
    required this.recentIds,
    required this.actions,
    required this.fics,
    required this.shelves,
    required this.pages,
    required this.groups,
  });

  final List<String> recentIds;
  final List<CommandItem> actions;
  final List<CommandItem> fics;
  final List<CommandItem> shelves;
  final List<CommandItem> pages;
  final List<CommandItem> groups;

  /// Reads the library once, so typing never waits on a database read.
  static Future<CommandCatalog> of(AppDatabase app, List<Work> works) async {
    final List<String> recents = await CommandRecents(app).read();
    final List<CommandItem> fics = <CommandItem>[
      for (final Work work in works)
        if (work.id != null)
          CommandItem(
            id: 'fic-${work.id}',
            label: work.title,
            hint: work.authorLine,
            kind: CommandKind.fic,
            workId: work.id,
          ),
    ]..sort((CommandItem a, CommandItem b) =>
        a.label.toLowerCase().compareTo(b.label.toLowerCase()));

    final List<Shelf> shelves =
        await OrgStore(app, WorkDao.fromAppDatabase(app)).shelves();

    final Map<String, int> fandomCounts = <String, int>{};
    final Map<String, int> shipCounts = <String, int>{};
    for (final Work work in works) {
      for (final Tag tag in work.fandoms) {
        fandomCounts[tag.name] = (fandomCounts[tag.name] ?? 0) + 1;
      }
      for (final Tag tag in work.relationships) {
        shipCounts[tag.name] = (shipCounts[tag.name] ?? 0) + 1;
      }
    }

    final List<TagGroup> groups =
        await TagGroupStore.fromAppDatabase(app).all();

    return CommandCatalog(
      recentIds: recents,
      actions: <CommandItem>[
        for (final CommandAction action in kCommandActions) action.item,
      ],
      fics: fics,
      shelves: <CommandItem>[
        for (final Shelf shelf in shelves)
          CommandItem(
            id: 'shelf-${shelf.id}',
            label: shelf.name,
            hint: shelf.isSmart
                ? 'Smart shelf · ${shelf.count} fics'
                : 'Shelf · ${shelf.count} fics',
            kind: CommandKind.shelf,
          ),
      ],
      pages: <CommandItem>[
        for (final MapEntry<String, int> entry in fandomCounts.entries)
          CommandItem(
            id: 'fandom-${entry.key}',
            label: entry.key,
            hint: 'Fandom page · ${entry.value} fics',
            kind: CommandKind.tagPage,
          ),
        for (final MapEntry<String, int> entry in shipCounts.entries)
          CommandItem(
            id: 'ship-${entry.key}',
            label: entry.key,
            hint: 'Ship page · ${entry.value} fics',
            kind: CommandKind.tagPage,
          ),
      ],
      groups: <CommandItem>[
        for (final TagGroup group in groups)
          CommandItem(
            id: 'group-${group.id}',
            label: group.name,
            hint: 'My tag group · ${group.tags.length} tags',
            kind: CommandKind.tagGroup,
          ),
      ],
    );
  }

  /// The rows to show when nothing is typed: my recent actions, then the
  /// first actions.
  List<CommandItem> get idle {
    final List<CommandItem> recent = <CommandItem>[];
    for (final String id in recentIds) {
      for (final CommandItem item in actions) {
        if (item.id == id) {
          recent.add(item);
          break;
        }
      }
    }
    final List<CommandItem> rest = <CommandItem>[
      for (final CommandItem item in actions)
        if (!recentIds.contains(item.id)) item,
    ];
    return <CommandItem>[...recent, ...rest];
  }

  /// Every row that matches [query], best match first.
  ///
  /// Actions come before fics, then shelves and pages. A fic that matches only
  /// by its author still shows, because I may remember the writer, not the
  /// title.
  List<CommandItem> search(String query, {int limit = 40}) {
    final String needle = query.trim();
    if (needle.isEmpty) {
      return idle;
    }
    final List<_Scored> found = <_Scored>[];
    void offer(CommandItem item, int kindRank) {
      final int score = commandScore('${item.label} ${item.hint}', needle);
      if (score > 0) {
        found.add(_Scored(item, score, kindRank));
      }
    }

    for (final CommandItem item in actions) {
      offer(item, 0);
    }
    for (final CommandItem item in fics) {
      offer(item, 1);
    }
    for (final CommandItem item in shelves) {
      offer(item, 2);
    }
    for (final CommandItem item in groups) {
      offer(item, 2);
    }
    for (final CommandItem item in pages) {
      offer(item, 3);
    }
    found.sort((_Scored a, _Scored b) {
      final int byScore = b.score.compareTo(a.score);
      if (byScore != 0) {
        return byScore;
      }
      final int byKind = a.kindRank.compareTo(b.kindRank);
      if (byKind != 0) {
        return byKind;
      }
      return a.item.label.toLowerCase().compareTo(b.item.label.toLowerCase());
    });
    return <CommandItem>[
      for (final _Scored scored in found.take(limit)) scored.item,
    ];
  }
}

class _Scored {
  const _Scored(this.item, this.score, this.kindRank);

  final CommandItem item;
  final int score;
  final int kindRank;
}

/// A forgiving match score for the palette.
///
/// 0 means no match. A word that starts the text scores higher than a word
/// inside it, and letters in a row score higher than letters apart, so "mr"
/// finds "Mark as read" before "Remember".
int commandScore(String text, String query) {
  final String haystack = text.toLowerCase();
  final String needle = query.toLowerCase().trim();
  if (needle.isEmpty) {
    return 1;
  }
  final List<String> words = needle.split(RegExp(r'\s+'));
  int total = 0;
  for (final String word in words) {
    final int at = haystack.indexOf(word);
    if (at >= 0) {
      final bool startsWord = at == 0 || haystack[at - 1] == ' ';
      total += startsWord ? 100 : 60;
      continue;
    }
    // Letters in order, even with other letters between them.
    int position = 0;
    int hits = 0;
    for (int i = 0; i < haystack.length && position < word.length; i++) {
      if (haystack[i] == word[position]) {
        hits++;
        position++;
      }
    }
    if (position < word.length) {
      return 0;
    }
    total += 20 + hits;
  }
  // A shorter text that contains the word is a better answer.
  if (haystack.startsWith(needle)) {
    total += 30;
  }
  return total;
}
