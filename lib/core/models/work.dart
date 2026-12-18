/// One work in my library: AO3 details, my progress and my notes.
library;

import 'author.dart';
import 'enums.dart';
import 'tag.dart';

/// Where a fic came from. A null source is an older fic from before this was
/// recorded: it is treated as real and sample removal never touches it.
class WorkSources {
  const WorkSources._();

  static const String ao3Import = 'ao3_import';

  /// Public bookmarks of another AO3 user. They are not mine, so the app
  /// never changes them on AO3.
  static const String ao3Public = 'ao3_public';
  static const String savedPage = 'saved_page';
  static const String manual = 'manual';
  static const String demo = 'demo';
  static const String sample = 'sample';
  static const String test = 'test';

  static const Set<String> all = <String>{
    ao3Import,
    ao3Public,
    savedPage,
    manual,
    demo,
    sample,
    test,
  };

  /// True only for data the app marks as sample or test data.
  static bool isSampleOrTest(String? source) =>
      source == sample || source == test;

  /// True when the fic came from my own AO3 bookmarks (or from an older
  /// library that did not record a source). False for public bookmarks of
  /// another user, so the app never offers to change those on AO3.
  static bool isMyOwnBookmark(String? source) =>
      source == null || source == ao3Import || source == savedPage;
}

/// One import run. The date, source and number of fics let me pick a batch to
/// undo without matching anything by title.
class ImportBatch {
  const ImportBatch({
    required this.id,
    required this.startedAt,
    this.finishedAt,
    this.source,
    this.label,
    this.total = 0,
    this.addedCount = 0,
  });

  final int id;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final String? source;
  final String? label;
  final int total;
  final int addedCount;
}

/// A fic shown in a removal preview, with why it is offered.
class RemovalPreviewItem {
  const RemovalPreviewItem({
    required this.work,
    required this.reason,
    this.userChanged = false,
    this.changeReasons = const <String>[],
  });

  final Work work;
  final String reason;

  /// True when I changed the fic after the import batch added it.
  final bool userChanged;
  final List<String> changeReasons;
}

/// The result of moving fics to the trash. The ids can be put back with Undo.
class RemovalResult {
  const RemovalResult({
    required this.removedIds,
    this.backupNote,
  });

  final List<int> removedIds;
  final String? backupNote;

  int get count => removedIds.length;
}

/// A possible old sample fic found in the real library. Nothing is selected
/// and nothing is removed from this suggestion.
class SampleSuggestion {
  const SampleSuggestion({required this.work, required this.reasons});

  final Work work;
  final List<String> reasons;
}

class Work {
  const Work({
    this.id,
    this.ao3Id,
    this.syncId,
    required this.title,
    this.summary,
    this.workUrl,
    this.rating,
    this.language,
    this.wordCount,
    this.chaptersPosted,
    this.chaptersTotal,
    this.workStatus = WorkStatus.unknown,
    this.lastUpdated,
    this.isExternal = false,
    this.isDeletedOnAo3 = false,
    this.isHidden = false,
    this.seriesName,
    this.seriesUrl,
    this.seriesPosition,
    this.readingStatus = ReadingStatus.unread,
    this.isFavorite = false,
    this.currentChapter,
    this.personalRating,
    this.dateStarted,
    this.dateFinished,
    this.timesRead = 0,
    this.notes,
    this.dropReason,
    this.droppedAtChapter,
    this.priority = Priority.none,
    this.recommendedBy,
    this.isDownloaded = false,
    this.downloadFormat,
    this.downloadedAt,
    this.filePath,
    this.createdAt,
    this.updatedAt,
    this.lastSyncedAt,
    this.ao3FetchedAt,
    this.bookmarkId,
    this.bookmarkPrivate = false,
    this.bookmarkRec = false,
    this.bookmarkCollections,
    this.bookmarkNotes,
    this.bookmarkedAt,
    this.bookmarkTagsAo3,
    this.bookmarkNotesAo3,
    this.isMarkedForLater = false,
    this.ao3SeriesId,
    this.hiddenAt,
    this.importSource,
    this.importBatchId,
    this.importBatchAt,
    this.userEditedAt,
    this.sampleRemoved = false,
    this.localOverrides = const <String>{},
    this.authors = const <Author>[],
    this.tags = const <Tag>[],
  });

  final int? id;

  /// The work id on AO3, for example "1234567". Null for a hand-made entry.
  final String? ao3Id;

