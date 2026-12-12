/// The fics AO3 links to a work: its inspirations, sequels, translations and
/// podfics.
///
/// This only reads the HTML of a page the app has already fetched. It never
/// sends anything, and it never changes a work.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// What a related fic is to the work on screen.
enum RelatedKind {
  inspiredBy('Inspired by'),
  sequel('Sequel'),
  prequel('Prequel'),
  translation('Translation'),
  podfic('Podfic'),
  remix('Remix'),
  other('Related');

  const RelatedKind(this.label);

  /// The words on the row.
  final String label;
}

/// One related fic.
class RelatedWork {
  const RelatedWork({
    required this.kind,
    required this.title,
    required this.url,
    this.ao3Id,
    this.author,
  }) : isPodfic = kind == RelatedKind.podfic;

  final RelatedKind kind;
  final String title;

  /// The full AO3 address, ready to copy.
  final String url;

  /// The work id in the address, or null when the link has none.
  final String? ao3Id;

  final String? author;

  /// True for a podfic, so the row can say so.
  final bool isPodfic;

  /// A name when the link has no words.
  String get name => title.trim().isEmpty
      ? (ao3Id == null ? 'A related fic' : 'Fic $ao3Id')
      : title.trim();
}

class ParsedRelated {
  const ParsedRelated({this.items = const <RelatedWork>[]});

  final List<RelatedWork> items;

  bool get isEmpty => items.isEmpty;
}

/// The places AO3 puts related links. Other links on the page (navigation,
/// comments, footers) are left alone, so a comment cannot look like a sequel.
const List<String> _places = <String>[
  '.notes',
  '#related_works',
  '#translations',
  '#parent_works',
];

final RegExp _workLink = RegExp(r'/works/(\d+)');

/// Reads a work page and returns the related fics in AO3's order.
ParsedRelated parseRelatedWorks(String html) {
  final Document doc = html_parser.parse(html);
  final List<RelatedWork> found = <RelatedWork>[];
  final Set<String> seen = <String>{};

  for (final String place in _places) {
    for (final Element box in doc.querySelectorAll(place)) {
      for (final Element link in box.querySelectorAll('a[href]')) {
        final String href = link.attributes['href'] ?? '';
        final RegExpMatch? match = _workLink.firstMatch(href);
        if (match == null) {
          continue;
        }
        final String ao3Id = match.group(1)!;
        final RelatedKind kind = _kindFor(link, box);
        final String key = '${kind.name}|$ao3Id';
        if (!seen.add(key)) {
          continue;
        }
        found.add(RelatedWork(
          kind: kind,
          title: _clean(link.text),
          url: _absolute(href),
          ao3Id: ao3Id,
          author: _authorFor(link, box),
        ));
      }
    }
  }
  return ParsedRelated(items: found);
}

RelatedKind _kindFor(Element link, Element box) {
  final String id = box.id.toLowerCase();
  if (id == 'translations') {
    return RelatedKind.translation;
  }
  if (id == 'related_works') {
    // The list under this heading shows other fics that were inspired by this
    // one, so it is labelled as an inspiration.
    return RelatedKind.inspiredBy;
  }
  final String before = _textBefore(link).toLowerCase();
  if (before.contains('inspired by')) {
    return RelatedKind.inspiredBy;
  }
  if (before.contains('sequel to') || before.contains('has sequel')) {
    return RelatedKind.sequel;
  }
  if (before.contains('prequel')) {
    return RelatedKind.prequel;
  }
  if (before.contains('translation of') || before.contains('translated')) {
    return RelatedKind.translation;
  }
  if (before.contains('podfic of') || before.contains('podfic')) {
    return RelatedKind.podfic;
  }
  if (before.contains('remix of') || before.contains('remix')) {
    return RelatedKind.remix;
  }
  return RelatedKind.other;
}

/// The words just before the link inside its own line, such as "Sequel to".
///
/// It reads only the nearest paragraph or list row, so the words of an earlier
/// line cannot decide the kind of this link.
String _textBefore(Element link) {
  final Element block = _blockFor(link);
  final String all = _clean(block.text);
  final String word = _clean(link.text);
  final int at = word.isEmpty ? -1 : all.indexOf(word);
  if (at <= 0) {
    return '';
  }
  return all.substring(0, at);
}

/// The nearest line that holds the link.
Element _blockFor(Element link) {
  Element? node = link;
  while (node != null) {
    final String tag = node.localName ?? '';
    if (tag == 'p' || tag == 'li' || tag == 'h3' || tag == 'h4') {
      return node;
    }
    final Element? parent = node.parent;
    if (parent == null) {
      return node;
    }
    node = parent;
  }
  return link;
}

/// The author in the same row, when AO3 shows one.
String? _authorFor(Element link, Element box) {
  Element? node = link;
  while (node != null && node != box) {
    final Element? author = node.querySelector('a[rel="author"]');
    final String name = _clean(author?.text ?? '');
    if (name.isNotEmpty) {
      return name;
    }
    final Node? parent = node.parent;
    node = parent is Element ? parent : null;
  }
  return null;
}

String _clean(String? text) =>
    (text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

String _absolute(String href) {
  final Uri? uri = Uri.tryParse(href);
  if (uri == null) {
    return href;
  }
  if (uri.hasScheme) {
    return uri.toString();
  }
  return Uri.parse('https://archiveofourown.org').resolve(href).toString();
}
