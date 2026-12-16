/// Removes personal data from a saved AO3 page before it is written to disk.
///
/// Only the shape of the page is kept: the bookmark list, headings, pager and
/// main text. My user name, bookmark notes, bookmark tags, form values,
/// session-like strings and scripts are removed.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

class PageRedactor {
  const PageRedactor._();

  static const String placeholder = '[removed]';

  static String redact(String html, {String? username}) {
    if (html.trim().isEmpty) {
      return '';
    }
    Document doc;
    try {
      doc = html_parser.parse(html);
    } on Object {
      return _plainRedact(html, username);
    }

    // Scripts can carry tokens and session data.
    for (final Element script in doc.querySelectorAll('script')) {
      script.text = placeholder;
    }
    // Meta tags can hold a CSRF token.
    for (final Element meta in doc.querySelectorAll('meta')) {
      final String name = (meta.attributes['name'] ?? '').toLowerCase();
      if (name.contains('csrf') || name.contains('token')) {
        meta.attributes['content'] = placeholder;
      }
    }
    // Form values are mine.
    for (final Element input in doc.querySelectorAll('input, textarea')) {
      input.attributes.remove('value');
      if (input.localName == 'textarea') {
        input.text = placeholder;
      }
    }
    // The greeting holds my user name.
    for (final Element greeting
        in doc.querySelectorAll('#greeting, .logged-in, .user.module')) {
      if (greeting.localName == 'a') {
        greeting.text = placeholder;
      } else {
        greeting.innerHtml = placeholder;
      }
    }
    // Bookmark notes and anything else inside my own text blocks.
    for (final Element notes
        in doc.querySelectorAll('blockquote.userstuff, blockquote.notes')) {
      notes.text = placeholder;
    }
    // Author links are public, but my own profile links are not needed.
    for (final Element link in doc.querySelectorAll('a[href*="/users/"]')) {
      final String text = link.text.trim();
      final String? name = username?.trim();
      if (name != null &&
          name.isNotEmpty &&
          text.toLowerCase() == name.toLowerCase()) {
        link.text = '[user]';
      }
    }
    for (final Element element
        in doc.querySelectorAll('.user.module ul.tags')) {
      element.innerHtml = placeholder;
    }
    final String out = doc.outerHtml;
    return _plainRedact(out, username);
  }

  static String _plainRedact(String html, String? username) {
    String out = html;
    // Session cookie values sometimes appear in links or scripts.
    out = out.replaceAll(
      RegExp(r'(_otwarchive_session|_otwarchive_session_[a-z]+)=[^&"\s;]+'),
      r'$1=[removed]',
    );
    out = out.replaceAll(
      RegExp(r'(csrf-token[^>]*content=")[^"]*(")', caseSensitive: false),
      r'$1[removed]$2',
    );
    out = out.replaceAll(
      RegExp(r'(name="authenticity_token"[^>]*value=")[^"]*(")',
          caseSensitive: false),
      r'$1[removed]$2',
    );
    final String name = username?.trim() ?? '';
    if (name.isNotEmpty) {
      out = out.replaceAll(name, '[user]');
    }
    return out;
  }
}
