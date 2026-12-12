/// Reading a recommendation list a friend sends me.
///
/// A list can be a Fic Tracker share file, a Markdown list, an HTML page or a
/// plain list of AO3 links. Only the AO3 address and a title are read. A note,
/// a rating or a review in the file is never read, kept or imported: those are
/// the friend's own words.
library;

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../ao3/ao3_urls.dart';
import '../db/dao/work_dao.dart';
import '../models/work.dart';
import 'share_file.dart';

/// The kind of file a shelf list came from.
enum ShelfSource {
  appShareFile('a Fic Tracker share file'),
  markdown('a Markdown list'),
  html('an HTML page'),
  plainList('a plain list');

  const ShelfSource(this.label);

  final String label;
}

/// One fic in a friend's list.
class ShelfEntry {
  const ShelfEntry({
    required this.ao3Id,
    required this.title,
    this.author = '',
  });

  /// The fic's id on AO3, for example "1234567".
  final String ao3Id;

  /// The title in the file, or "Fic <id>" when the file gave none.
  final String title;

  /// The author line in the file, when the file had one.
  final String author;

  /// The AO3 address of the fic.
  String get url => 'https://archiveofourown.org/works/$ao3Id';
}

/// A parsed shelf list: the fics, and what the app could not use.
class ShelfList {
  const ShelfList({
    required this.source,
    required this.entries,
    this.skippedLines = 0,
    this.problems = const <String>[],
  });

  final ShelfSource source;

  /// The fics, in file order, one row per AO3 id.
  final List<ShelfEntry> entries;

  /// Links or lines that are not AO3 fics.
  final int skippedLines;

  /// Plain reasons for a file that could not be read.
  final List<String> problems;

  bool get isEmpty => entries.isEmpty;

  static final RegExp _idPattern = RegExp(r'^\d+$');

  /// A Markdown link, or an address on its own.
  static final RegExp _linkPattern = RegExp(
    r'\[([^\]]*)\]\(([^)\s]+)\)|(https?://[^\s<>)\]]+)',
    caseSensitive: false,
  );

  /// Reads a list from text. A file that the app cannot read gives an empty
  /// list and one plain reason in [problems].
  static ShelfList fromText(String text, {String fileName = ''}) {
    final String body = text.trim();
    if (body.isEmpty) {
      return const ShelfList(
        source: ShelfSource.plainList,
        entries: <ShelfEntry>[],
        problems: <String>['The file is empty.'],
      );
    }
    if (body.startsWith('{')) {
      return _fromShareFile(body);
    }
    if (body.toLowerCase().contains('<a ') ||
        body.toLowerCase().contains('<html')) {
      return _fromHtml(body);
    }
    return _fromLinks(body, _looksLikeMarkdown(body, fileName));
  }

  static bool _looksLikeMarkdown(String text, String fileName) {
    final String lower = fileName.toLowerCase();
    if (lower.endsWith('.md') || lower.endsWith('.markdown')) {
      return true;
    }
    return RegExp(r'\[[^\]]*\]\([^)]*\)').hasMatch(text);
  }

  static ShelfList _fromShareFile(String body) {
    try {
      final ShareFile file = decodeShareFile(body);
      final List<ShelfEntry> entries = <ShelfEntry>[];
      final Set<String> seen = <String>{};
      int skipped = file.skippedBadEntries;
      for (final ShareEntry entry in file.entries) {
        final String? id = _idOf(entry.ao3Id, entry.url);
        if (id == null) {
          skipped++;
          continue;
        }
        if (!seen.add(id)) {
          continue;
        }
        final String title = (entry.title ?? '').trim();
        entries.add(ShelfEntry(
          ao3Id: id,
          title: title.isEmpty ? 'Fic $id' : title,
          author: (entry.author ?? '').trim(),
        ));
      }
      return ShelfList(
        source: ShelfSource.appShareFile,
        entries: entries,
        skippedLines: skipped,
        problems: entries.isEmpty
            ? <String>['This share file has no fic with an AO3 address.']
            : const <String>[],
      );
    } on ShareFileException catch (error) {
      return ShelfList(
        source: ShelfSource.appShareFile,
        entries: const <ShelfEntry>[],
        problems: <String>[error.message],
      );
    }
  }

