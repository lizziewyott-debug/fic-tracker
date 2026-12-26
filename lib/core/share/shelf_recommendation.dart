/// Share a shelf as a recommendation list in Markdown or HTML.
///
/// Titles, authors, AO3 links and public tags are always included. My private
/// notes, reviews and ratings stay out unless I tick them in the options.
/// Every text from the work is escaped, so a title or tag cannot inject HTML
/// or Markdown.
library;

import '../i18n/strings.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../org/org_store.dart';
import '../reviews/work_review.dart';

/// The file format of a recommendation list.
enum RecommendationFormat {
  markdown('markdown', 'md'),
  html('html', 'html');

  const RecommendationFormat(this.key, this.extension);

  final String key;
  final String extension;

  static RecommendationFormat fromKey(Object? value) =>
      RecommendationFormat.values.firstWhere(
        (RecommendationFormat f) => f.key == value,
        orElse: () => RecommendationFormat.markdown,
      );
}

/// What of mine goes into the list. All three are off by default.
class ShelfRecommendationOptions {
  const ShelfRecommendationOptions({
    this.includeRatings = false,
    this.includeReviews = false,
    this.includeNotes = false,
  });

  final bool includeRatings;
  final bool includeReviews;
  final bool includeNotes;

  ShelfRecommendationOptions copyWith({
    bool? includeRatings,
    bool? includeReviews,
    bool? includeNotes,
  }) =>
      ShelfRecommendationOptions(
        includeRatings: includeRatings ?? this.includeRatings,
        includeReviews: includeReviews ?? this.includeReviews,
        includeNotes: includeNotes ?? this.includeNotes,
      );
}

/// One fic with only the lines that may leave the device.
class _Entry {
  _Entry({
    required this.title,
    required this.url,
    required this.author,
    required this.tags,
    required this.details,
  });

  final String title;
  final String? url;
  final String author;
  final String tags;

  /// Extra lines (ratings, review, notes) in order.
  final List<String> details;
}

