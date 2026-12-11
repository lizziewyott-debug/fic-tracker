/// Finds AO3's own download links on a work page.
///
/// AO3 puts one link per file type near the top of a work page, for example
/// `/downloads/1234567/My_Fic.epub`. The app uses those exact links and never
/// builds an address of its own, so a work that cannot be downloaded says so
/// instead of asking AO3 for something it does not offer.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../../models/enums.dart';

/// The file types AO3 offers, in the order the app shows them.
const List<DownloadFormat> kAo3DownloadFormats = <DownloadFormat>[
  DownloadFormat.epub,
  DownloadFormat.pdf,
  DownloadFormat.mobi,
  DownloadFormat.azw3,
  DownloadFormat.html,
];

/// One download AO3 offers for a work.
class Ao3DownloadLink {
  const Ao3DownloadLink({required this.format, required this.path});

  final DownloadFormat format;

  /// The address on AO3, starting with `/downloads/`.
  final String path;

  @override
  String toString() => 'Ao3DownloadLink(${format.label}, $path)';
}

final RegExp _downloadPath = RegExp(
  r'''/downloads/\d+/[^"'\s?#]+\.(epub|pdf|mobi|azw3|html)''',
  caseSensitive: false,
);

/// The file type of a download address. Null when it is not one of AO3's.
DownloadFormat? formatFromPath(String path) {
  final RegExpMatch? match = _downloadPath.firstMatch(path);
  if (match == null) {
    return null;
  }
  final String extension = match.group(1)!.toLowerCase();
  for (final DownloadFormat format in DownloadFormat.values) {
    if (format.extension == extension) {
      return format;
    }
  }
  return null;
}

/// Every download AO3 offers on this page, one per file type.
///
/// A page that offers nothing gives an empty list: an external bookmark, or a
/// work that is only for signed-in users while the app is signed out.
List<Ao3DownloadLink> parseDownloadLinks(String html) {
  final Document doc = html_parser.parse(html);
  final Map<DownloadFormat, String> found = <DownloadFormat, String>{};
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String? href = anchor.attributes['href'];
    if (href == null) {
      continue;
    }
    final RegExpMatch? match = _downloadPath.firstMatch(href.trim());
    if (match == null) {
      continue;
    }
    final DownloadFormat? format = formatFromPath(match.group(0)!);
    if (format == null) {
      continue;
    }
    // An AO3 page state can hide a link, as with a work that needs signing in.
    final Element? hidden = anchor.parent;
    final String classes = '${anchor.className} ${hidden?.className ?? ''}';
    if (classes.contains('hidden') && !classes.contains('visible')) {
      continue;
    }
    found.putIfAbsent(format, () => match.group(0)!);
  }
  return <Ao3DownloadLink>[
    for (final DownloadFormat format in kAo3DownloadFormats)
      if (found[format] != null)
        Ao3DownloadLink(format: format, path: found[format]!),
  ];
}
