# What changed

Every release is listed here, newest first. Each entry says what you can do now
that you could not do before, in plain words. The app is Fic Tracker; a story
saved in it is called a fic.

## 1.2.0 — not released yet

This release is about keeping the library safe. Everything here works on this
device; nothing is sent to AO3.

**Backup places**
- A backup can go to the app folder and to folders you choose, such as a
  Google Drive, OneDrive or Dropbox folder kept in step by its own app. Each
  place has its own number of backups to keep.
- On Windows, "Save a copy" opens a normal Save As box. On Android, the system
  file picker can save a copy to Google Drive, OneDrive, Dropbox or another
  storage app, with no sign-in inside Fic Tracker.
- After each save, the app opens the file again and compares its size and
  checksum. It shows "Saved to <place> at <time>".
- An offline or missing place fails alone: the app folder copy is kept, the
  app tries again later, and it says when a place keeps failing.
- An older backup is removed only after a new one is confirmed.
- "Restore from a file" shows the date, app version, library version and fic
  count first. The current library is copied before the restore, and a damaged
  or newer file is refused whole.
- Before the first save outside the app, a plain warning says that the file
  holds notes and reading history, and offers a password.
- The health check lists every place and flags a missing one or an old backup.

**Password protection**
- Backups and `.ficsync` files can be locked with a password: AES-256-GCM, with
  a key made by PBKDF2-HMAC-SHA256. A password strength hint is shown.
- The password is never stored. A lost password cannot be recovered, and the
  app says so before you choose one.
- Opening a locked file on another device asks for the password.

**Health check**
- New checks: broken fic links, empty titles, odd tag names, missing saved
  files, and a sync that did not finish.
- A safe fix has a button and a preview. A fix never deletes a bookmark, a note
  or a saved file.

**Activity log**
- A searchable list of backups, restores, sync files, imports, bulk changes and
  their times, kept on this device only.
- A change can be undone from the list where the old values are known.
- The bug report export leaves out fic titles and notes.

**Safe mode**
- Opens the app with syncing, background work, automatic downloads and add-ons
  off. A backup can be restored from there.
- Offered after two starts in a row that did not finish.

## 1.1.0 — 12 December 2026

This release is about making the app yours, and about trust: a demo library,
theme files, more than one library, and a cleaner project.

**Share themes**
- You can save a theme as a file and send it to a friend.
- You can open a theme file a friend sent you. You see a preview first, with a
  warning when the colours are hard to read.
- A theme file is only colours and sizes. Nothing inside it runs.

**More than one library (profiles)**
- Keep more than one library on one computer or phone: one for each AO3
  account, or one for a private library.
- Each profile has its own fic, notes, settings, backups, downloads and sync
  files. One profile is open at a time, and switching takes one press.
- A profile can have a PIN of 4 to 12 digits. The app keeps a scrambled copy,
  not the digits.
- The library you already had keeps its files, so nothing moves.
- A profile you remove is put aside in a folder, not deleted.

**Demo mode**
- A made-up library of 40 fics, for a screenshot, a tutorial or a bug report.
- It opens in a folder of its own and never opens your own library.
- A label stays above every screen while it is on, so a picture cannot be
  mistaken for a real library.

**Languages**
- There is a language setting, and 3 of the 58 screens read their words from a
  list that can be translated: the help pages, the screens list and the
  language screen.
- The other 55 screens still hold English words in the program itself, about
  about 800 texts, so a translation shows only on those 3 screens for now.
  English
  is the only complete language, and the app says so. `docs/translations.md`
  shows how to add a translation.

**Windows extras (all off until you turn them on)**
- The close button can send the app to the system tray instead of closing it.
- The app can start when Windows starts.
- One hotkey opens Quick add, so a link can be saved without finding the
  window. Quick add takes an AO3 link and adds that fic to your library.

**Project quality**
- Quick add is a new box for pasting an AO3 link.
- A test now opens an old library file and checks that every fic, note, tag and
  setting survives the update.
- GitHub checks the formatting, the code and every test for each change,
  including each pull request.
- `CONTRIBUTING.md` says how to run the tests and how to add a translation.

**Safe upgrade**
- Before the app changes the format of your library, it copies the library file
  to a `migration-safety` folder in the same place.
- If a change fails, the app puts that copy back, opens the old library, and
  says so in a plain message. Your data stays as it was.
- Nothing about your AO3 bookmarks changes when the app updates.

## 1.0.0 — 11 December 2026

The first release.

- Your AO3 bookmarks in one library, with search, sort, filters and seven
  reading statuses.
- One page for each fic: notes, my rating, current chapter, dates, my own
  labels and why I dropped it.
- Sync from AO3 one page at a time, at least 5 seconds apart, with progress,
  pause and resume. Your AO3 password is never stored.
- Shelves and smart shelves, series, a duplicate finder, and a trash instead of
  a delete.
- Reading plans, related works on request, and private content notes.
- A reader for EPUB, PDF, MOBI, AZW3, HTML, TXT and DOCX, with bookmarks,
  highlights and quotes.
- Downloads from AO3, a queue for your next To Be Read fics, and a send to
  e-reader step.
- Export to CSV or Excel, and import from an old spreadsheet.
- Sync between your own devices with one file, a preview, and Undo.
- Bookmark tag editing, with a preview and Undo. Nothing else on AO3 changes.
- Themes, light and dark, 14 colours each.
- Backups, a health check, and help inside the app.
- The app looks for a new version and can install it.
