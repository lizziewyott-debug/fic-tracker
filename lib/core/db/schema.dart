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
const int kSchemaVersion = 2;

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
///
/// Version 2 (stage 2) adds what an import from AO3 needs: bookmark details,
/// the AO3 series link, flags for works AO3 no longer shows, followed authors,
/// a sync log and a list of notices.
const List<MigrationStep> kMigrationSteps = <MigrationStep>[
  MigrationStep(2, <String>[
    'ALTER TABLE works ADD COLUMN bookmark_id TEXT',
    'ALTER TABLE works ADD COLUMN bookmark_private INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE works ADD COLUMN bookmark_rec INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE works ADD COLUMN bookmark_collections TEXT',
    'ALTER TABLE works ADD COLUMN is_marked_for_later INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE works ADD COLUMN ao3_series_id TEXT',
    'ALTER TABLE works ADD COLUMN hidden_at INTEGER',
    'ALTER TABLE works ADD COLUMN ao3_fetched_at INTEGER',
    'ALTER TABLE authors ADD COLUMN is_followed INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE authors ADD COLUMN last_checked_at INTEGER',
    'CREATE INDEX idx_authors_followed ON authors(is_followed)',
    '''
    CREATE TABLE sync_runs(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      started_at INTEGER NOT NULL,
      finished_at INTEGER,
      signed_in INTEGER NOT NULL DEFAULT 0,
      pages_read INTEGER NOT NULL DEFAULT 0,
      works_seen INTEGER NOT NULL DEFAULT 0,
      works_new INTEGER NOT NULL DEFAULT 0,
      works_changed INTEGER NOT NULL DEFAULT 0,
      works_flagged INTEGER NOT NULL DEFAULT 0,
      notices_made INTEGER NOT NULL DEFAULT 0,
      state TEXT NOT NULL DEFAULT 'running',
      error TEXT
    )
    ''',
    'CREATE INDEX idx_sync_runs_started ON sync_runs(started_at DESC)',
    '''
    CREATE TABLE notices(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      work_id INTEGER,
      author_name TEXT,
      title TEXT NOT NULL,
      detail TEXT,
      created_at INTEGER NOT NULL,
      is_read INTEGER NOT NULL DEFAULT 0
    )
    ''',
    'CREATE INDEX idx_notices_created ON notices(created_at DESC)',
  ], title: 'Stage 2: AO3 sync'),
];

/// SQL for a new database: the create statements plus every version stamp.
///
/// A brand new file never holds data, so the version steps run on it too. That
/// keeps one list of changes instead of two copies of the schema.
List<String> buildFreshSchemaStatements() {
  return <String>[
    ...kCreateStatements,
    for (final MigrationStep step in kMigrationSteps) ...step.statements,
    for (int version = 1; version <= kSchemaVersion; version++)
      'INSERT INTO schema_migrations(version, applied_at) '
          'VALUES($version, ${DateTime.now().millisecondsSinceEpoch})',
  ];
}
