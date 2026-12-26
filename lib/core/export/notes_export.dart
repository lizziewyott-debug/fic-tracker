/// My highlights, quotes, notes and reviews as Markdown or CSV.
///
/// Scope: one fic, one shelf, or everything. Private things stay out unless I
/// say so: my notes and my reviews are marked private inside the app, so they
/// are left out by default.
///
/// Nothing is sent anywhere. The file is made on this device and saved where I
/// choose.
library;

import '../db/app_database.dart';
import '../db/dao/settings_dao.dart';
import '../db/dao/work_dao.dart';
import '../models/author.dart';
import '../models/work.dart';
import '../reader/reader_store.dart';
import '../reviews/work_review.dart';

enum NotesExportFormat { markdown, csv }

enum NotesExportScope { everything, shelf, fic }

class NotesExportRequest {
  const NotesExportRequest({
    required this.format,
    required this.scope,
    this.shelfId,
    this.workId,
    this.includePrivateNotes = false,
    this.includeReviews = false,
  });

  final NotesExportFormat format;
  final NotesExportScope scope;
  final int? shelfId;
  final int? workId;

  /// My own notes on a fic are private, so they are off until I choose them.
  final bool includePrivateNotes;

  /// My reviews are private too.
  final bool includeReviews;
}

class NotesExportCounts {
  const NotesExportCounts({
    this.fics = 0,
    this.highlights = 0,
    this.notes = 0,
    this.reviews = 0,
  });

  final int fics;
  final int highlights;
  final int notes;
  final int reviews;

  int get total => highlights + notes + reviews;
}

class NotesExportResult {
  const NotesExportResult({
    required this.text,
    required this.counts,
    required this.fileName,
  });

  final String text;
  final NotesExportCounts counts;
  final String fileName;

  /// The first lines, for the preview before a file is saved.
  String preview({int lines = 24}) {
    final List<String> all = text.split('\n');
    if (all.length <= lines) {
      return text;
    }
    return '${all.take(lines).join('\n')}\n…';
  }
}

class NotesExporter {
  NotesExporter({
    required AppDatabase database,
    required SettingsDao settings,
    required WorkDao works,
    required ReaderStore reader,
  })  : _database = database,
        _settings = settings,
        _works = works,
        _reader = reader;

  final AppDatabase _database;
  final SettingsDao _settings;
  final WorkDao _works;
  final ReaderStore _reader;

  Future<NotesExportResult> build(NotesExportRequest request) async {
    final List<Work> chosen = await _worksFor(request);
    final Map<int, WorkReview> reviews = request.includeReviews
        ? await ReviewStore(_settings).all()
        : const <int, WorkReview>{};
    final List<ReviewCategory> categories =
        await ReviewCategoryStore(_settings).all();

    final List<_FicNotes> rows = <_FicNotes>[];
    int highlights = 0;
    int notes = 0;
    int reviewCount = 0;
    for (final Work work in chosen) {
      final int? id = work.id;
      if (id == null) {
        continue;
      }
      final List<ReaderMark> marks =
          await _reader.marksOf(id, kind: MarkKind.highlight);
      final String note =
          request.includePrivateNotes ? (work.notes ?? '').trim() : '';
      final WorkReview? review = reviews[id];
      if (marks.isEmpty && note.isEmpty && review == null) {
        continue;
      }
      rows.add(_FicNotes(
        work: work,
        note: note,
        marks: marks,
        review: review,
      ));
      highlights += marks.length;
      if (note.isNotEmpty) {
        notes++;
      }
      if (review != null) {
        reviewCount++;
      }
    }

    final NotesExportCounts counts = NotesExportCounts(
      fics: rows.length,
      highlights: highlights,
      notes: notes,
      reviews: reviewCount,
    );
    final String text = request.format == NotesExportFormat.markdown
        ? _markdown(rows, categories)
        : _csv(rows, categories);
    final DateTime now = DateTime.now();
    final String stamp = '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    final String suffix =
        request.format == NotesExportFormat.markdown ? 'md' : 'csv';
    return NotesExportResult(
      text: text,
      counts: counts,
      fileName: 'fic-tracker-notes-$stamp.$suffix',
    );
  }

