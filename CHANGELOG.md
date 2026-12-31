# What changed

Every release is listed here, newest first. Each entry says what you can do now
that you could not do before, in plain words. The app is Fic Tracker; a story
saved in it is called a fic.

## 1.6.1 — 31 December 2026

This patch fixes two Windows problems. A fresh launch with no AO3 sign-in stays
on the library instead of showing the built-in AO3 browser over it. A Back
button also returns to Home from every other page. There is no database change.

**The AO3 browser stays hidden when it should**
- Automatic sync no longer starts when no AO3 sign-in is saved. A fresh launch
  stays on the shell and shows **Sign in to sync**.
- If sign-in expires or AO3 asks for a browser check, the built-in browser stays
  hidden until you press **Fix it**. It then opens, and sync continues by
  itself.
- Blocked and rate-limited AO3 pages stop the sync with a plain message. They
  no longer open the full-screen browser, which has no close button. Nothing in
  the library is changed.
- Tests cover no automatic sync while signed out, the hidden browser during
  both **Fix it** waits, and blocked and rate-limited pages. A Windows check
  starts from a clean app data folder and asserts the browser stays hidden and
  no sync run starts.

**Windows shell Back button**
- A Back button appears in the side rail header or narrow top bar on pages
  other than Home. It returns to Home, like the Android Back action.

## 1.6.0 — 26 December 2026

Bookmark imports can now run a set number of pages at a time. The library
schema moves to version 15 by adding a skipped count to sync history; existing
libraries upgrade in place and old backups and sync files still import.

**Page-limited bookmark import**
- New **Pages per import** setting on the AO3 import screen and in Sync
  settings: 1, 2, 3, 5, 10, 20, a custom number, or All. The choice is
  remembered, can be changed before any run, and shows the page size and a
  time estimate from the number of requests and the 5-second spacing.
- A run does the normal import work (bookmark tags, notes, private and rec
  flags, work details, WIP checks; AO3 tag edits stay separate) and reads at
  most the chosen number of bookmark pages in the fixed date-bookmarked order.
  It uses the same browser, one request at a time, the same spacing, backoff
  and handling of challenge, rate-limit and sign-in pages.
- The position is saved after every page: the last AO3 bookmark reached and
  its date, the page number, the list size, the fixed sort order and the run
  date. Resuming finds the saved bookmark by ID on the saved page or the pages
  around it, overlaps one page and skips bookmarks already in the library.
- New bookmarks at the top of the list are read first and count toward the
  page amount; if the amount runs out, the unfinished top check is remembered
  and finished first next time. Removed bookmarks or a position that cannot be
  found are reported, and the app steps back without silent skips.
- Each source keeps its own saved position per profile: own bookmarks,
  another user name, a pseud, and each saved-pages import. Positions are
  included in backups, left out of sync files, and checked against the library
  after a backup restore before they are used.
- Progress shows "Pages 11 to 20 of 62 imported. 42 pages left. 1,000
  bookmarks in your library." with a progress bar, and "Import finished" at
  the end. The AO3 import screen adds **Import next 10 pages**, **Import all
  remaining**, **Start over from page 1** and **Jump to page N** with a
  warning that a jump may skip bookmarks. Starting over never deletes
  anything.
- The side rail Sync button and the Home Needs attention widget follow the
  chosen amount and show **Continue import (10 pages)** while pages remain.
- The sync report and import health keep the position, and run history keeps
  the date, pages read, bookmarks added, changed and skipped.
- **Safety:** a partial import never marks a fic as deleted, hidden, missing
  from bookmarks or possibly deleted. Missing bookmarks are checked only
  after a complete pass through every page. Partial runs do not replace a
  periodic full sync, and existing "my edits win" rules are unchanged.
- AO3 rules are unchanged: no bypassing AO3 protection, honest identification
  as Fic Tracker, the only AO3 change allowed is a confirmed bookmark tag edit,
  and bookmarks are never deleted.
- Help text, README and automated tests with made-up pages cover stopping and
  resuming, closing the app mid-run, a challenge page mid-run, shifted pages
  after new bookmarks, removed bookmarks, an amount larger than what remains,
  changing the amount, jump and start over, duplicates, private bookmarks,
  per-source positions, and that a partial run flags nothing as deleted.

## 1.5.0 — 26 December 2026

Home, simpler sync, bookmark tag tools, library layouts, reviews, reliability
work and a portable Windows copy.