  static ShelfList _fromHtml(String body) {
    final List<ShelfEntry> entries = <ShelfEntry>[];
    final Set<String> seen = <String>{};
    int skipped = 0;
    try {
      final dom.Document document = html_parser.parse(body);
      for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
        final String href = anchor.attributes['href'] ?? '';
        // A page has many links that are not fics. Only AO3 links are counted
        // as skipped; the rest are page furniture.
        final bool isAo3 = Ao3Urls.isAo3Url(href);
        final String? id = _idOf(null, href);
        if (id == null) {
          if (isAo3) {
            skipped++;
          }
          continue;
        }
        if (!seen.add(id)) {
          continue;
        }
        final String title = anchor.text.trim();
        entries.add(ShelfEntry(
          ao3Id: id,
          title: title.isEmpty ? 'Fic $id' : title,
        ));
      }
    } on Object catch (error) {
      return ShelfList(
        source: ShelfSource.html,
        entries: const <ShelfEntry>[],
        problems: <String>['The HTML page could not be read: $error'],
      );
    }
    return ShelfList(
      source: ShelfSource.html,
      entries: entries,
      skippedLines: skipped,
      problems: entries.isEmpty
          ? const <String>['No AO3 fic link was found in the page.']
          : const <String>[],
    );
  }

  static ShelfList _fromLinks(String body, bool markdown) {
    final List<ShelfEntry> entries = <ShelfEntry>[];
    final Set<String> seen = <String>{};
    int skipped = 0;
    for (final RegExpMatch match in _linkPattern.allMatches(body)) {
      final bool isMarkdown = match.group(2) != null;
      final String link = isMarkdown ? match.group(2)! : match.group(3)!;
      final String label = isMarkdown ? (match.group(1) ?? '').trim() : '';
      final String? id = _idOf(null, link);
      if (id == null) {
        skipped++;
        continue;
      }
      if (!seen.add(id)) {
        continue;
      }
      entries.add(ShelfEntry(
        ao3Id: id,
        title: label.isEmpty ? 'Fic $id' : label,
      ));
    }
    return ShelfList(
      source: markdown ? ShelfSource.markdown : ShelfSource.plainList,
      entries: entries,
      skippedLines: skipped,
      problems: entries.isEmpty
          ? const <String>['No AO3 fic link was found in the file.']
          : const <String>[],
    );
  }

  /// The AO3 id in a link or an id field. Null when there is none.
  static String? _idOf(String? ao3Id, String? url) {
    final String id = (ao3Id ?? '').trim();
    if (_idPattern.hasMatch(id)) {
      return id;
    }
    final String link = (url ?? '').trim();
    if (link.isEmpty) {
      return null;
    }
    final String? fromLink = Ao3Urls.workIdFromUrl(link);
    if (fromLink != null && _idPattern.hasMatch(fromLink)) {
      return fromLink;
    }
    return null;
  }
}

/// What the preview of a shelf list says.
class ShelfPreview {
  const ShelfPreview({
    required this.newOnes,
    required this.alreadyHave,
    this.gone = const <ShelfEntry>[],
    this.notAo3 = 0,
  });

  /// The fics I do not have yet. Only these are added.
  final List<ShelfEntry> newOnes;

  /// The fics already in my library, left alone.
  final List<ShelfEntry> alreadyHave;

  /// The fics in my library that AO3 no longer shows. Left alone.
  final List<ShelfEntry> gone;

  /// Links in the file that are not AO3 fics.
  final int notAo3;

  int get total => newOnes.length + alreadyHave.length + gone.length;
}

/// Splits a list into what I have and what I do not. Nothing is written.
Future<ShelfPreview> previewShelf(ShelfList list, WorkDao works) {
  return previewEntries(list, works.findByAo3Id);
}

/// The same preview, with any finder. Tests use a made-up finder.
Future<ShelfPreview> previewEntries(
  ShelfList list,
  Future<Work?> Function(String ao3Id) find,
) async {
  final List<ShelfEntry> newOnes = <ShelfEntry>[];
  final List<ShelfEntry> alreadyHave = <ShelfEntry>[];
  final List<ShelfEntry> gone = <ShelfEntry>[];
  for (final ShelfEntry entry in list.entries) {
    final Work? mine = await find(entry.ao3Id);
    if (mine == null) {
      newOnes.add(entry);
    } else if (mine.isDeletedOnAo3) {
      gone.add(entry);
    } else {
      alreadyHave.add(entry);
    }
  }
  return ShelfPreview(
    newOnes: newOnes,
    alreadyHave: alreadyHave,
    gone: gone,
    notAo3: list.skippedLines,
  );
}
