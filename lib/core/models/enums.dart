/// Shared value types for Fic Tracker.
///
/// AO3 spelling stays in the database as it came from AO3. These enums are for
/// display, filters and stats.
library;

/// Reading status. The list and order come from MASTER_PROMPT.md.
enum ReadingStatus {
  unread('Unread'),
  toBeRead('To Be Read'),
  reading('Reading'),
  read('Read'),
  rereading('Re-reading'),
  onHold('On Hold'),
  dropped('Dropped'),
  pending('Pending');

  const ReadingStatus(this.label);

  final String label;

  /// Stable value stored in SQLite. Never change these strings.
  String get dbValue => name;

  static ReadingStatus fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    return ReadingStatus.values.firstWhere(
      (ReadingStatus s) => s.name == text,
      orElse: () => ReadingStatus.unread,
    );
  }

  /// True when the work is counted as finished in reading stats.
  bool get countsAsFinished => this == ReadingStatus.read;

  /// Statuses that mean "I am in the middle of this".
  static const Set<ReadingStatus> inProgress = <ReadingStatus>{
    ReadingStatus.reading,
    ReadingStatus.rereading,
    ReadingStatus.onHold,
  };

  /// True until I choose a status in the app for an untagged bookmark.
  bool get isPending => this == ReadingStatus.pending;
}

/// Where the work itself stands on AO3.
enum WorkStatus {
  finished('Finished'),
  wip('WIP'),
  hiatus('Hiatus'),
  deleted('Deleted'),
  unknown('Unknown');

  const WorkStatus(this.label);

  final String label;

  String get dbValue => name;

  static WorkStatus fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    return WorkStatus.values.firstWhere(
      (WorkStatus s) => s.name == text,
      orElse: () => WorkStatus.unknown,
    );
  }
}

/// File formats AO3 offers, plus the ones the reader will accept.
enum DownloadFormat {
  epub('EPUB', 'epub'),
  pdf('PDF', 'pdf'),
  mobi('MOBI', 'mobi'),
  azw3('AZW3', 'azw3'),
  html('HTML', 'html'),
  txt('TXT', 'txt'),
  docx('DOCX', 'docx'),
  other('Other', 'other');

  const DownloadFormat(this.label, this.extension);

  final String label;
  final String extension;

  String get dbValue => name;

  static DownloadFormat? fromDb(Object? value) {
    if (value == null) {
      return null;
    }
    final String text = value.toString();
    for (final DownloadFormat format in DownloadFormat.values) {
      if (format.name == text) {
        return format;
      }
    }
    return null;
  }
}

/// What a tag describes. Bookmark tags are mine; the rest come from AO3.
enum TagKind {
  fandom('Fandom'),
  relationship('Relationship'),
  character('Character'),
  category('Category'),
  freeform('Additional tag'),
  warning('Warning'),
  rating('Rating'),
  bookmark('My bookmark tag'),
  customLabel('My label'),
  mood('My mood tag'),
  trope('My trope tag');

  const TagKind(this.label);

  final String label;

  String get dbValue => name;

  static TagKind fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    return TagKind.values.firstWhere(
      (TagKind k) => k.name == text,
      orElse: () => TagKind.freeform,
    );
  }

  /// Tags that belong to the work on AO3. These are never edited by the app.
  bool get isWorkTag =>
      this != TagKind.bookmark &&
      this != TagKind.customLabel &&
      this != TagKind.mood &&
      this != TagKind.trope;
}

/// TBR priority.
enum Priority {
  high('High'),
  medium('Medium'),
  low('Low'),
  none('None');

  const Priority(this.label);

  final String label;

  String get dbValue => name;

  static Priority fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    return Priority.values.firstWhere(
      (Priority p) => p.name == text,
      orElse: () => Priority.none,
    );
  }
}

/// How often scheduled backups run.
enum BackupFrequency {
  off('Off', 0),
  daily('Every day', 1),
  weekly('Every week', 7),
  monthly('Every month', 30);

  const BackupFrequency(this.label, this.days);

  final String label;
  final int days;

  String get dbValue => name;

  static BackupFrequency fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    return BackupFrequency.values.firstWhere(
      (BackupFrequency f) => f.name == text,
      orElse: () => BackupFrequency.off,
    );
  }
}

/// Light, dark or follow the system setting.
enum ThemeBrightnessMode {
  light('Light'),
  dark('Dark'),
  system('Follow system');

  const ThemeBrightnessMode(this.label);

  final String label;

  String get dbValue => name;

  static ThemeBrightnessMode fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    return ThemeBrightnessMode.values.firstWhere(
      (ThemeBrightnessMode m) => m.name == text,
      orElse: () => ThemeBrightnessMode.system,
    );
  }
}