**Home and the side rail**
- New Home page with 31 widgets, including Favorite tags and Fandoms. Show,
  hide, reorder and resize widgets; reset to the default layout; use compact,
  e-ink, hide-titles and one-column phone modes. Each profile keeps its own
  layout.
- Favorite tags uses your ignore list, tag groups, canonical names and
  ratings. Pin, hide, rename for display, add a tag by hand, or read "Why is
  this listed?". Original tags never change.
- Fandoms ranks by fic count, words read or average rating, marks new fandoms
  this year and respects blocked tags and spoilers.
- New app shell with a collapsible, resizable side rail that remembers its
  width. Phones get a bottom bar with a More menu and working Back. Search,
  command palette, profile switcher, pinned and recent pages are built in.
- Sync button in all states, with a menu, progress ring, closeable progress
  panel and screen-reader announcements. A short, skippable tour shows the
  rail the first time.

**Simpler sync and AO3 bookmark statuses**
- One Sync action reads bookmarks, checks followed WIPs, finds hidden or
  deleted fics, updates changes and downloads new updates when enabled.
- Connect to AO3 guide, Simple and Advanced sync settings, one plain progress
  panel, page-level resume without duplicates, and one Fix it step for expired
  sign-in or AO3 checks. Temporary errors retry with longer waits.
- Routine sync skips unchanged cached pages, with a weekly full check on by
  default.
- Sync report keeps a history, lists changes per fic with filters, shows
  import health, saves a diagnostic page without your username, and opens the
  Library filtered to changed fics.
- New Pending reading status. Import and sync set the reading status from
  your AO3 bookmark tags when a tag names one, for example Reading, Reread, To
  Be Read, On Hold, Dropped or Pending. A bookmark with no status tag and no
  choice from you in the app becomes Pending. A status from an AO3 tag wins
  over the app. A status you set by hand is kept when AO3 has no status tag.
  Older untagged fics whose status came from a removed AO3 status tag or from
  Marked for Later become Pending and open the chooser.
- After a sync, when a sync pauses, and after a bookmarks page is imported
  from the built-in browser, a pop-up asks for a status for every Pending fic.
  This also happens after a stopped or failed sync that already saved some
  fics. You must choose a status for each fic, or keep Pending, before the
  pop-up closes. You can set all of them at once. A fic you already answered
  is not asked about again.
- The status chooser has an off-by-default option to also add the chosen
  status as a tag on the original AO3 bookmark. It shows a preview first, and
  for more than one bookmark you pick one for a live test. A bookmark that
  already has a status tag on AO3 is not changed. A failed tag save stays
  Pending in Bookmark tags. Bulk Undo also puts back the status and forgets a
  status choice it made.

**Bookmark tag tools**
- Rename a bookmark tag everywhere after a preview and count of every
  affected fic. Apply only in the app, or save to AO3 with a preview, a live
  test on one bookmark, progress, Pause and Cancel. Local changes have Undo.
- Cleanup suggestions find near-duplicate tags by capital letters, spacing,
  punctuation or a small typo. Never merge without confirmation.
- Tag usage list with filters and sorting, tag presets that can be applied to
  many fics, tag history, and the activity log. AO3 changes wait until you
  confirm them. No bookmark or fic is deleted.

**Library, Bingo and WIP**
- Display options: list or cover grid, compact or roomy rows, grouping by
  fandom, author or series, and saved layouts. Sort and filters are remembered
  per Library screen.
- Quick filter bar for Unread, WIP, Downloaded, Favourites and Gone from AO3,
  and saved filters that apply in one tap.
- Cover grid draws each cover from the fic's first fandom and title letter. No
  cover art is downloaded and no AO3 logo is used. Grouping, selection,
  keyboard arrows and screen reader labels work in the grid.
- Several named Reading Bingo cards for different years, with automatic marks,
  manual overrides, templates and a Past years archive. Old cards keep their
  marks as your own marks.
- WIP Tracker can snooze, mute and mark a fic Possibly on hiatus. These marks
  stay in the app and never change AO3 status.

**Reading, reviews and challenges**
- Private reviews by category: Plot, Characters and Prose have stars and notes,
  and you can add your own categories. Category data is in reviews CSV,
  library CSV/Excel, notes export, share files, backups and sync files.
- Night mode in the reader: off, set times that can cross midnight, or follow
  the system dark mode. High contrast still wins, and sepia returns in the day.
- Custom reading challenges by number of fics, words or fics from a fandom,
  with a year, progress bar, Done! mark and a challenges CSV export.