  /// One permanent id that every device agrees on, so a work matches itself
  /// across devices even when AO3 has no id for it. It never changes.
  final String? syncId;

  final String title;
  final String? summary;
  final String? workUrl;

  /// AO3 rating, for example "Teen And Up Audiences".
  final String? rating;

  /// AO3 language, for example "English".
  final String? language;

  final int? wordCount;
  final int? chaptersPosted;
  final int? chaptersTotal;

  final WorkStatus workStatus;
  final DateTime? lastUpdated;

  /// True for an external bookmark (a link AO3 does not host).
  final bool isExternal;

  /// True when AO3 no longer shows the work. The entry stays in the library.
  final bool isDeletedOnAo3;

  /// True when I hid the work in the app. Hiding never deletes.
  final bool isHidden;

  /// The fields I corrected by hand. A sync never puts AO3's value back over
  /// one of these. The names are the column names, for example "title".
  final Set<String> localOverrides;

  final String? seriesName;
  final String? seriesUrl;
  final int? seriesPosition;

  final ReadingStatus readingStatus;
  final bool isFavorite;
  final int? currentChapter;
  final int? personalRating;
  final DateTime? dateStarted;
  final DateTime? dateFinished;
  final int timesRead;
  final String? notes;
  final String? dropReason;
  final String? droppedAtChapter;
  final Priority priority;
  final String? recommendedBy;

  final bool isDownloaded;
  final DownloadFormat? downloadFormat;
  final DateTime? downloadedAt;
  final String? filePath;

  /// The bookmark's own id on AO3, when the work came from my bookmarks.
  final String? bookmarkId;

  /// True when the bookmark is visible to me only.
  final bool bookmarkPrivate;

  /// True when I recommended the bookmark.
  final bool bookmarkRec;

  /// Collection names on the bookmark, as one line of text.
  final String? bookmarkCollections;

  /// The bookmark note from AO3. Kept apart from [notes], which is mine.
  final String? bookmarkNotes;

  /// The day I bookmarked the work on AO3.
  final DateTime? bookmarkedAt;

  /// AO3's bookmark tags when the app last read them, as a JSON list. Used to
  /// tell my edit from a change on AO3.
  final String? bookmarkTagsAo3;

  /// AO3's bookmark note when the app last read it.
  final String? bookmarkNotesAo3;

  /// True for a work I put in Marked for Later.
  final bool isMarkedForLater;

  /// The series id in an AO3 link, kept so the series stays linked.
  final String? ao3SeriesId;

  /// When AO3 stopped showing the work. The work stays in the library.
  final DateTime? hiddenAt;

  /// Where this fic came from: an AO3 import, a saved page, by hand, demo,
  /// sample or test data. Null means an older fic, treated as real.
  final String? importSource;

  /// The import batch that added this fic. Null for a fic that was already in
  /// the library before a batch ran.
  final int? importBatchId;
  final DateTime? importBatchAt;

  /// When I changed this fic myself, when known.
  final DateTime? userEditedAt;

  /// True when sample or test removal moved the fic out of the library. The
  /// row stays in the trash, and this marker travels in sync files so another
  /// device does not bring the removed sample back.
  final bool sampleRemoved;

  bool get isSampleOrTest => WorkSources.isSampleOrTest(importSource);

  /// When the app last read this work's own page on AO3.
  final DateTime? ao3FetchedAt;

  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastSyncedAt;

  final List<Author> authors;
  final List<Tag> tags;

  bool get isComplete =>
      chaptersTotal != null &&
      chaptersPosted != null &&
      chaptersTotal! > 0 &&
      chaptersPosted! >= chaptersTotal!;

  bool get isWip => !isComplete;

  bool get isDropped => readingStatus == ReadingStatus.dropped;

  /// Progress through the work as a fraction from 0 to 1.
  double get progress {
    final int total = chaptersTotal ?? 0;
    final int at = currentChapter ?? 0;
    if (total <= 0) {
      return readingStatus == ReadingStatus.read ? 1 : 0;
    }
    return (at / total).clamp(0.0, 1.0);
  }

  String get authorLine {
    if (authors.isEmpty) {
      return 'Unknown author';
    }
    return authors.map((Author a) => a.name).join(', ');
  }

  String get chapterLabel {
    final int posted = chaptersPosted ?? 0;
    final int total = chaptersTotal ?? 0;
    if (posted == 0 && total == 0) {
      return '';
    }
    if (total == 0) {
      return '$posted/?';
    }
    return '$posted/$total';
  }

