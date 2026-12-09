/// The SQLite schema and the list of version steps.
///
/// Rules:
/// - Never edit an old step. Add a new step with a higher version.
/// - Before a step runs, the database file is copied. If the step throws, the
///   copy is put back, so no database change can leave a broken library.
library;

/// One version change.
class MigrationStep {
  const MigrationStep(this.version, this.statements, {this.title = ''});

  final int version;
  final List<String> statements;
  final String title;
}

/// The version this build expects.
const int kSchemaVersion = 1;

/// Statements for a brand new database.
const List<String> kCreateStatements = <String>[
  '''
  CREATE TABLE authors(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    ao3_url TEXT
  )
  ''',
  '''
  CREATE TABLE works(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    ao3_id TEXT UNIQUE,
    title TEXT NOT NULL,
    summary TEXT,
    work_url TEXT,
    rating TEXT,
    language TEXT,
    word_count INTEGER,
    chapters_posted INTEGER,
    chapters_total INTEGER,
    work_status TEXT NOT NULL DEFAULT 'unknown',
    last_updated INTEGER,
    is_external INTEGER NOT NULL DEFAULT 0,
    is_deleted_on_ao3 INTEGER NOT NULL DEFAULT 0,
    is_hidden INTEGER NOT NULL DEFAULT 0,
    series_name TEXT,
    series_url TEXT,
    series_position INTEGER,
    reading_status TEXT NOT NULL DEFAULT 'unread',
    is_favorite INTEGER NOT NULL DEFAULT 0,
    current_chapter INTEGER,
    personal_rating INTEGER,
    date_started INTEGER,
    date_finished INTEGER,
    times_read INTEGER NOT NULL DEFAULT 0,
    notes TEXT,
    drop_reason TEXT,
    dropped_at_chapter TEXT,
    tbr_priority TEXT NOT NULL DEFAULT 'none',
    recommended_by TEXT,
    is_downloaded INTEGER NOT NULL DEFAULT 0,
    download_format TEXT,
    downloaded_at INTEGER,
    file_path TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    last_synced_at INTEGER
  )
  ''',
  'CREATE INDEX idx_works_title ON works(title COLLATE NOCASE)',
  'CREATE INDEX idx_works_ao3_id ON works(ao3_id)',
  'CREATE INDEX idx_works_reading_status ON works(reading_status)',
  'CREATE INDEX idx_works_updated ON works(updated_at)',
  'CREATE INDEX idx_works_word_count ON works(word_count)',
  '''
  CREATE TABLE work_authors(
    work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
    author_id INTEGER NOT NULL REFERENCES authors(id) ON DELETE CASCADE,
    position INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(work_id, author_id)
  )
  ''',
  'CREATE INDEX idx_work_authors_author ON work_authors(author_id)',
  '''
  CREATE TABLE tags(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    kind TEXT NOT NULL,
    UNIQUE(name, kind)
  )
  ''',
  '''
  CREATE TABLE work_tags(
    work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
    tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    position INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(work_id, tag_id)
  )
  ''',
  'CREATE INDEX idx_work_tags_tag ON work_tags(tag_id)',
  '''
  CREATE TABLE settings(
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
  )
  ''',
  '''
  CREATE TABLE backup_log(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    path TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    size_bytes INTEGER NOT NULL,
    is_verified INTEGER NOT NULL DEFAULT 0,
    note TEXT
  )
  ''',
  '''
  CREATE TABLE schema_migrations(
    version INTEGER PRIMARY KEY,
    applied_at INTEGER NOT NULL
  )
  ''',
];

/// Version steps after version 1. Keep them in version order.
const List<MigrationStep> kMigrationSteps = <MigrationStep>[];

/// SQL for a new database: the create statements plus the version stamp.
List<String> buildFreshSchemaStatements() {
  return <String>[
    ...kCreateStatements,
    'INSERT INTO schema_migrations(version, applied_at) VALUES(1, ${DateTime.now().millisecondsSinceEpoch})',
  ];
}