**Shelf sharing and updates**
- Share a shelf as Markdown or HTML with a live preview. Private bookmark
  tags, ratings, reviews and notes stay out unless you tick them.
- What's new opens once after an update and can be opened again later.
- Roll back restores the pre-update backup and offers the earlier release.
  Windows does it in the app; Android shows the manual uninstall and reinstall
  steps. Test restore checks a backup in a temporary copy without touching the
  library. A performance check tries 10,000 made-up fics and deletes them.
- Errors now say what happened, what is safe and what to try next. Report a
  Problem copies a short report with no fics, notes or account details.

**Portable copy and accessibility**
- New `FicTracker-Portable.zip` keeps all data in `FicTrackerData` beside the
  app. It uses no installer, AppData entry or Windows startup entry.
- Fixed large-text layouts across the app and added automated checks for all
  30 themes, every shell page, the main dialogs and the main controls with
  screen readers. No real screen reader was tried on a device yet.

## 1.4.0 — 18 December 2026

Browser, bookmark import and safe cleanup fixes.

- **The built-in browser is one shared browser.** Sign-in, automatic import,
  page-by-page import and browser controls use the same engine. Cookies stay
  between runs, so sign-in lasts. Reset browser data clears cookies only and
  does not touch the library.
- **Browser check screen.** It shows the WebView2 runtime version on Windows,
  whether JavaScript and cookies work, and whether AO3 loads, in plain words. If
  the runtime is missing or old, the app says so and offers the official
  Microsoft download.
- **Browser controls.** Back, Forward, Reload, Stop, Home (my bookmarks page),
  Save this page, Open in my regular browser, and an address display. Windows
  also supports Alt+Left, Alt+Right, F5 and mouse back and forward. Android
  system Back and swipe go back in history first. Links outside AO3 ask before
  opening in the regular browser. Moving by hand during an import pauses it and
  asks before continuing.
- **Save this page** saves the current AO3 page as an HTML file on the device
  and warns that it contains private bookmarks.
- **Bookmarks for any AO3 user.** The username comes from the signed-in page,
  not a typed setting. If it cannot be found, the app asks you to type it and
  checks the page before saving. Pseud pages and other users' public bookmarks
  are supported and labelled as someone else's. Every page is read until the
  real last page from AO3's pagination.
- **Bookmark pages work in any AO3 skin.** Reading uses page structure only,
  including hidden sections. Bookmark tags, notes, private and rec flags stay
  separate from work tags.
- **Automatic import and safe stops.** Each page loads in the signed-in browser
  and is read from that same browser, at least 10 seconds apart. Progress shows
  the page and counts. Empty pages, Cloudflare checks, rate limits, blocks,
  sign-in pages and errors stop the import and show the browser; nothing is
  deleted, flagged or changed. A count mismatch is reported and the page is
  kept locally for diagnosis.
- **Import from saved pages.** Choose one or many pages saved with Ctrl+S,
  "Webpage, HTML only" (including from Android storage), see a preview, and
  import with the same reader. Handles page order, duplicates and non-AO3 files.
- **Sample and import cleanup.** Every new fic records its source and import
  batch. Settings has Remove sample bookmarks, Undo an import, and Find possible
  sample fics. Each shows a preview, backs up first, moves chosen fics to the
  trash with Undo, and never changes AO3. Real fics and existing fics without a
  source are never offered. Demo mode keeps its own library and is marked as
  sample data.

## 1.3.0 — 16 December 2026

Bookmark import fixes. Your library keeps every fic, note and tag it had.

- **Automatic import reads the real bookmarks address.** The app used
  `/users/me/bookmarks`, which AO3 does not know, so it stopped without a word.
  It now puts your real AO3 sign-in name in the address.
- **Automatic import uses the signed-in browser page by page.** Each bookmarks
  page is loaded in the built-in browser and the shown page is read, with the
  same one-at-a-time rule and at least 10 seconds between requests.
- The progress line shows the page number, for example "page 3 of 12", and the
  counts: bookmarks read and how many have bookmark tags.
- A stopped or failed import remembers the last finished page. The next import
  continues from the next page. Pause, resume and stop still work.
- **An empty page with a count now stops the import.** If AO3 says there are
  bookmarks but the page shows none, the app says so, changes nothing, flags no
  fic and keeps a copy of the page with personal data removed.
- **Bookmark details are kept apart from my own notes.** AO3's bookmark note,
  the date I bookmarked the work, private, rec, collections and bookmark tags
  are saved separately from the work's tags and my notes.