  String get wordLabel {
    final int words = wordCount ?? 0;
    return '${words ~/ 1000}k';
  }

  /// Bookmark tags only (mine), in display order.
  List<Tag> get bookmarkTags =>
      tags.where((Tag t) => t.kind == TagKind.bookmark).toList(growable: false);

  /// Work tags only (AO3's), in display order.
  List<Tag> get workTags =>
      tags.where((Tag t) => t.kind.isWorkTag).toList(growable: false);

  List<Tag> get customLabels => tags
      .where((Tag t) => t.kind == TagKind.customLabel)
      .toList(growable: false);

  /// Fandoms in AO3 order. A crossover has more than one.
  List<Tag> get fandoms =>
      tags.where((Tag t) => t.kind == TagKind.fandom).toList(growable: false);

  /// Relationships in AO3 order. The first one is the main pairing.
  List<Tag> get relationships => tags
      .where((Tag t) => t.kind == TagKind.relationship)
      .toList(growable: false);

  Tag? get mainPairing {
    final List<Tag> rels = relationships;
    return rels.isEmpty ? null : rels.first;
  }

  Work copyWith({
    int? id,
    String? ao3Id,
    String? syncId,
    String? title,
    String? summary,
    String? workUrl,
    String? rating,
    String? language,
    int? wordCount,
    int? chaptersPosted,
    int? chaptersTotal,
    WorkStatus? workStatus,
    DateTime? lastUpdated,
    bool? isExternal,
    bool? isDeletedOnAo3,
    bool? isHidden,
    String? seriesName,
    String? seriesUrl,
    int? seriesPosition,
    ReadingStatus? readingStatus,
    bool? isFavorite,
    int? currentChapter,
    int? personalRating,
    DateTime? dateStarted,
    DateTime? dateFinished,
    int? timesRead,
    String? notes,
    String? dropReason,
    String? droppedAtChapter,
    Priority? priority,
    String? recommendedBy,
    bool? isDownloaded,
    DownloadFormat? downloadFormat,
    DateTime? downloadedAt,
    String? filePath,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastSyncedAt,
    DateTime? ao3FetchedAt,
    String? bookmarkId,
    bool? bookmarkPrivate,
    bool? bookmarkRec,
    String? bookmarkCollections,
    bool clearBookmarkCollections = false,
    String? bookmarkNotes,
    bool clearBookmarkNotes = false,
    DateTime? bookmarkedAt,
    String? bookmarkTagsAo3,
    String? bookmarkNotesAo3,
    bool clearBookmarkNotesAo3 = false,
    bool? isMarkedForLater,
    String? ao3SeriesId,
    DateTime? hiddenAt,
    String? importSource,
    int? importBatchId,
    DateTime? importBatchAt,
    DateTime? userEditedAt,
    bool? sampleRemoved,
    Set<String>? localOverrides,
    List<Author>? authors,
    List<Tag>? tags,
  }) {
    return Work(
      id: id ?? this.id,
      ao3Id: ao3Id ?? this.ao3Id,
      syncId: syncId ?? this.syncId,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      workUrl: workUrl ?? this.workUrl,
      rating: rating ?? this.rating,
      language: language ?? this.language,
      wordCount: wordCount ?? this.wordCount,
      chaptersPosted: chaptersPosted ?? this.chaptersPosted,
      chaptersTotal: chaptersTotal ?? this.chaptersTotal,
      workStatus: workStatus ?? this.workStatus,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      isExternal: isExternal ?? this.isExternal,
      isDeletedOnAo3: isDeletedOnAo3 ?? this.isDeletedOnAo3,
      isHidden: isHidden ?? this.isHidden,
      seriesName: seriesName ?? this.seriesName,
      seriesUrl: seriesUrl ?? this.seriesUrl,
      seriesPosition: seriesPosition ?? this.seriesPosition,
      readingStatus: readingStatus ?? this.readingStatus,
      isFavorite: isFavorite ?? this.isFavorite,
      currentChapter: currentChapter ?? this.currentChapter,
      personalRating: personalRating ?? this.personalRating,
      dateStarted: dateStarted ?? this.dateStarted,
      dateFinished: dateFinished ?? this.dateFinished,
      timesRead: timesRead ?? this.timesRead,
      notes: notes ?? this.notes,
      dropReason: dropReason ?? this.dropReason,
      droppedAtChapter: droppedAtChapter ?? this.droppedAtChapter,
      priority: priority ?? this.priority,
      recommendedBy: recommendedBy ?? this.recommendedBy,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      downloadFormat: downloadFormat ?? this.downloadFormat,
      downloadedAt: downloadedAt ?? this.downloadedAt,
      filePath: filePath ?? this.filePath,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      bookmarkId: bookmarkId ?? this.bookmarkId,
      bookmarkPrivate: bookmarkPrivate ?? this.bookmarkPrivate,
      bookmarkRec: bookmarkRec ?? this.bookmarkRec,
      bookmarkCollections: clearBookmarkCollections
          ? null
          : (bookmarkCollections ?? this.bookmarkCollections),
      bookmarkNotes:
          clearBookmarkNotes ? null : (bookmarkNotes ?? this.bookmarkNotes),
      bookmarkedAt: bookmarkedAt ?? this.bookmarkedAt,
      bookmarkTagsAo3: bookmarkTagsAo3 ?? this.bookmarkTagsAo3,
      bookmarkNotesAo3: clearBookmarkNotesAo3
          ? null
          : (bookmarkNotesAo3 ?? this.bookmarkNotesAo3),
      isMarkedForLater: isMarkedForLater ?? this.isMarkedForLater,
      ao3SeriesId: ao3SeriesId ?? this.ao3SeriesId,
      hiddenAt: hiddenAt ?? this.hiddenAt,
      localOverrides: localOverrides ?? this.localOverrides,
      ao3FetchedAt: ao3FetchedAt ?? this.ao3FetchedAt,
      importSource: importSource ?? this.importSource,
      importBatchId: importBatchId ?? this.importBatchId,
      importBatchAt: importBatchAt ?? this.importBatchAt,
      userEditedAt: userEditedAt ?? this.userEditedAt,
      sampleRemoved: sampleRemoved ?? this.sampleRemoved,
      authors: authors ?? this.authors,
      tags: tags ?? this.tags,
    );
  }

