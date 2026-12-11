/// Reads AO3's bookmark edit form.
///
/// The form is the only thing the app ever sends to AO3. To keep my notes,
/// collections, private and rec settings exactly as they are, the app reads
/// them from this form and sends them back unchanged. Only the tag line is
/// different.
///
/// How the form looks was copied from a saved page, not from a live request.
/// The tests use a made-up page of the same shape.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../parse/parsed.dart';

/// One bookmark edit form, as AO3 sent it.
class BookmarkEditPage {
  const BookmarkEditPage({
    required this.action,
    required this.method,
    required this.authenticityToken,
    required this.tagString,
    required this.notes,
    required this.isPrivate,
    required this.isRec,
    this.collections,
    this.methodOverride,
    this.workTitle,
  });

  /// Where the form is sent, as a full address.
  final String action;

  /// "post", as the form said.
  final String method;

  /// AO3's own safety token. It must be sent back with the form.
  final String authenticityToken;

  /// The tag line exactly as AO3 has it, for example "fluff, slow burn".
  final String tagString;

  final String notes;

  /// Null when the form had no collections field at all.
  final String? collections;

  final bool isPrivate;
  final bool isRec;

  /// Rails' hidden "_method" field, when the form had one.
  final String? methodOverride;

  /// The work title, when the page showed it.
  final String? workTitle;

  /// The tags as separate names, in AO3's order.
  List<String> get tags => splitTagString(tagString);
}

/// The tag names in a tag line, in order, without blanks or exact duplicates.
List<String> splitTagString(String value) {
  final List<String> tags = <String>[];
  final Set<String> seen = <String>{};
  for (final String part in value.split(',')) {
    final String name = part.trim();
    if (name.isEmpty) {
      continue;
    }
    final String key = name.toLowerCase();
    if (seen.add(key)) {
      tags.add(name);
    }
  }
  return tags;
}

/// The tag line for a list of names: one comma and one space between them.
String joinTagString(List<String> tags) {
  return tags
      .map((String tag) => tag.trim())
      .where((String tag) => tag.isNotEmpty)
      .join(', ');
}

/// Reads the form out of an AO3 bookmark edit page.
///
/// Throws [Ao3ParseException] when the page is not that form, with a message
/// that says what to do next.
BookmarkEditPage parseBookmarkEditPage(String html, {Uri? address}) {
  final Document document = html_parser.parse(html);

  final Element? form = _findForm(document);
  if (form == null) {
    if (_looksLikeSignInPage(document)) {
      throw const Ao3ParseException(
        'AO3 asked for a sign-in. Please sign in again, then try.',
      );
    }
    throw const Ao3ParseException(
      'This page was not a bookmark edit page. Sign in to AO3 again, and make '
      'sure the bookmark is still on AO3.',
    );
  }

  final String token =
      _valueOf(form, 'authenticity_token') ?? _metaToken(document) ?? '';
  if (token.isEmpty) {
    throw const Ao3ParseException(
      'AO3 did not send its safety token with this page, so nothing can be '
      'saved. Try again later.',
    );
  }

  final String? tagInput = _valueOf(form, 'bookmark[tag_string]') ??
      _textOf(form, 'bookmark[tag_string]');
  if (tagInput == null) {
    throw const Ao3ParseException(
      'The bookmark page had no tag field. Nothing was changed.',
    );
  }

  final String rawAction = (form.attributes['action'] ?? '').trim();
  final Uri base = address ?? Uri.parse('https://archiveofourown.org');
  final String action = rawAction.isEmpty
      ? address?.replace(query: '').toString() ?? base.toString()
      : base.resolve(rawAction).toString();

  final Element? collectionsInput = _field(form, 'bookmark[collection_names]');

  return BookmarkEditPage(
    action: action,
    method: (form.attributes['method'] ?? 'post').trim().toUpperCase(),
    authenticityToken: token,
    tagString: tagInput,
    notes: _textOf(form, 'bookmark[bookmarker_notes]') ?? '',
    collections: collectionsInput?.attributes['value'],
    isPrivate: _isChecked(form, 'bookmark[private]'),
    isRec: _isChecked(form, 'bookmark[rec]'),
    methodOverride: _valueOf(form, '_method'),
    workTitle: _workTitle(document),
  );
}

Element? _findForm(Document document) {
  for (final Element form in document.querySelectorAll('form')) {
    if (form.querySelector('[name="bookmark[tag_string]"]') != null) {
      return form;
    }
  }
  return null;
}

Element? _field(Element form, String name) {
  return form.querySelector('[name="$name"]');
}

String? _valueOf(Element form, String name) {
  final Element? field = _field(form, name);
  if (field == null) {
    return null;
  }
  final String? value = field.attributes['value'];
  if (value != null) {
    return value;
  }
  // A hidden field without a value attribute holds its text in the tag.
  return field.text.trim().isEmpty ? null : field.text.trim();
}

String? _textOf(Element form, String name) {
  final Element? field = _field(form, name);
  if (field == null) {
    return null;
  }
  final String? value = field.attributes['value'];
  if (value != null) {
    return value;
  }
  return field.text;
}

bool _isChecked(Element form, String name) {
  final Element? field = _field(form, name);
  if (field == null) {
    return false;
  }
  return field.attributes.containsKey('checked');
}

String? _metaToken(Document document) {
  final Element? meta = document.querySelector('meta[name="csrf-token"]');
  final String? content = meta?.attributes['content']?.trim();
  return content == null || content.isEmpty ? null : content;
}

String? _workTitle(Document document) {
  for (final String selector in <String>[
    '.bookmark .work .title',
    'h3.title',
    'h2.title',
    'h1.title',
  ]) {
    final Element? element = document.querySelector(selector);
    final String text = element?.text.trim() ?? '';
    if (text.isNotEmpty) {
      return text;
    }
  }
  final String title = document.querySelector('title')?.text.trim() ?? '';
  if (title.isEmpty) {
    return null;
  }
  return title.split('|').first.trim();
}

bool _looksLikeSignInPage(Document document) {
  final bool hasUser =
      document.querySelector('[name="user[username]"]') != null;
  final bool hasPassword =
      document.querySelector('[name="user[password]"]') != null;
  return hasUser && hasPassword;
}