- **Bookmark tags stay bookmark tags everywhere.** Work tags, bookmark tags,
  filters, tappable tags, the Library, work details, exports and sync files
  keep the two apart. Extra work tags (`freeforms`) are now read too.
- **Re-importing never overwrites my bookmark tag or note edits.** If AO3 also
  changed the same bookmark, both values are shown in Settings so I can choose.
- Page-by-page import uses the same parser, the real user name and the same
  bookmark details. It shows counts for bookmarks read and with bookmark tags.
- **A sync keeps my own tags.** Labels, mood tags and trope tags no longer drop
  when a bookmarked fic is synced. A missing work date no longer erases the old
  one.
- **A stale page is not accepted as the next page.** The app checks that the
  shown page has the right AO3 user and page number, and stops if the browser
  did not finish loading.
- **Bookmark notes keep line breaks.** Text with `<br>` or separate paragraphs
  stays on separate lines. A note that says "Private Bookmark" does not make a
  public bookmark private, and a count of one bookmark is read too.
- **Page-by-page import obeys a "try again later" page.** It stops, pauses
  automatic reading until I act, and keeps my saved progress.
- **Bookmark tags stay apart in shelves, hide rules and search.** A smart shelf,
  hide rule or search block for a bookmark tag no longer matches a work tag with
  the same name. A sync-file "keep mine" choice now keeps my bookmark tags too.

## 1.2.2 — 14 December 2026

A small change to how fast the app talks to AO3. Your library, your AO3
bookmarks and your settings are not changed.

- **AO3 is asked more slowly.** The app now waits 10 seconds between two
  requests, not 5. One request is still made at a time, and "retry later" is
  still obeyed.
- A big sync takes about twice as long. That is the only change you will see.
- The text in the app, the health check and the help pages now say 10 seconds.

## 1.2.1 — 14 December 2026

A small fix for the check window that 1.2.0 added. Your library, your AO3
bookmarks and your settings are not changed.

- **Open AO3** now shows the browser on Windows and on Android. 1.2.0 asked
  for a second copy of the browser while the first copy was on screen, and a
  web view cannot be moved like that, so the window stayed empty.
- The app keeps one browser. It grows to full size for a check and goes back to
  its small corner after it, so the page and the AO3 sign-in stay as they are.
- If the area is still empty after the window opens, the app says "The browser
  did not draw its page." instead of showing nothing.

## 1.2.0 — 13 December 2026

This release is about keeping the library safe. Everything here works on this
device; nothing is sent to AO3.

**When AO3 asks for a check**
- If AO3 shows a Cloudflare check or refuses a request, the app stops at once
  and leaves your library as it was. No fic is deleted, changed or marked gone.
- The AO3 settings page says why it stopped and when it will try again. A
  block waits 15 minutes at first, then longer each time, up to 8 hours. A time
  AO3 asks for is obeyed when it is longer.
- **Open AO3** shows the same built-in browser the app reads with, so you can
  finish the check yourself. **Done, try again** ends the wait and makes one
  request. If AO3 still asks for a check, the app waits again.
- A page that was read is kept for 15 minutes, so a second look sends nothing.
- The app makes one request at a time, at least 5 seconds apart, and at most
  200 in one run. It says who it is in its User-Agent, with a link to this
  project.
- When a whole page cannot be read, **Import page by page** opens a visible
  browser and adds only what you can see, one page at a time. It saves how far
  it got.
- On Android, AO3 is read in a hidden web view that shares the app's AO3
  sign-in. On Windows it is read in WebView2 with the same sign-in.
- A one-request sample can be saved from AO3 settings for a bug report. The
  file leaves out titles, names and cookies.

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

**Highlights, notes and reviews as a file**
- Your highlights, quotes, notes and reviews can be saved as a Markdown or CSV
  file, from Settings or from one fic's page.
- Choose everything, one shelf, or one fic. Preview the file before you save
  it, then the system Save As box picks the place.
- Your notes and reviews are private: they stay out of the file until you turn
  them on.
- Nothing is sent anywhere, and Fic Tracker never posts your notes or reviews
  to AO3.

**What changed in a downloaded fic**
- When you download a newer copy, the app compares it with the copy you had:
  chapters added, changed or removed.
- A changed chapter shows the words that left, struck through, and the words
  that arrived, highlighted.
- Both files stay in your downloads folder. The older copy is never
  overwritten, and the comparison is kept on this device.