  Future<List<Work>> _worksFor(NotesExportRequest request) async {
    final List<Work> all = await _works.all();
    switch (request.scope) {
      case NotesExportScope.everything:
        all.sort((Work a, Work b) =>
            a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        return all;
      case NotesExportScope.fic:
        final int? id = request.workId;
        return all.where((Work work) => work.id == id).toList();
      case NotesExportScope.shelf:
        final int? shelfId = request.shelfId;
        if (shelfId == null) {
          return const <Work>[];
        }
        final List<Map<String, Object?>> rows = await _database.db.query(
          'shelf_works',
          columns: <String>['work_id'],
          where: 'shelf_id = ?',
          whereArgs: <Object?>[shelfId],
          orderBy: 'position, added_at',
        );
        final Set<int> ids = <int>{
          for (final Map<String, Object?> row in rows)
            (row['work_id'] as num?)?.toInt() ?? 0,
        };
        return all.where((Work work) => ids.contains(work.id)).toList();
    }
  }

  static String _date(DateTime? at) {
    if (at == null) {
      return '';
    }
    String two(int value) => value.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)}';
  }

  static String _authors(Work work) =>
      work.authors.map((Author author) => author.name).join(', ');

  List<String> _categoryLines(
      WorkReview review, List<ReviewCategory> categories) {
    final List<ReviewCategory> all = <ReviewCategory>[...categories];
    final Set<String> known = <String>{
      for (final ReviewCategory c in all) c.id
    };
    for (final String id in <String>{
      ...review.ratings.keys,
      ...review.notes.keys,
    }) {
      if (known.add(id)) {
        all.add(ReviewCategory(id: id, name: reviewCategoryName(id)));
      }
    }
    final List<String> lines = <String>[];
    for (final ReviewCategory category in all) {
      final int? stars = review.ratingFor(category.id);
      final String note = review.noteFor(category.id).trim();
      if (stars == null && note.isEmpty) {
        continue;
      }
      final StringBuffer line = StringBuffer(category.name);
      if (stars != null) {
        line.write(': $stars/5');
      }
      if (note.isNotEmpty) {
        line.write(stars == null ? ': $note' : ' - $note');
      }
      lines.add(line.toString());
    }
    return lines;
  }

  String _markdown(List<_FicNotes> rows, List<ReviewCategory> categories) {
    final StringBuffer out = StringBuffer();
    out.writeln('# My notes and highlights');
    out.writeln();
    out.writeln('Made by Fic Tracker on ${_date(DateTime.now())}. '
        'Private notes and reviews are marked.');
    out.writeln();
    for (final _FicNotes row in rows) {
      final Work work = row.work;
      out.writeln('## ${work.title}');
      final String by = _authors(work);
      if (by.isNotEmpty) {
        out.writeln('by $by');
      }
      if ((work.workUrl ?? '').isNotEmpty) {
        out.writeln('<${work.workUrl}>');
      }
      if (work.personalRating != null) {
        out.writeln('My rating: ${work.personalRating}/5');
      }
      out.writeln();
      if (row.note.isNotEmpty) {
        out.writeln('**My note**');
        out.writeln();
        out.writeln(row.note);
        out.writeln();
      }
      if (row.review != null) {
        out.writeln('**My review**');
        out.writeln();
        final WorkReview review = row.review!;
        if (review.verdict != null) {
          out.writeln('- ${review.verdict!.label}');
        }
        if (review.readAgainLabel.isNotEmpty) {
          out.writeln('- ${review.readAgainLabel}');
        }
        if (review.liked.trim().isNotEmpty) {
          out.writeln('- What I liked: ${review.liked.trim()}');
        }
        if (review.notWorked.trim().isNotEmpty) {
          out.writeln('- What did not work: ${review.notWorked.trim()}');
        }
        for (final String line in _categoryLines(review, categories)) {
          out.writeln('- $line');
        }
        if (review.writtenAt != null) {
          out.writeln('- Written: ${_date(review.writtenAt)}');
        }
        out.writeln();
      }
      if (row.marks.isNotEmpty) {
        out.writeln('**Highlights**');
        out.writeln();
        for (final ReaderMark mark in row.marks) {
          out.writeln('- “${mark.text.trim()}” '
              '— chapter ${mark.chapterIndex + 1}'
              '${mark.createdAt == null ? '' : ', ${_date(mark.createdAt)}'}');
          final String note = (mark.note ?? '').trim();
          if (note.isNotEmpty) {
            out.writeln('  $note');
          }
        }
        out.writeln();
      }
    }
    if (rows.isEmpty) {
      out.writeln('No highlights, notes or reviews were chosen.');
    }
    return out.toString();
  }

  String _csv(List<_FicNotes> rows, List<ReviewCategory> categories) {
    final StringBuffer out = StringBuffer();
    out.write('\uFEFF');
    out.writeln(<String>[
      'Title',
      'Authors',
      'Link',
      'Type',
      'Chapter',
      'Date',
      'Text',
      'Note',
    ].map(_csvField).join(','));
    for (final _FicNotes row in rows) {
      final Work work = row.work;
      final String link = work.workUrl ?? '';
      if (row.note.isNotEmpty) {
        out.writeln(<String>[
          work.title,
          _authors(work),
          link,
          'Note',
          '',
          _date(work.updatedAt),
          row.note,
          '',
        ].map(_csvField).join(','));
      }
      if (row.review != null) {
        final WorkReview review = row.review!;
        final List<String> parts = <String>[
          if (review.verdict != null) review.verdict!.label,
          if (review.readAgainLabel.isNotEmpty) review.readAgainLabel,
          if (review.liked.trim().isNotEmpty)
            'What I liked: ${review.liked.trim()}',
          if (review.notWorked.trim().isNotEmpty)
            'What did not work: ${review.notWorked.trim()}',
          ..._categoryLines(review, categories),
        ];
        out.writeln(<String>[
          work.title,
          _authors(work),
          link,
          'Review',
          '',
          _date(review.writtenAt),
          parts.join(' · '),
          '',
        ].map(_csvField).join(','));
      }
      for (final ReaderMark mark in row.marks) {
        out.writeln(<String>[
          work.title,
          _authors(work),
          link,
          'Highlight',
          '${mark.chapterIndex + 1}',
          _date(mark.createdAt),
          mark.text.trim(),
          (mark.note ?? '').trim(),
        ].map(_csvField).join(','));
      }
    }
    if (rows.isEmpty) {
      out.writeln(<String>['No highlights, notes or reviews were chosen.']);
    }
    return out.toString();
  }

  static String _csvField(String value) {
    if (value.contains('"') || value.contains(',') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}

class _FicNotes {
  const _FicNotes({
    required this.work,
    required this.note,
    required this.marks,
    this.review,
  });

  final Work work;
  final String note;
  final List<ReaderMark> marks;
  final WorkReview? review;
}