String _oneLine(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

String _escapeMarkdown(String text) => text.replaceAllMapped(
      RegExp(r'[\\`*_\[\]<>]'),
      (Match match) => '\\${match.group(0)}',
    );

String _escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _markdownUrl(String url) =>
    url.replaceAll(' ', '%20').replaceAll('(', '%28').replaceAll(')', '%29');

String? _linkFor(Work work) {
  final String saved = (work.workUrl ?? '').trim();
  if (saved.startsWith('http://') || saved.startsWith('https://')) {
    return saved;
  }
  final String id = (work.ao3Id ?? '').trim();
  if (id.isNotEmpty) {
    return 'https://archiveofourown.org/works/$id';
  }
  return null;
}

String _authorLine(Work work) {
  final List<String> names = <String>[
    for (final author in work.authors)
      if (author.name.trim().isNotEmpty) author.name.trim(),
  ];
  if (names.isEmpty) {
    return tr('library.group.unknown_author');
  }
  return names.join(', ');
}

List<String> _publicTags(Work work) {
  final List<String> tags = <String>[];
  final Set<String> seen = <String>{};
  for (final Tag tag in work.tags) {
    if (!tag.kind.isWorkTag) {
      continue;
    }
    final String name = tag.name.trim();
    if (name.isEmpty) {
      continue;
    }
    if (seen.add(name.toLowerCase())) {
      tags.add(name);
    }
  }
  return tags;
}

String _categoryName(String id, List<ReviewCategory> categories) {
  for (final ReviewCategory category in categories) {
    if (category.id == id) {
      return _builtInOrName(category);
    }
  }
  for (final ReviewCategory category in kBuiltInReviewCategories) {
    if (category.id == id) {
      return _builtInOrName(category);
    }
  }
  return id;
}

String _builtInOrName(ReviewCategory category) {
  switch (category.id) {
    case 'plot':
      return tr('screen.reviews.reviews.screen.category_plot');
    case 'characters':
      return tr('screen.reviews.reviews.screen.category_characters');
    case 'prose':
      return tr('screen.reviews.reviews.screen.category_prose');
    default:
      return category.name;
  }
}

String _verdictLabel(ReviewVerdict verdict) {
  switch (verdict) {
    case ReviewVerdict.loved:
      return tr('share.shelf.recommendation.verdict_loved');
    case ReviewVerdict.liked:
      return tr('share.shelf.recommendation.verdict_liked');
    case ReviewVerdict.fine:
      return tr('share.shelf.recommendation.verdict_fine');
    case ReviewVerdict.notForMe:
      return tr('share.shelf.recommendation.verdict_not_for_me');
  }
}

_Entry _entryFor(
  Work work, {
  required ShelfRecommendationOptions options,
  WorkReview? review,
  List<ReviewCategory> categories = const <ReviewCategory>[],
}) {
  final List<String> details = <String>[];
  if (options.includeRatings) {
    final int? rating = work.personalRating;
    if (rating != null && rating >= 1 && rating <= 5) {
      details.add(tr('share.shelf.recommendation.my_rating',
          <String, String>{'value1': '$rating'}));
    }
    if (review != null) {
      final List<MapEntry<String, int>> entries = review.ratings.entries
          .where((MapEntry<String, int> e) {
        return e.value >= 1 && e.value <= 5;
      }).toList()
        ..sort((MapEntry<String, int> a, MapEntry<String, int> b) =>
            _categoryName(a.key, categories)
                .compareTo(_categoryName(b.key, categories)));
      for (final MapEntry<String, int> entry in entries) {
        details.add(
            tr('share.shelf.recommendation.category_rating', <String, String>{
          'value1': _categoryName(entry.key, categories),
          'value2': '${entry.value}',
        }));
      }
    }
  }
  if (options.includeReviews && review != null && review.hasContent) {
    final List<String> reviewLines = <String>[];
    if (review.verdict != null) {
      reviewLines.add(tr('share.shelf.recommendation.verdict',
          <String, String>{'value1': _verdictLabel(review.verdict!)}));
    }
    if (review.readAgain != null) {
      reviewLines
          .add(tr('share.shelf.recommendation.read_again', <String, String>{
        'value1': review.readAgain!
            ? tr('share.shelf.recommendation.read_again_yes')
            : tr('share.shelf.recommendation.read_again_no'),
      }));
    }
    if (review.liked.trim().isNotEmpty) {
      reviewLines.add(tr('share.shelf.recommendation.liked',
          <String, String>{'value1': _oneLine(review.liked)}));
    }
    if (review.notWorked.trim().isNotEmpty) {
      reviewLines.add(tr('share.shelf.recommendation.not_worked',
          <String, String>{'value1': _oneLine(review.notWorked)}));
    }
    final List<MapEntry<String, String>> noteEntries = review.notes.entries
        .where((MapEntry<String, String> e) => e.value.trim().isNotEmpty)
        .toList()
      ..sort((MapEntry<String, String> a, MapEntry<String, String> b) =>
          _categoryName(a.key, categories)
              .compareTo(_categoryName(b.key, categories)));
    for (final MapEntry<String, String> entry in noteEntries) {
      reviewLines
          .add(tr('share.shelf.recommendation.category_note', <String, String>{
        'value1': _categoryName(entry.key, categories),
        'value2': _oneLine(entry.value),
      }));
    }
    if (reviewLines.isNotEmpty) {
      details.add(tr('share.shelf.recommendation.my_review'));
      details.addAll(reviewLines);
    }
  }
  if (options.includeNotes) {
    final String note = _oneLine(work.notes ?? '');
    if (note.isNotEmpty) {
      details.add(tr('share.shelf.recommendation.my_notes',
          <String, String>{'value1': note}));
    }
  }
  return _Entry(
    title: _oneLine(work.title),
    url: _linkFor(work),
    author: _authorLine(work),
    tags: _publicTags(work).join(', '),
    details: details,
  );
}

/// Builds the recommendation list for [shelf]. [works] are the fics on it,
/// in order. [reviews] and [categories] are only used when I tick the options.
String buildShelfRecommendation({
  required Shelf shelf,
  required List<Work> works,
  RecommendationFormat format = RecommendationFormat.markdown,
  ShelfRecommendationOptions options = const ShelfRecommendationOptions(),
  Map<int, WorkReview> reviews = const <int, WorkReview>{},
  List<ReviewCategory> categories = const <ReviewCategory>[],
}) {
  final String shelfName = _oneLine(shelf.name);
  final List<_Entry> entries = <_Entry>[
    for (final Work work in works)
      _entryFor(
        work,
        options: options,
        review: work.id == null ? null : reviews[work.id],
        categories: categories,
      ),
  ];
  return format == RecommendationFormat.markdown
      ? _markdown(shelfName, entries)
      : _html(shelfName, entries);
}

String _markdown(String shelfName, List<_Entry> entries) {
  final StringBuffer out = StringBuffer();
  out.writeln('# ${_escapeMarkdown(shelfName)}');
  out.writeln();
  final String by = tr('share.shelf.recommendation.by');
  final String tagsLabel = tr('share.shelf.recommendation.tags');
  for (final _Entry entry in entries) {
    final String title = _escapeMarkdown(entry.title);
    final String linked =
        entry.url == null ? title : '[$title](${_markdownUrl(entry.url!)})';
    out.write('- $linked');
    final String author = _escapeMarkdown(entry.author);
    if (by.contains('{value1}')) {
      out.write(' ${by.replaceAll('{value1}', author)}');
    }
    out.writeln();
    if (entry.tags.isNotEmpty) {
      out.writeln(
          '  ${tagsLabel.replaceAll('{value1}', _escapeMarkdown(entry.tags))}');
    }
    for (final String line in entry.details) {
      out.writeln('  ${_escapeMarkdown(line)}');
    }
  }
  return out.toString().trimRight();
}

String _html(String shelfName, List<_Entry> entries) {
  final StringBuffer out = StringBuffer();
  out.writeln('<!DOCTYPE html>');
  out.writeln('<html>');
  out.writeln('<head>');
  out.writeln('<meta charset="utf-8">');
  out.writeln('<title>${_escapeHtml(shelfName)}</title>');
  out.writeln('</head>');
  out.writeln('<body>');
  out.writeln('<h1>${_escapeHtml(shelfName)}</h1>');
  out.writeln('<ul>');
  final String by = tr('share.shelf.recommendation.by');
  final String tagsLabel = tr('share.shelf.recommendation.tags');
  for (final _Entry entry in entries) {
    out.write('<li>');
    final String title = _escapeHtml(entry.title);
    if (entry.url == null) {
      out.write(title);
    } else {
      out.write('<a href="${_escapeHtml(entry.url!)}">$title</a>');
    }
    out.write(' ${_escapeHtml(by.replaceAll('{value1}', entry.author))}');
    if (entry.tags.isNotEmpty) {
      out.write(
          '<br>${_escapeHtml(tagsLabel.replaceAll('{value1}', entry.tags))}');
    }
    for (final String line in entry.details) {
      out.write('<br>${_escapeHtml(line)}');
    }
    out.writeln('</li>');
  }
  out.writeln('</ul>');
  out.writeln('</body>');
  out.writeln('</html>');
  return out.toString().trimRight();
}

/// A safe file name for the recommendation list, made from the shelf name.
String recommendationFileName(
    Shelf shelf, RecommendationFormat format, DateTime now) {
  final String raw = shelf.name.trim().toLowerCase();
  final String slug = raw
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final String day =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  return 'fic-tracker-shelf-${slug.isEmpty ? 'shelf' : slug}-$day.${format.extension}';
}