**Up next**
- A short queue of what you mean to read soon, separate from To Be Read. A fic
  is in the queue once.
- Drag a fic on the Dashboard to change the order, or move it up from its page.
  "Continue reading" opens the first fic in the queue.
- Removing a fic from the queue never touches the fic or its notes.

**Podfic player**
- Choose an audio file you already have for a fic, and play it inside the app.
- Your place is remembered about every five seconds, with a speed control and
  a sleep timer.
- Fic Tracker never downloads a podfic. The audio file is played from this
  device, and the path stays in the library, never in a sync file.

**Fandom and ship pages**
- Tap a fandom or a relationship tag on a fic to open its own page: my fics
  there, the authors I marked favourite, the numbers, how much I have read, my
  notes and reviews, and a link to AO3's page for that tag.
- A ship page follows the same rule as a filter: "A/B" and "B/A" are the same
  pairing, and "/" and "&" never mix.
- The page only reads this device. Nothing is sent anywhere.

**My tag groups**
- Make a name of your own, such as "Angst", over several tags. Pick the tags
  from your library or type a name.
- Use a group in a filter, a smart shelf, a search or a count. The group name
  finds every fic with any tag in it.
- A group never changes a tag on a fic: the tags stay exactly as AO3 wrote
  them. Rename it, change its tags, remove it, or press Undo.

**Quick actions (Ctrl+K)**
- Press Ctrl+K on Windows, or the quick-action button on Android, for one box
  over the whole app: go to the library, the Dashboard, a shelf or settings;
  find a fic, a fandom, a ship or a tag group; mark fics as read, favourite or
  add them to Up next.
- The match is forgiving: "mr" finds "Mark as read". The actions you used last
  come first.
- An action that changes fics asks you to pick them first, then offers Undo on
  the spot.

**Fics AO3 removed**
- When AO3 stops showing a fic you saved, it stays in your library. A new
  Dashboard card shows the newest ones, and "See the list" opens the whole list
  with the date it went, your place, your note, your highlights and any saved
  file.
- From the list you can open the fic, export its highlights and copy its AO3
  link. The app warns you that the link may no longer work.
- Nothing is deleted, and no bookmark is changed on AO3. If a fic comes back on
  AO3, the next sync clears the mark by itself.

**A better Dashboard**
- "On this day" shows the fics you finished on this day in an earlier year, and
  says how long ago.
- "Reading now" lists the fics in progress, the one you touched last first, with
  a progress bar.
- The chapters due this week are listed with their expected day, and an overdue
  one is marked.

**Every screen in the language file**
- Every word a screen shows now comes from `assets/i18n/en.json`, not from the
  program: titles, buttons, notes, tooltips, messages and the words beside a
  value. The file holds about 2,100 words.
- "3 fics" keeps a place for the number, so a translation can put the number
  where its own grammar needs it.
- English is still built in, so the app reads no file for it. A language that
  misses a word shows the English word. A half-finished translation is safe.
- A new tool moves new English words into the file, so the words and the file
  cannot drift apart.

**Beta versions**
- A "Beta versions" switch in Settings is off by default. When it is on, the
  update check can offer a pre-release before the main release.
- A pre-release is marked as such in the app and on GitHub, and the app says it
  may have bugs. You can switch the beta channel off at any time.
- The README download links and the automatic README update keep pointing to
  the latest stable release, never to a pre-release.

**About and privacy**
- Settings > About shows the version, the app licence, the licences of the
  packages it uses, and links to the project, releases, what changed, the issue
  forms, the translation guide, how to help, and the third-party notices. Each
  link can be copied.
- The same page has the privacy statement in plain words and opens the privacy
  page, which lists what is kept on this device and can erase it.
- Help gained two entries: "Try a pre-release" and "Version, licences and
  links".

**Tests and the project**
- New tests use made-up data for the beta channel, the About and privacy
  pages, and a restore from a chosen backup folder.
- Backups with and without a password, a missing place, a half-saved copy, the
  comparison of an old and a new copy, the health check and safe mode are all
  covered by tests that run on GitHub for every change.

**Offline dictionary**
- Select a word in the reader and choose Look up: a sheet shows its part of
  speech, meanings and an example.
- The dictionary is one file inside the app, with 11,647 common words from
  Open English WordNet 2025 (CC BY 4.0, credit shown in the sheet). A word it
  does not hold gets a plain answer, never a guess.
- A lookup never uses the network, so the word is not sent anywhere.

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
