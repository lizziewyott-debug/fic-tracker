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
const int kSchemaVersion = 15;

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
  MigrationStep(
      2,
      <String>[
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
      ],
      title: 'Stage 2: AO3 sync'),
  //
  // Version 3 (stage 3) adds downloads and reading: every saved copy of a work,
  // the download queue that survives closing the app, my place and my marks in
  // each story, and one fingerprint per chapter so a new copy can reveal an
  // edited or removed chapter.
  MigrationStep(
      3,
      <String>[
        '''
    CREATE TABLE downloads(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
      file_path TEXT NOT NULL,
      format TEXT NOT NULL,
      size_bytes INTEGER NOT NULL DEFAULT 0,
      sha256 TEXT,
      downloaded_at INTEGER NOT NULL,
      is_current INTEGER NOT NULL DEFAULT 1,
      chapters_at_download INTEGER,
      words_at_download INTEGER,
      note TEXT
    )
    ''',
        'CREATE INDEX idx_downloads_work ON downloads(work_id, downloaded_at DESC)',
        '''
    CREATE TABLE download_jobs(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      state TEXT NOT NULL DEFAULT 'queued',
      created_at INTEGER NOT NULL,
      started_at INTEGER,
      finished_at INTEGER,
      folder TEXT,
      formats TEXT NOT NULL,
      total INTEGER NOT NULL DEFAULT 0,
      done INTEGER NOT NULL DEFAULT 0,
      failed INTEGER NOT NULL DEFAULT 0,
      skipped INTEGER NOT NULL DEFAULT 0,
      error TEXT
    )
    ''',
        'CREATE INDEX idx_download_jobs_state ON download_jobs(state)',
        '''
    CREATE TABLE download_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      job_id INTEGER NOT NULL REFERENCES download_jobs(id) ON DELETE CASCADE,
      work_id INTEGER NOT NULL,
      format TEXT NOT NULL,
      state TEXT NOT NULL DEFAULT 'queued',
      file_path TEXT,
      error TEXT,
      updated_at INTEGER NOT NULL
    )
    ''',
        'CREATE INDEX idx_download_items_job ON download_items(job_id, state)',
        '''
    CREATE TABLE reading_positions(
      work_id INTEGER PRIMARY KEY REFERENCES works(id) ON DELETE CASCADE,
      chapter_index INTEGER NOT NULL DEFAULT 0,
      paragraph_index INTEGER NOT NULL DEFAULT 0,
      scroll_offset REAL NOT NULL DEFAULT 0,
      percent REAL NOT NULL DEFAULT 0,
      scrollable INTEGER NOT NULL DEFAULT 1,
      updated_at INTEGER NOT NULL
    )
    ''',
        '''
    CREATE TABLE reader_marks(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
      kind TEXT NOT NULL,
      chapter_index INTEGER NOT NULL DEFAULT 0,
      paragraph_index INTEGER,
      start_offset INTEGER,
      end_offset INTEGER,
      text TEXT NOT NULL,
      note TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
        'CREATE INDEX idx_reader_marks_work ON reader_marks(work_id, chapter_index)',
        'CREATE INDEX idx_reader_marks_kind ON reader_marks(kind)',
        '''
    CREATE TABLE chapter_snapshots(
      work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
      chapter_index INTEGER NOT NULL,
      title TEXT,
      words INTEGER NOT NULL DEFAULT 0,
      fingerprint TEXT NOT NULL,
      seen_at INTEGER NOT NULL,
      PRIMARY KEY(work_id, chapter_index)
    )
    ''',
      ],
      title: 'Stage 3: downloads and reader'),
  //
  // Version 4 (stage 4) remembers the fields I corrected by hand, so a sync
  // never puts AO3's value back over my own.
  MigrationStep(
      4,
      <String>[
        'ALTER TABLE works ADD COLUMN local_overrides TEXT',
      ],
      title: 'Stage 4: my corrections stay'),
  //
  // Version 5 (stage 7) adds what syncing between my devices needs: one
  // permanent id per work that both devices agree on, the last agreed state of
  // each work (so a field can be merged three ways), and a few notes about the
  // last export and import.
  MigrationStep(
      5,
      <String>[
        'ALTER TABLE works ADD COLUMN sync_id TEXT',
        'CREATE UNIQUE INDEX idx_works_sync_id ON works(sync_id)',
        '''
    CREATE TABLE sync_base(
      sync_id TEXT PRIMARY KEY,
      data TEXT NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
        '''
    CREATE TABLE sync_state(
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )
    ''',
      ],
      title: 'Stage 7: syncing between devices'),
  //
  // Version 6 (stage 8) adds bookmark tag editing: the edits I have planned
  // but not yet sent, the ones that failed and wait for me, and the history of
  // every tag change that AO3 accepted.
  MigrationStep(
      6,
      <String>[
        '''
    CREATE TABLE bookmark_tag_edits(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      bookmark_id TEXT NOT NULL,
      work_id INTEGER,
      work_title TEXT NOT NULL,
      before_tags TEXT NOT NULL,
      after_tags TEXT NOT NULL,
      state TEXT NOT NULL DEFAULT 'pending',
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      error TEXT
    )
    ''',
        'CREATE INDEX idx_bookmark_tag_edits_state ON bookmark_tag_edits(state)',
        '''
    CREATE TABLE bookmark_tag_history(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      bookmark_id TEXT NOT NULL,
      work_title TEXT NOT NULL,
      before_tags TEXT NOT NULL,
      after_tags TEXT NOT NULL,
      saved_at INTEGER NOT NULL,
      undone INTEGER NOT NULL DEFAULT 0
    )
    ''',
        'CREATE INDEX idx_bookmark_tag_history_saved ON bookmark_tag_history(saved_at DESC)',
      ],
      title: 'Stage 8: bookmark tag editing'),
  //
  // Version 7 (stages 9 and 10) adds organizing and looking back: shelves and
  // their order, smart shelves and saved searches kept as rules, the authors
  // and tags I block, my notes about authors, character names I have merged,
  // my rereads, word replacements, and a day-by-day reading record.
  MigrationStep(
      7,
      <String>[
        '''
    CREATE TABLE shelves(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      position INTEGER NOT NULL DEFAULT 0,
      filter_json TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
        '''
    CREATE TABLE shelf_works(
      shelf_id INTEGER NOT NULL REFERENCES shelves(id) ON DELETE CASCADE,
      work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
      position INTEGER NOT NULL DEFAULT 0,
      added_at INTEGER NOT NULL,
      PRIMARY KEY(shelf_id, work_id)
    )
    ''',
        '''
    CREATE TABLE saved_searches(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      filter_json TEXT NOT NULL,
      created_at INTEGER NOT NULL
    )
    ''',
        '''
    CREATE TABLE blocked_terms(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      name TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      UNIQUE(kind, name)
    )
    ''',
        '''
    CREATE TABLE author_notes(
      author_id INTEGER PRIMARY KEY REFERENCES authors(id) ON DELETE CASCADE,
      note TEXT NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
        '''
    CREATE TABLE tag_merges(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      from_name TEXT NOT NULL,
      to_name TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      UNIQUE(kind, from_name)
    )
    ''',
        '''
    CREATE TABLE rereads(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
      started_at INTEGER,
      finished_at INTEGER,
      personal_rating INTEGER,
      thoughts TEXT,
      created_at INTEGER NOT NULL
    )
    ''',
        '''
    CREATE TABLE word_replacements(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      work_id INTEGER,
      from_text TEXT NOT NULL,
      to_text TEXT NOT NULL,
      created_at INTEGER NOT NULL
    )
    ''',
        '''
    CREATE TABLE reading_events(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
      day TEXT NOT NULL,
      at INTEGER NOT NULL,
      chapters INTEGER NOT NULL DEFAULT 0,
      words INTEGER NOT NULL DEFAULT 0
    )
    ''',
        'CREATE INDEX idx_reading_events_day ON reading_events(day)',
      ],
      title: 'Stages 9 and 10: organizing and looking back'),
  //
  // Version 8 (1.1.0, finding things) adds the plain text of a saved story, so
  // the search box can look inside downloaded files. The table holds a copy of
  // words that are already on this device. It is rebuilt from the files, so it
  // is not put in a sync file.
  MigrationStep(
      8,
      <String>[
        '''
    CREATE TABLE file_text(
      work_id INTEGER PRIMARY KEY REFERENCES works(id) ON DELETE CASCADE,
      text TEXT NOT NULL,
      letter_count INTEGER NOT NULL DEFAULT 0,
      built_at INTEGER NOT NULL
    )
    ''',
      ],
      title: '1.1.0: search inside saved stories'),
  //
  // Version 9 (1.1.0, multi-select and bulk actions) adds the trash. A fic I
  // put in the trash leaves every list and can come back. The row itself stays,
  // and a bookmark is never deleted.
  MigrationStep(
      9,
      <String>[
        '''
    CREATE TABLE trash(
      work_id INTEGER PRIMARY KEY REFERENCES works(id) ON DELETE CASCADE,
      trashed_at INTEGER NOT NULL,
      note TEXT
    )
    ''',
      ],
      title: '1.1.0: the trash'),
  //
  // Version 10 (1.1.0, reading) adds a plan for one fic: the day I want to
  // finish it, and whether the plan is paused. The pace is worked out from the
  // fic itself, so it is not stored.
  MigrationStep(
      10,
      <String>[
        '''
    CREATE TABLE reading_plans(
      work_id INTEGER PRIMARY KEY REFERENCES works(id) ON DELETE CASCADE,
      target_date INTEGER NOT NULL,
      paused INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
      ],
      title: '1.1.0: reading plans'),
  //
  // Version 11 (1.2.0, reading and notes) adds the short "Up next" queue, the
  // audio file I attach to a fic, and the comparison of an old and a new copy
  // of a story. The story files themselves are kept as they always were: a new
  // download never overwrites an old one.
  MigrationStep(
      11,
      <String>[
        '''
    CREATE TABLE up_next(
      work_id INTEGER PRIMARY KEY REFERENCES works(id) ON DELETE CASCADE,
      position INTEGER NOT NULL DEFAULT 0,
      added_at INTEGER NOT NULL
    )
    ''',
        'CREATE INDEX idx_up_next_position ON up_next(position)',
        '''
    CREATE TABLE podfic(
      work_id INTEGER PRIMARY KEY REFERENCES works(id) ON DELETE CASCADE,
      file_path TEXT NOT NULL,
      title TEXT,
      position_ms INTEGER NOT NULL DEFAULT 0,
      speed REAL NOT NULL DEFAULT 1.0,
      updated_at INTEGER NOT NULL
    )
    ''',
        '''
    CREATE TABLE chapter_changes(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
      chapter_index INTEGER NOT NULL,
      kind TEXT NOT NULL,
      old_title TEXT,
      new_title TEXT,
      old_text TEXT,
      new_text TEXT,
      seen_at INTEGER NOT NULL
    )
    ''',
        'CREATE INDEX idx_chapter_changes_work ON chapter_changes(work_id)',
      ],
      title: '1.2.0: up next, podfic and changed chapters'),
  //
  // Version 12 (1.2.0, browsing) adds my own umbrella tag groups, such as
  // "Angst" covering several tags. A group never changes a tag on a fic: it
  // only lets a filter, a smart shelf, a search or a count ask for several
  // tags at once. The tags themselves stay exactly as AO3 wrote them.
  MigrationStep(
      12,
      <String>[
        '''
    CREATE TABLE tag_groups(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
        'CREATE UNIQUE INDEX idx_tag_groups_name '
            'ON tag_groups(name COLLATE NOCASE)',
        '''
    CREATE TABLE tag_group_tags(
      group_id INTEGER NOT NULL REFERENCES tag_groups(id) ON DELETE CASCADE,
      tag_name TEXT NOT NULL,
      position INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY(group_id, tag_name)
    )
    ''',
      ],
      title: '1.2.0: my tag groups'),
  //
  // Version 13 (bookmark import fixes) keeps AO3's bookmark note separate from
  // my own notes, stores the day I bookmarked the work, remembers what AO3's
  // bookmark tags and note were when I last saw them, and holds any bookmark
  // tag or note where my edit and AO3's differ so I can choose.
  MigrationStep(
      13,
      <String>[
        'ALTER TABLE works ADD COLUMN bookmark_notes TEXT',
        'ALTER TABLE works ADD COLUMN bookmark_created_at INTEGER',
        'ALTER TABLE works ADD COLUMN bookmark_tags_ao3 TEXT',
        'ALTER TABLE works ADD COLUMN bookmark_notes_ao3 TEXT',
        '''
    CREATE TABLE bookmark_conflicts(
      work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
      field TEXT NOT NULL,
      mine TEXT,
      theirs TEXT,
      created_at INTEGER NOT NULL,
      PRIMARY KEY(work_id, field)
    )
    ''',
      ],
      title: 'Bookmark details and conflicts'),
  //
  // Version 14 (sample removal and import batches) records where each fic
  // came from, which import batch added it, when I changed it, and whether a
  // sample or test fic was removed. A fic with no source is an older real fic
  // and is never treated as sample data.
  MigrationStep(
      14,
      <String>[
        'ALTER TABLE works ADD COLUMN import_source TEXT',
        'ALTER TABLE works ADD COLUMN import_batch_id INTEGER',
        'ALTER TABLE works ADD COLUMN import_batch_at INTEGER',
        'ALTER TABLE works ADD COLUMN user_edited_at INTEGER',
        'ALTER TABLE works ADD COLUMN sample_removed INTEGER NOT NULL DEFAULT 0',
        '''
    CREATE TABLE import_batches(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      started_at INTEGER,
      finished_at INTEGER,
      source TEXT,
      label TEXT,
      total INTEGER NOT NULL DEFAULT 0
    )
    ''',
        'CREATE INDEX idx_works_import_batch ON works(import_batch_id)',
        // A removal marker can arrive in a sync file. These triggers put the
        // same fic in the trash on this device, and clear it again on Undo.
        '''
    CREATE TRIGGER trg_sample_removed_after_insert
    AFTER INSERT ON works
    WHEN NEW.sample_removed = 1
    BEGIN
      INSERT OR IGNORE INTO trash(work_id, trashed_at, note)
      VALUES(NEW.id, CAST(strftime('%s', 'now') AS INTEGER) * 1000,
             'removed sample');
    END
    ''',
        '''
    CREATE TRIGGER trg_sample_removed_after_update
    AFTER UPDATE OF sample_removed ON works
    WHEN NEW.sample_removed = 1 AND OLD.sample_removed = 0
    BEGIN
      INSERT OR IGNORE INTO trash(work_id, trashed_at, note)
      VALUES(NEW.id, CAST(strftime('%s', 'now') AS INTEGER) * 1000,
             'removed sample');
    END
    ''',
        '''
    CREATE TRIGGER trg_sample_restored_after_update
    AFTER UPDATE OF sample_removed ON works
    WHEN NEW.sample_removed = 0 AND OLD.sample_removed = 1
    BEGIN
      DELETE FROM trash WHERE work_id = NEW.id;
    END
    ''',
      ],
      title: 'Import sources and sample removal'),
  //
  // Version 15 (page-limited imports) remembers how many bookmarks were
  // skipped as duplicates in a run, so the run history can show it.
  MigrationStep(
      15,
      <String>[
        'ALTER TABLE sync_runs ADD COLUMN works_skipped INTEGER NOT NULL DEFAULT 0',
      ],
      title: 'Page-limited imports'),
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