  /// Row for the `works` table. Tags and authors are saved by their own DAOs.
  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'ao3_id': ao3Id,
      'sync_id': syncId,
      'title': title,
      'summary': summary,
      'work_url': workUrl,
      'rating': rating,
      'language': language,
      'word_count': wordCount,
      'chapters_posted': chaptersPosted,
      'chapters_total': chaptersTotal,
      'work_status': workStatus.dbValue,
      'last_updated': lastUpdated?.toUtc().millisecondsSinceEpoch,
      'is_external': isExternal ? 1 : 0,
      'is_deleted_on_ao3': isDeletedOnAo3 ? 1 : 0,
      'is_hidden': isHidden ? 1 : 0,
      'series_name': seriesName,
      'series_url': seriesUrl,
      'series_position': seriesPosition,
      'reading_status': readingStatus.dbValue,
      'is_favorite': isFavorite ? 1 : 0,
      'current_chapter': currentChapter,
      'personal_rating': personalRating,
      'date_started': dateStarted?.toUtc().millisecondsSinceEpoch,
      'date_finished': dateFinished?.toUtc().millisecondsSinceEpoch,
      'times_read': timesRead,
      'notes': notes,
      'drop_reason': dropReason,
      'dropped_at_chapter': droppedAtChapter,
      'tbr_priority': priority.dbValue,
      'recommended_by': recommendedBy,
      'is_downloaded': isDownloaded ? 1 : 0,
      'download_format': downloadFormat?.dbValue,
      'downloaded_at': downloadedAt?.toUtc().millisecondsSinceEpoch,
      'file_path': filePath,
      'created_at': createdAt?.toUtc().millisecondsSinceEpoch,
      'updated_at': updatedAt?.toUtc().millisecondsSinceEpoch,
      'last_synced_at': lastSyncedAt?.toUtc().millisecondsSinceEpoch,
      'bookmark_id': bookmarkId,
      'bookmark_private': bookmarkPrivate ? 1 : 0,
      'bookmark_rec': bookmarkRec ? 1 : 0,
      'bookmark_collections': bookmarkCollections,
      'bookmark_notes': bookmarkNotes,
      'bookmark_created_at': bookmarkedAt?.toUtc().millisecondsSinceEpoch,
      'bookmark_tags_ao3': bookmarkTagsAo3,
      'bookmark_notes_ao3': bookmarkNotesAo3,
      'is_marked_for_later': isMarkedForLater ? 1 : 0,
      'ao3_series_id': ao3SeriesId,
      'hidden_at': hiddenAt?.toUtc().millisecondsSinceEpoch,
      'ao3_fetched_at': ao3FetchedAt?.toUtc().millisecondsSinceEpoch,
      'import_source': importSource,
      'import_batch_id': importBatchId,
      'import_batch_at': importBatchAt?.toUtc().millisecondsSinceEpoch,
      'user_edited_at': userEditedAt?.toUtc().millisecondsSinceEpoch,
      'sample_removed': sampleRemoved ? 1 : 0,
      'local_overrides': localOverrides.isEmpty
          ? null
          : (localOverrides.toList()..sort()).join(','),
    };
  }

  /// Reads the field list back. An empty or missing value means no corrections.
  static Set<String> _overrides(Object? value) {
    final String text = value is String ? value : '';
    return <String>{
      for (final String name in text.split(','))
        if (name.trim().isNotEmpty) name.trim(),
    };
  }

  static DateTime? _date(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    }
    return null;
  }

  static int? _int(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }

  static bool _bool(Object? value) => value == 1 || value == true;

  static Work fromMap(
    Map<String, Object?> map, {
    List<Author> authors = const <Author>[],
    List<Tag> tags = const <Tag>[],
  }) {
    return Work(
      id: _int(map['id']),
      ao3Id: map['ao3_id'] as String?,
      syncId: map['sync_id'] as String?,
      title: (map['title'] as String?) ?? '',
      summary: map['summary'] as String?,
      workUrl: map['work_url'] as String?,
      rating: map['rating'] as String?,
      language: map['language'] as String?,
      wordCount: _int(map['word_count']),
      chaptersPosted: _int(map['chapters_posted']),
      chaptersTotal: _int(map['chapters_total']),
      workStatus: WorkStatus.fromDb(map['work_status']),
      lastUpdated: _date(map['last_updated']),
      isExternal: _bool(map['is_external']),
      isDeletedOnAo3: _bool(map['is_deleted_on_ao3']),
      isHidden: _bool(map['is_hidden']),
      seriesName: map['series_name'] as String?,
      seriesUrl: map['series_url'] as String?,
      seriesPosition: _int(map['series_position']),
      readingStatus: ReadingStatus.fromDb(map['reading_status']),
      isFavorite: _bool(map['is_favorite']),
      currentChapter: _int(map['current_chapter']),
      personalRating: _int(map['personal_rating']),
      dateStarted: _date(map['date_started']),
      dateFinished: _date(map['date_finished']),
      timesRead: _int(map['times_read']) ?? 0,
      notes: map['notes'] as String?,
      dropReason: map['drop_reason'] as String?,
      droppedAtChapter: map['dropped_at_chapter'] as String?,
      priority: Priority.fromDb(map['tbr_priority']),
      recommendedBy: map['recommended_by'] as String?,
      isDownloaded: _bool(map['is_downloaded']),
      downloadFormat: DownloadFormat.fromDb(map['download_format']),
      downloadedAt: _date(map['downloaded_at']),
      filePath: map['file_path'] as String?,
      createdAt: _date(map['created_at']),
      updatedAt: _date(map['updated_at']),
      lastSyncedAt: _date(map['last_synced_at']),
      bookmarkId: map['bookmark_id'] as String?,
      bookmarkPrivate: _bool(map['bookmark_private']),
      bookmarkRec: _bool(map['bookmark_rec']),
      bookmarkCollections: map['bookmark_collections'] as String?,
      bookmarkNotes: map['bookmark_notes'] as String?,
      bookmarkedAt: _date(map['bookmark_created_at']),
      bookmarkTagsAo3: map['bookmark_tags_ao3'] as String?,
      bookmarkNotesAo3: map['bookmark_notes_ao3'] as String?,
      isMarkedForLater: _bool(map['is_marked_for_later']),
      ao3SeriesId: map['ao3_series_id'] as String?,
      hiddenAt: _date(map['hidden_at']),
      ao3FetchedAt: _date(map['ao3_fetched_at']),
      importSource: map['import_source'] as String?,
      importBatchId: _int(map['import_batch_id']),
      importBatchAt: _date(map['import_batch_at']),
      userEditedAt: _date(map['user_edited_at']),
      sampleRemoved: _bool(map['sample_removed']),
      localOverrides: _overrides(map['local_overrides']),
      authors: authors,
      tags: tags,
    );
  }
}
