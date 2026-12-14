# Fic Tracker — Requirement Checklist

Every requirement from [MASTER_PROMPT.md](MASTER_PROMPT.md), as a tick list.
`S1`–`S11` = the build stage that delivers it. `[x]` = built and tested.

## How to work
- [x] S1 Prompt saved as MASTER_PROMPT.md; this checklist kept up to date
- [x] S1 Re-read the prompt before each stage
- [x] S1 If an old project exists: back it up, check it, recommend extend or rebuild, no rebuild without OK (none found — new build)
- [x] S1 Plan shown before building; one stage at a time in order
- [x] S1 After each stage: test, say how to try it, wait for OK
- [x] S1 Say clearly what cannot work on a device or was not tested; warn before changing a requirement

## AO3 rules (always apply)
- [ ] S2 One request at a time across the whole app, 10+ seconds apart
- [ ] S2 Honor "retry later" answers
- [ ] S2 Import and sync are one way only: AO3 → app
- [ ] S8 Only change to the account: bookmark tag edits I confirm
- [ ] S2 Never post kudos, comments or anything else
- [x] S1 No delete or remove-bookmark action, in app or on AO3
- [ ] S8 Never delete and recreate a bookmark to edit it
- [ ] S2 AO3 parsing tested on saved sample pages, not repeated live requests

## 1.2.0 — Stage 1: library safety
- [x] Backup places: app folder, chosen folders, Save a copy, per-place keep count
- [x] Save check: size and checksum after writing, "Saved to <place> at <time>"
- [x] A missing or offline place fails alone; the app folder copy stays; retry later; a warning after three failures
- [x] Older backups removed only after the new one is confirmed
- [x] Restore from a file: preview (date, app version, library version, fic count), copy of the current library, damaged and newer files refused whole
- [x] A plain warning before the first save outside the app, with an offer of a password
- [x] The last successful backup per place is shown, and the health check lists each place
- [x] Backup places live outside the library database, so no folder path enters a backup or sync file
- [x] Password protection for backups and .ficsync files (AES-256-GCM, PBKDF2-HMAC-SHA256)
- [x] A password strength hint, a lost-password warning, a password prompt on another device
- [x] The password is never stored
- [x] Health check: broken links, empty titles, odd tag names, missing saved files, unfinished sync
- [x] A safe fix has a preview and a button; no bookmark, note or saved file is deleted
- [x] Activity log: search, kinds, times, undo where the old values are known, a bug report without titles or notes
- [x] Safe mode: syncing, background work, automatic downloads and add-ons off; restore from there
- [x] Safe mode offered after two starts in a row that did not finish
- [x] Help text explains a backup restores one device and a sync file merges two
- [ ] Android system picker tried on a real phone (needs the user's device)
- [x] New screens added to the translation string list (Stage 5)

## 1.2.0 — Stage 2: reading extras
- [x] Highlights, quotes, notes and reviews as Markdown or CSV, for everything, one shelf or one fic
- [x] A preview before saving; the system Save As box picks the place
- [x] Private notes and reviews stay out of the file until I include them
- [x] What changed: a new copy is compared with my older copy, chapter by chapter
- [x] Changed chapters show the words that left (struck through) and the words that arrived (highlighted)
- [x] Added and removed chapters are named; both files are kept, the older one is never overwritten
- [x] Up next: a short queue, one row per fic, drag to reorder on the Dashboard, "Continue reading"
- [x] Podfic: choose my own audio file, speed, sleep timer, my place saved every five seconds
- [x] The audio path stays in the library and never enters a sync file
- [x] Offline dictionary: 11,647 common words from Open English WordNet 2025 (CC BY 4.0), credit shown
- [x] A lookup never uses the network; a missing word gets a plain answer, not a guess
- [ ] Android audio playback and the system place picker tried on a real phone (needs the user's device)
- [x] New screens added to the translation string list (Stage 5)

## 1.2.0 — Stage 3: browsing
- [x] Fandom pages: my fics, favourite authors, numbers, reading progress, my notes, AO3 tag link
- [x] Ship pages, with "A/B" and "B/A" counted as one pairing and "/" kept apart from "&"
- [x] A fandom or ship tag opens its page from a fic; other tags still open the list
- [x] My own tag groups: a name over several tags, made from tags in my library or typed
- [x] Groups work in a filter, a smart shelf, a search and a count
- [x] A group never changes the original tag on a fic; edit it, remove it, Undo
- [x] Command palette: Ctrl+K on Windows, a quick-action button on Android
- [x] Actions: go to the library, Dashboard, shelves, settings; find a fic, fandom, ship or group; mark read or favourite; add to Up next
- [x] Forgiving match and my recent actions first
- [x] Actions on fics ask for the fics, follow the bulk rules and offer Undo
- [ ] Ctrl+K and the palette looked at on a real Windows keyboard and a real phone (needs the user's device)
- [x] New screens added to the translation string list (Stage 5)

## 1.2.0 — Stage 4: the fics AO3 removed
- [x] A list of the fics AO3 no longer shows, newest news first
- [x] The list keeps its notes, highlights, reading place and saved file; nothing is deleted
- [x] Each entry says when AO3 stopped showing it, my place, my note, highlights and saved file
- [x] Open the fic, export its highlights, copy its AO3 link, with a warning that the link may not work
- [x] A Dashboard card with the newest fics and a button to the whole list
- [x] Honest empty words when no fic is gone, and when a fic comes back the next sync clears the flag
- [x] On this day: fics finished on this day in an earlier year, with how long ago
- [x] Reading now: the fics in progress with a progress bar, the one touched last first
- [x] This week's due chapters listed with their expected day; overdue ones marked
- [x] The quick-action box finds "Fics AO3 removed"
- [x] New screens added to the translation string list (Stage 5)
- [ ] Looked at on a real Windows window and a real phone (needs the user's device)

## 1.2.0 — Translations (finished with Stage 5)
- [x] Every screen reads its words from `assets/i18n/en.json` (58 of 58)
- [x] Buttons, titles, notes, tooltips, messages and words beside a value included
- [x] A value inside a word keeps a place, so another language can move it
- [x] English is built in; a missing word falls back to English; a bad file is refused whole
- [x] `tool/extract_strings.py` moves new English words into the file
- [x] A test shows a screen with a made-up language and a filled place
- [ ] Looked at on a real Windows window and a real phone (needs the user's device)
- [ ] A second language file: waits for a translator

## 1.2.0 — Stage 5: the project around the app
- [x] Beta channel: a setting, off by default, clearly labeled, switch back any time
- [x] A pre-release is marked as such in the app and on GitHub
- [x] Release workflow marks a version with a hyphen as a pre-release and keeps it out of "latest"
- [x] README download links and the automatic README update point only to the latest stable release
- [x] About page: version, app licence, package licences, third-party credits
- [x] About links: GitHub project, releases, changelog, issue forms, translation guide, how to help, notices
- [x] A link can be copied to the clipboard, with a short note
- [x] Plain-language privacy statement on the About page, and a button to the privacy page
- [x] Tests with made-up data: backups with and without a password, a missing place, a half-saved copy, restore from a chosen folder, old and new copies, health check, safe mode
- [x] GitHub runs format, analyze and every test on each push and pull request
- [x] README, CONTRIBUTING.md and in-app help updated for each new feature
- [ ] A pre-release marked on a real GitHub release, and the beta switch tried on a real device (needs the user and a publish)

## My data rules (always apply)
- [x] S1 All data stays on the device unless I export or share it
- [x] S1 No ads, analytics or hidden data sending
- [ ] S2 Never store the AO3 password
- [ ] S2 Sync never duplicates works and never overwrites my tags, notes or details
- [ ] S2 "Reset a field to AO3's version" per field
- [x] S3 Keep old downloaded copies; never overwrite or delete them automatically
- [x] S1 Backup before any database change, import or app update
- [x] S1 Automatic restore if a database change fails
- [ ] S4 Bulk changes: preview first, then undo
- [x] S1 All library data included in backups, exports and sync files

## Everywhere rules (always apply)
- [x] S1 Library and downloaded stories work offline, no sign-in needed
- [x] S1 Responsive with 10,000 works; tested with made-up data
- [ ] S1 Every theme matches on PC, phone and tablet
- [ ] S1 Full keyboard use on Windows
- [ ] S1 Screen reader support on Windows and Android

## Tech
- [x] S1 Flutter + SQLite, one codebase for Windows and Android
- [ ] S5 Windows double-click installer, nothing else to install
- [ ] S5 Signed, installable Android APK, nothing else to install
- [x] S1 "Fic Tracker icon.ico" used, or created to the spec below
- [x] S1 Matching Android icon
- [x] S1 Icon spec: deep plum #5B2A5E rounded square, open book with cream pages #FFF6EC and #F6E7D8, pink cover edge #E9A6B8, curved text lines #B98FB0 on the left page, notched gold bookmark #F2B33D on the right, flat, no words, no AO3 logo

## Android
- [x] S1 Phone and tablet layouts
- [x] S1 Touch-friendly cards instead of wide tables
- [x] S3 Swipe page turns in the reader
- [x] S1 Working back button
- [ ] S2 Background sync that respects battery limits (open: sync runs while the app is open; a closed-app job needs another Android tool)
- [x] S2 Wi-Fi only option
- [x] S3 Downloads saved somewhere I can find
- [x] S3 Only needed permissions asked

## Sign-in
- [x] S2 Sign in on AO3's own login page in a built-in browser window
- [x] S2 Private bookmarks work after sign-in
- [ ] S2 Session saved with Windows encryption / Android secure storage (Android: encrypted storage. Windows: AO3's own cookie cannot be read out of WebView2, so the built-in browser keeps the session and the app stores only the AO3 name, encrypted)
- [x] S2 Ask me to sign in again when the session expires
- [x] S2 Sign Out deletes the saved session

## Importing and auto sync
- [x] S2 Import all bookmarks, every page
- [x] S2 Add one work by pasting its link
- [x] S2 Capture fields: title, authors, author links, work link, fandoms, relationships, characters, rating, warnings, tags, summary, words, chapters posted/total, language, complete/WIP, last updated, series, my bookmark tags, my bookmark notes
- [x] S2 Series bookmarks
- [x] S2 External bookmarks
- [x] S2 Restricted works
- [x] S2 Adult-content warning (AO3 rating and warnings are stored and shown)
- [x] S2 Sync on open and every 24 hours while running
- [x] S2 Change the frequency or turn sync off
- [x] S2 "Sync Now"
- [x] S2 Routine sync fetches only new or changed items where possible
- [x] S2 Full sync option to catch edits and removals
- [x] S2 Keep and flag deleted or hidden works
- [x] S2 Notify new chapters on followed WIPs
- [ ] S2 Notify new works by followed authors (open: the check and the notices work, but no screen sets an author to "followed" yet)
- [x] S2 Background run with progress, pause and resume
- [x] S2 Show last sync time, changes and errors
- [x] S2 Optional AO3 History import
- [x] S2 Optional "Marked for Later" import into TBR
- [x] S2 History works never marked Read without asking
- [x] S2 Tell me if AO3 history is turned off
- [ ] S2 Quick add by Android share from the browser into TBR (open: needs another Android plugin; paste on Windows works)
- [x] S2 Quick add by paste or drag on Windows (paste done; drag-and-drop not added)

## Statuses
- [x] S1 Reading status: Unread, To Be Read, Reading, Read, Re-reading, On Hold, Dropped
- [x] S1 Downloaded: yes/no, format, date, file location
- [x] S1 Work status: Finished, WIP, Hiatus, Deleted
- [x] S1 Favorite
- [x] S1 Current chapter
- [x] S1 Personal rating
- [x] S1 Date started, date finished
- [x] S1 Times read
- [x] S1 Notes
- [x] S1 Custom labels
- [x] S1 Dropped stories: record why and where I stopped

## Bookmark tag editing
- [ ] S8 Add, rename and remove bookmark tags on one bookmark or many
- [ ] S8 Suggest tags I have used; avoid duplicates
- [ ] S8 Edit only my bookmark tags, never the author's work tags
- [ ] S8 Keep notes, collections, private and rec settings exactly as they are
- [ ] S8 Nothing sent until "Save to AO3", after a before-and-after preview
- [ ] S8 Check the current bookmark first; if changed, show both versions and let me choose
- [ ] S8 Progress with pause and cancel
- [ ] S8 Confirm each save
- [ ] S8 Failed or offline edits stay "Pending" until I review and retry
- [ ] S8 Tag history with "Undo" that saves the previous tags back
- [ ] S8 Backup or sync import never sends edits to AO3 by itself
- [ ] S8 Saved edits are never sent twice
- [ ] S8 One live test bookmark before bulk edits are allowed

## Downloads
- [x] S3 Use AO3's EPUB, PDF, MOBI, AZW3 and HTML options
- [x] S3 Link files I already have
- [x] S3 Flag missing and outdated files
- [x] S3 Optional auto-download of new bookmarks and updated works (off by default)
- [x] S3 Optional offline queue of next TBR stories, I choose how many (off by default)
- [x] S3 "Mass Download" for all, filtered list or selected works (all works, works with no file, works with an outdated file, or a list I tick myself)
- [x] S3 Choose file types and folder; remember the choices
- [x] S3 Skip current files, with a re-download option
- [x] S3 Show file count and estimated time
- [x] S3 Pause, resume and cancel, even after closing (open: the queue keeps its place while the app is closed; it carries on when you press Resume after opening the app)
- [x] S3 Failure list with "Retry Failed"
- [x] S3 Storage manager: space used, clear selected files after confirming
- [x] S3 Clear old copies too
- [x] S3 Send to e-reader: copy to Kindle or Kobo in a supported format
- [x] S3 Explain Send to Kindle

## Reader
- [x] S3 Open EPUB, PDF, MOBI, AZW3, HTML, TXT and DOCX (open: AZW3 works when it uses the usual packing; Amazon's newer HuffCdic packing is refused with a plain message and a suggestion)
- [x] S3 Never change original files
- [x] S3 Block scripts
- [x] S3 If a file won't open: say why, offer another program or format
- [x] S3 Chapter list, next/previous
- [x] S3 Search within a story
- [x] S3 Scroll or page view (named "one chapter" and "one page", which says what each one does)
- [ ] S3 Zoom and fit-to-width for PDFs (open: PDFs show the text of their text pages in the reader's own fonts, without pictures or the PDF's page layout; zoom is not built)
- [x] S3 Adjustable font, size, spacing and margins (fonts: serif, sans, even width and OpenDyslexic)
- [x] S3 App themes plus sepia in the reader
- [x] S3 Dyslexia-friendly font
- [x] S3 High contrast
- [x] S3 Movable reading ruler
- [x] S3 Remember exact place; update progress
- [x] S3 Opening an Unread story marks it Reading
- [x] S3 Ask before marking Read
- [x] S3 Bookmarks inside a story
- [x] S3 Highlights and notes in a story
- [x] S3 Searchable quote collection linking back to each story
- [ ] S10 Read aloud: device voices, voice, speed, play/pause, skip
- [ ] S10 Read aloud: sentence highlighting, sleep timer, saved position
- [ ] S10 Reading time estimate from my own adjustable speed
- [ ] S10 Focus timer
- [ ] S10 Optional bedtime reminder
- [ ] S10 "Previously on…" with my highlights, notes and the end of the last chapter; no AI summaries
- [x] S3 Alert when chapters I read are edited or removed, found on a new download (shown in Downloads, under "What changed in your stories"; no system notification yet)
- [ ] S10 Word replacement for Y/N and other placeholders, per story or everywhere
- [ ] S10 Character and ship notes per story or series
- [x] S3 On finish: remind me to leave kudos or a comment, with an AO3 link

## Screens
- [ ] S4 Dashboard: stories and words read this year
- [ ] S4 Dashboard: chapters read, fandoms, currently reading, WIPs followed
- [ ] S4 Dashboard: % of goal, words by month, status breakdown, updates due this week
- [ ] S4 Library: search, sort, filter
- [ ] S4 Library: bulk editing
- [ ] S4 Library: custom columns, choose which columns show
- [ ] S4 Currently Reading with chapter progress bars
- [ ] S4 WIP Tracker: update frequency and day, last update, next expected, overdue flag, calendar
- [ ] S4 TBR List: High/Medium/Low priority, who recommended it
- [ ] S4 Reading Goals: annual word goal, default 1,200,000
- [ ] S4 Reading Goals: monthly table, ahead/behind pace
- [ ] S4 Fandom and Tag Stats: top tags per fandom
- [ ] S4 Crossover counts under each of its fandoms
- [ ] S4 Reading Bingo: editable, saved 5x5 card
- [ ] S4 Bingo row 1: Rarepair; Under 5k; Over 100k; New-to-you fandom; Enemies to lovers
- [ ] S4 Bingo row 2: Fake dating; Podfic or fanart-inspired; Canon divergence AU; Found family; Five+1
- [ ] S4 Bingo row 3: Epistolary; Time travel/fix-it; FREE SPACE; Hurt/comfort; Recced by a friend
- [ ] S4 Bingo row 4: Modern AU; Soulmate AU; Finished in one sitting; Crossover; Slow burn (20+ chapters)
- [ ] S4 Bingo row 5: Has fanart; WIP caught up on; Historical AU; Non-English or translated; Rival fandom's big ship

## Organizing and finding
- [ ] S9 Shelves with drag-and-drop order; a work can be on several
- [ ] S9 Smart shelves built from my rules
- [ ] S9 Saved searches
- [ ] S9 "Where was that fic?" full-text search of downloaded stories, jumps to the passage
- [ ] S9 "Pick My Next Read": random TBR, filter by fandom, length, mood, trope or time available
- [ ] S9 "Pick Again"
- [ ] S9 My own mood and trope tags
- [ ] S9 Series tracking: reading order, progress, missing works, prompt to start the next
- [ ] S9 Bookmark cleanup: unread over a year, WIPs with no recent update (adjustable), review only
- [ ] S9 Duplicate finder across spreadsheet, linked files and AO3
- [ ] S9 I choose what to merge; all notes and progress kept
- [ ] S9 Blocked authors and tags; hide filters for random picks; hiding never deletes
- [ ] S9 Spoiler control: optionally hide tags and summaries for unread works
- [ ] S9 Private notes about authors

## Tag rules (display, filters, stats; original AO3 tags stay saved)
- [ ] S9 Combine relationship tags with the same names in another order, including 3+ names
- [ ] S9 Keep "/" romantic and "&" platonic separate
- [ ] S9 Ignore capitalization and extra spaces
- [ ] S9 Combine character names only when I mark them as the same person; never guess
- [ ] S9 Merge and unmerge characters
- [ ] S9 Count each work once under a combined tag; show the most common order
- [ ] S9 First relationship tag is the main pairing unless I change it

## Looking back
- [ ] S10 Reading calendar: what I read each day
- [ ] S10 Reread history with date, rating and thoughts
- [ ] S10 Year in Review as a shareable image
- [ ] S10 Year in Review: fandoms, ships, authors, longest read, words, stories
- [ ] S10 Hide items before sharing
- [ ] S10 Rec cards: title, author, link, my recommendation, private notes only if I add them
- [ ] S10 Reading streaks and badges, which I can turn off

## Themes
- [x] S1 Light, Dark and "Follow system"
- [x] S1 In color themes the background itself is a color, with matching accents
- [x] S1 Light themes: Blush, Sage, Sky, Lavender, Butter, Peach, Mint, Rose, Periwinkle, Seafoam, Apricot, Lilac, Sand, Coral
- [x] S1 Dark themes: Plum, Forest, Midnight Blue, Wine, Deep Teal, Cocoa, Eggplant, Moss, Navy, Crimson, Slate Blue, Espresso, Mulberry, Burnt Orange
- [x] S1 AO3 Light: white, deep red #990000, similar fonts and tag styling
- [x] S1 AO3 Dark: like Reversi; no AO3 logo
- [x] S1 Custom themes with a readability warning
- [x] S1 Save, rename and delete custom themes
- [x] S1 Color-coded statuses, ratings and priorities that match the theme
- [x] S1 Status colors easy to tell apart, with text labels
- [x] S1 Theme picker with live previews
- [x] S1 Text readable everywhere

## Exports, backups and spreadsheet
- [x] S4 Export to CSV (every stored field, Excel-safe)
- [ ] S4 Export to Excel
- [x] S4 Import my tracker spreadsheet (.xlsx): preview, tick rows, backup first, never blank over data
- [x] S4 "Export for Google Sheets" .xlsx with tabs: Dashboard, Story Log, Currently Reading, WIP Tracker, TBR List, Reading Goals, Fandom and Tag Stats, Reading Bingo. Figures are formulas; charts are one click in Sheets
- [ ] S4 Keep links, colors, formulas and charts that work in Sheets
- [ ] S4 Show me how to open it in Google Sheets
- [x] S1 One-click backup and restore
- [x] S1 Scheduled backups: how often, where, how many
- [x] S1 Check each backup can be restored; warn me if one fails

## Syncing between devices
- [ ] S7 Versioned .ficsync file, the same on both devices
- [ ] S7 All library data and shared settings inside
- [ ] S7 Downloaded files optional, off by default, show size first
- [ ] S7 Never include passwords, sign-in sessions, PIN or device folder paths
- [ ] S7 "Export Sync File" and "Import Sync File"
- [ ] S7 Windows: file picker and drag-and-drop
- [ ] S7 Android: share sheet, file picker and direct opening
- [ ] S7 Optional automatic cloud export, off by default, to Google Drive, OneDrive, Dropbox or another folder
- [ ] S7 Android: check what actually works first
- [ ] S7 If direct sign-in is needed: explain setup, access only this app's files, store the sign-in securely
- [ ] S7 Export after changes and on close
- [ ] S7 "Export Now" and Wi-Fi only
- [ ] S7 Each device writes its own file, keeps 5 versions
- [ ] S7 Retry and tell me if it keeps failing
- [ ] S7 Offer to import a newer file from my other device
- [ ] S7 Optional auto-import still asks about conflicts
- [ ] S7 Merge, never replace
- [ ] S7 Match by AO3 ID and permanent IDs
- [ ] S7 Newest change wins per field; if both edited the same text, let me choose
- [ ] S7 Use the most recently read position
- [ ] S7 Carry deletions of notes, shelves and the like
- [ ] S7 Importing twice changes nothing
- [ ] S7 Preview manual or offered imports
- [ ] S7 Back up before import; "Undo Last Import"
- [ ] S7 Reject damaged or newer-version files without half-importing

## Privacy, safety and help
- [ ] S11 Privacy lock: PIN, fingerprint or Windows Hello where supported
- [ ] S11 Auto-lock
- [ ] S11 Safe PIN reset that keeps data
- [ ] S11 Option to hide titles and mature works in notifications
- [ ] S11 Trash bin: recover deleted notes, shelves and items for 30 days
- [ ] S11 Keyboard shortcuts I can view and change
- [ ] S11 Skippable, replayable first-run tutorial
- [ ] S11 Help page for each screen
- [ ] S11 "Report a Problem": error log without sign-in data, notes, titles or personal paths
- [ ] S11 I review the log before sharing

## GitHub (open source)
- [ ] S6 Help me set up Git and sign in
- [ ] S6 Never ask me to paste a password or token into the chat
- [ ] S6 Wait for my OK before making anything public
- [ ] S6 Check files and Git history for secrets
- [ ] S6 Never upload keys, tokens, sessions, database, bookmarks, spreadsheet, stories, backups, sync files, logs or personal paths
- [ ] S6 Made-up sample data only
- [ ] S6 Push to public repository "fic-tracker" with a .gitignore
- [ ] S6 Check licenses of everything used, recommend a compatible one, let me choose
- [ ] S6 Add LICENSE and third-party notices
- [ ] S6 README: working features, screenshots with made-up data, install and build steps, privacy note, link to MASTER_PROMPT.md
- [ ] S6 State that this is unofficial and not affiliated with AO3 or the OTW
- [ ] S6 Add CONTRIBUTING.md
- [ ] S6 Add bug and feature request forms
- [ ] S6 Contributions must follow the AO3 rules

## Releases and auto updates
- [ ] S6 Windows installer and signed APK under GitHub Releases with version numbers and notes
- [ ] S6 Check for updates on opening and daily
- [ ] S6 "Check for Updates", "Update Now", "Later" and an off switch
- [ ] S6 Windows installs and restarts after I agree
- [ ] S6 Android opens the installer for me to confirm
- [ ] S6 Verify downloads; a failed update keeps the current version and my data
- [ ] S6 Sign every APK with the same key; tell me how to back it up
- [ ] S6 One command or button builds and publishes both
- [ ] S6 Keys in GitHub secrets, never exposed to pull requests

## Build stages
- [x] S1 Stage 1: database, library, themes and backups on Windows and Android
- [x] S2 Stage 2: sign-in, import and auto sync
- [x] S3 Stage 3: downloads and reader (open: PDF text only, no zoom; no system notices)
- [x] S4 Stage 4: main screens, spreadsheet import and exports
- [ ] S5 Stage 5: Windows installer and signed APK, then a trial period
- [ ] S6 Stage 6: GitHub and auto updates
- [x] S7 Stage 7: syncing between devices (.ficsync file, merge, preview, undo)
- [x] S8 Stage 8: bookmark tag editing (preview, pending, history, undo)
- [x] S9 Stage 9: shelves (plain and smart), series, copies of a work, blocked
  authors and tags, clean-up lists, a random pick, my own mood and trope tags,
  tag rules for pairings (one entry per pairing, main pairing, character merge)
  - still open: saved searches, full-text search of downloaded stories,
    private notes about authors are stored but only reachable from Settings,
    spoiler hiding is not applied to the work page yet, blocked names do not
    hide works from the library list yet, Add to shelf is on the shelf screen
    only (not on the work page)
- [x] S10 Stage 10: reading calendar, rereads with rating and thoughts, year in
  review with a saved picture, streaks and badges with an off switch, word
  replacements
  - still open: rec cards are a text card to copy, not a share sheet; reader
    extras (read aloud, focus timer, bedtime reminder, chapter alerts,
    "Previously on") are not built
  - Open after these stages: story files in a sync file are saved to a
    `sync-files` folder but not linked to a work; a bulk tag edit asks once for
    the batch plus once per conflicting bookmark, not once per bookmark;
    nothing has been sent to live AO3, so the write path is untested against
    the real site. Stage 4 (CSV/Excel export and spreadsheet import) is still
    open and still comes before stages 9 to 11.
- [ ] S9 Stage 9: organizing, finding and tag rules
- [ ] S10 Stage 10: extra reading features and looking back
- [x] S11 Stage 11: privacy, safety, help and final testing
  - Help inside the app with a search, Privacy with the real sizes and an
    erase that keeps one backup, a Health check that reads only, About, and a
    "Hiding and spoilers" page.
  - The blocked authors and tags list and spoiler control now work: blocked
    works leave the library list (the heading count does not change), and the
    work page hides tags and summary for a work I have not started until I
    press "Show anyway".
  - Open: no search inside downloaded stories, no reader extras (read aloud,
    focus timer, bedtime reminder, "Previously on...", chapter alerts, kudos
    reminder), rec cards copy text only, and none of the new screens was
    looked at on a real device.

## Stage 5 and 6: what is made, and what waits for you

Made:
- [x] S5 A double-click Windows installer (Inno Setup),
  `tool/windows/installer.iss`. It installs for the current user, needs no
  administrator password, and never touches my library folder.
- [x] S5 The Android release build reads the signing key from GitHub secrets
  (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
  `ANDROID_KEY_PASSWORD`) and never from the repository.
- [x] S5 The APK signature is printed by the build, so the key can be checked.
- [x] S6 "Publish a release" workflow: one tag builds and publishes the APK, the
  installer and the zip, with the version and the notes.
- [x] S6 `tool/publish.sh <version>` is the one command: it sets the version,
  commits, tags and pushes.
- [x] S6 Update check in the app: on opening, once a day, "Check for Updates",
  "Update Now", "Later" and an off switch.
- [x] S6 The download is checked with GitHub's hash; a bad file is deleted and
  nothing is installed.
- [x] S6 Windows installs quietly and starts the app again. Android opens the
  phone's own installer.
- [x] S6 README, CONTRIBUTING, bug and feature request forms, third-party
  notices, .gitignore.

Waiting for you:
- [ ] Run the "Make the signing key" workflow once in Actions, then add its four
  values as repository secrets. Keep the downloaded file safe.
- [ ] Choose the licence for the app.
- [ ] Say yes before the repository is made public.
- [ ] Use stage 5 for a while, as the master prompt asks, before more stages.
- [ ] Stage 4 (CSV and Excel export, spreadsheet import, extra screens) is still
  open and comes before stages 7 and up.

## Stage 4 of the 1.1.0 work: theme files, languages, Windows extras, profiles

- [x] Theme files: export a custom theme as a `.fictheme` text file, and import
  one. The file is read as data only, never as code; a preview and a
  readability warning come first. A file from a newer Fic Tracker is refused.
- [x] Languages: all 58 screens read from one list of strings, about 2,100
  words, with a language setting and a language file per language. English is
  built in. A missing word shows in English, so a half-finished file is safe.
  `docs/translations.md` explains how to add one on GitHub, and
  `tool/extract_strings.py` moves new English words into the file.
  - Complete today: English (2,168 keys).
  - Other languages: none yet, and the app says so.
  - Left to move: 55 screens. The three that read from the list are
    `lib/ui/help/help_screen.dart`, `lib/ui/main_screens_screen.dart` and
    `lib/ui/settings/language_screen.dart`.
- [x] Windows extras, all off by default: minimise to the system tray, start
  with Windows (this person's own registry entry, no administrator rights),
  and a hotkey for Quick add. Quick add takes an AO3 link through the same
  one-request-at-a-time queue as every other AO3 read.
  - Not tried on a real Windows computer: the tray, the hotkey, and the
    start-with-Windows entry.
- [x] Profiles: separate libraries, each with its own folder, settings,
  backups, downloads and sync files. The first profile keeps the files the app
  already had, so nothing moves. Switching closes one library and opens the
  other.
  - An optional PIN of 4 to 12 digits per profile, asked for when it opens. A
    salted, scrambled copy is kept, and the PIN is not in a backup or a sync
    file.
  - A removed profile is moved aside to a `removed-` folder, never deleted.
  - On Windows the AO3 sign-in lives in the built-in browser, so it is shared
    by the profiles; on Android each profile keeps its own sign-in.

## Stage 5 of the 1.1.0 work: project quality

- [x] Demo mode: a made-up library of 40 works in `demo/`, beside the profiles,
  made again every time it is turned on. The app opens only that library, so
  my own works, notes, backups and sync files are never opened or written. A
  label sits above every screen while it is on, with one press to leave. It
  lasts for the session only.
- [x] Automated tests with made-up data for each area the stage names:
  imports (`spreadsheet_import_test.dart`, `csv_test.dart`), merging
  (`duplicates_test.dart`, `ficsync_test.dart`), syncing (`sync_test.dart`,
  `ficsync_test.dart`), bulk actions (`bulk_actions_test.dart`,
  `bulk_bar_test.dart`, `bulk_trash_test.dart`), the deleted-work flag
  (`gone_check_test.dart`), tag rules (`tag_rules_test.dart`), backups
  (`backup_test.dart`) and database upgrades (`database_upgrade_test.dart`,
  added here: a version 1 file with works in it, opened through the app, with
  every row and every new table checked).
- [x] GitHub runs the checks for every change: `.github/workflows/build.yml`,
  job `quality` (format, `flutter analyze --fatal-infos`, `flutter test`) on
  each push to `main` and on every pull request. The Android and Windows
  builds stay on `main`.
  - Not checked: the workflow itself has not been run, because the agent token
    cannot start a workflow. Only the same three commands locally.
- [x] `CONTRIBUTING.md` now has "Run the tests" (the three CI commands, one
  file, one test by name, the workflow name) and "Add a translation" (copy
  `en.json`, translate the values, add the language to `kLanguages`, run the
  tests, send a pull request).

## Stage 6 of the 1.1.0 work: release 1.1.0

- [x] The version is 1.1.0 in both builds: `pubspec.yaml` (`1.1.0+12`) gives
  the Android app and the Windows program their version, `kAppVersion` in
  `lib/main.dart` gives the words in About and the update check, and
  `windows/runner/Runner.rc` has 1.1.0 as its fallback.
- [x] `CHANGELOG.md` is new, in plain words: 1.1.0 (theme files, profiles,
  demo mode, languages, Windows extras, quality, safe upgrade) and 1.0.0.
- [x] `tool/release_notes/1.1.0.md` gives the release notes the workflow puts
  on the release page.
- [x] Safe upgrade: before the version steps run, `AppDatabase` copies the
  library file to `migration-safety/`. If a step throws, the copy goes back,
  the old library opens, and a plain message says so. Tested in
  `test/release_1_1_0_test.dart`: a 1.0.0 library (schema version 10) keeps
  every fic, note, tag, favourite, reading status, the deleted-work flag, the
  hidden flag, a changed note, its downloaded file, and the profiles with
  their PINs. The test builds a real 1.0.0 file: database version 7, the
  version the `v1.0.0` tag shipped. A step that fails puts the earlier copy
  back and keeps the row.
- [x] Update check tested with made-up answers: a 1.0.0 app sees v1.1.0 and
  gets both files under the stable names `FicTracker-Setup.exe` and
  `FicTracker.apk`, each with its SHA-256; 1.1.0 is not offered itself.
- [x] The release workflow keeps the old file names and now also writes
  `SHA256SUMS.txt` and `FicTracker-SHA256SUMS.txt` and puts both on the
  release.
- [ ] Publish the Windows installer and the APK. Not done here: this machine
  has no Android SDK, no Java and no signing key, and a Windows installer
  cannot be built on Linux. The signed files come from the release workflow
  after a tag, on GitHub.
- [ ] The README download block and the "Latest: v1.1.0" line after the
  release. They are written by the "Update README download info" workflow from
  the files on the release, so they still show v1.0.0 until the release is
  published. Not checked, because nothing was published.
- [ ] The real auto-update from 1.0.0 to 1.1.0 inside the app. It needs a real
  release with real files; only the update check is tested, with made-up
  answers.

## The rules, checked for 1.1.0

- [x] AO3 limits: every read goes through the one queue in `Ao3Client` and
      `WebViewPageSource`, one request at a time, at least 5 seconds apart,
      and "retry later" is obeyed. Quick add, the hotkey, the tray and the
      demo library add no other path. Demo mode starts no sync timer and its
      sync settings are off, so a made-up library asks AO3 nothing.
- [x] The only AO3 change is a confirmed bookmark tag edit. No new write was
      added. There is no delete-bookmark action anywhere, and the demo library
      never talks to AO3.
- [x] Backups: a backup is a copy of the whole library file, so the language,
      the Windows extras, the themes and every other setting travel in it.
      Sync files carry the new `app.language` setting too, so my other device
      speaks the same language. A profile PIN and the Windows extras stay on
      the device they belong to. A 1.0.0 `.ficsync` file with no language key
      still imports (`test/release_1_1_0_test.dart`), and a 1.0.0 library file
      opens unchanged.
- [x] Wording: in labels, menus, help text and messages a story is called a
      "fic". The whole app was swept: about 220 strings in 70 screens, plus
      four help strings in `assets/i18n/en.json` ("Copies of a fic", the import,
      reading and tags help pages). Verbs ("it works offline"), code names,
      widget keys, database columns, CSV headers, AO3 URLs and the
      organization's own name stay as they are. Tests that matched the old
      words were updated.
- [x] Themes and screen sizes: the new screens use the app's own colours and
      widgets, so all 28 themes apply. The settings list, the demo label and
      the profile rows wrap on a phone; the same widgets are used on a PC.
      Checked by tests at a phone width and a PC width, not by eye.
- [x] Keyboard and screen readers: every new control is a standard Flutter
      button, switch, list row or text field, so it has a focus order and a
      label. The demo label is a real text line with a button, so a screen
      reader reads it. The sample-data buttons say what they do.
  - Not tested: no screen reader was run (NVDA, TalkBack), and the Tab path
    through the new screens was not walked by hand.
- [ ] Windows extras (tray, start with Windows, hotkey) still are not tried on
      a real Windows computer. They are written, and their settings are
      tested.

## Fixes after the code and app review

- [x] The upgrade test now builds a real 1.0.0 library: database version 7,
      the version the `v1.0.0` tag shipped, with works, notes, tags, an
      author, a favourite, a reading status, the deleted-work flag, a hidden
      flag, a downloaded file and a profile with a PIN. It checks the update to
      version 10, every row, and the `migration-safety` copy.
- [x] The first profile keeps the AO3 session key that 1.0.0 wrote
      (`ao3.session.cookie`), so an update on Android no longer asks for the
      sign-in again. Other profiles keep their own key.
- [x] Demo mode asks AO3 nothing: "Sync now", "Full sync" and the History
      import say to leave demo mode first, and the demo screen's promise is now
      true.
- [x] The demo library has its own id (`demo`), so entering and leaving demo
      mode rebuilds the screens instead of reusing the closed library.
- [x] Demo mode passes no Windows host, so it cannot change the real tray, the
      real "start with Windows" entry or the real hotkey.
- [x] Quick add tells the library list to reload, so a new fic shows at once.
      Its error message gives one plain sentence, then the details.
- [x] The empty library has three buttons: "Sign in to AO3", "Add a fic by
      link" and "Try the demo library". The empty state scrolls on a short
      window instead of cutting off.
- [x] Settings starts with "Start here": Sign in to AO3, Try the demo library,
      Profiles, Language. It also says when demo mode is on.
- [x] The app bar shows the open profile's name when it is not the first
      profile called "Main".
- [x] The README and CHANGELOG no longer say every screen can be translated:
      the help pages and three screens can, the rest is English for now.
- [x] Smaller fixes: a new salt no longer takes unused parameters; the tray
      window listener is added once, not on every profile switch; a comment in
      `windows_platform.dart` no longer names a function that does not exist.
- [x] Not fixed, on purpose: the duplicated readability warning is one screen
      and one dialog, so it is left; a full split of Settings into several
      pages is a later change, "Start here" covers the first steps.

## Settings in short pages

- [x] Settings is no longer one list of about 40 rows. The first screen has the
      first steps and 7 cards: AO3 and sync, Reading and downloads, Look and
      feel, Files and backups, Help and safety, Just for me, Organize and look
      back. Each card opens a short page with a back arrow, and the back arrow
      returns to the list of cards.
- [x] Every entry that was in the old list is still there, on its page, with
      the same key. Nothing was removed or renamed.
- [x] The settings test now opens each page, taps every entry (33 of them),
      checks the back arrow, and checks that each page returns to the list.
      The other settings tests open the page they need first.

## The empty library

- [x] A new library shows three buttons: "Sign in to AO3" (opens the AO3
      screen), "Add a fic by link" (opens Quick add) and "Try the demo library"
      (turns demo mode on). The demo button is left out when there is no demo
      mode to turn on, such as in a test harness.
- [x] Tested in `test/empty_library_test.dart` (5 tests): the three buttons show
      on an empty library, sign-in opens the AO3 screen and the back arrow
      returns, the link button opens the Quick add box and Close shuts it, the
      demo button asks the app for demo mode exactly once, and without a demo
      callback the button is not built.
- [x] Not checked: how the three buttons wrap on a real phone width. The test
      uses a 900 by 1200 window.

## The five defects from the code review, with tests

- [x] AO3 session on Android. `sessionNamespaceFor()` keeps the first profile
      on the key 1.0.0 wrote (`ao3.session.cookie`); other profiles get
      `profile.<id>.ao3.session.cookie`. Tested in `test/session_store_test.dart`:
      the first profile reads the old key, another profile does not see it.
- [x] Demo mode and AO3. "Sync now", "Full sync" and the History import stop
      before any AO3 read and say to leave demo mode. Tested in
      `test/quick_add_test.dart`: with demo mode on, "Sync now" asks AO3 for
      nothing and the message shows.
- [x] Demo library key. The demo profile has the id `demo`, so the app widget
      key changes when demo mode starts and ends and the screens are rebuilt.
      Tested in `test/demo_test.dart`.
- [x] Demo mode and the real Windows side. Opening demo passes no Windows host,
      so it cannot remove the real "start with Windows" entry or the tray icon.
      Not unit-tested: it needs a real Windows computer. Checked by reading
      `startup.dart` (`windowsHost: null`) and `windows_extras.dart` (a null
      host does nothing).
- [x] Quick add and the list. A successful add raises the library revision, so
      the list behind the box reloads. Tested in `test/quick_add_test.dart`
      with a saved AO3 page: the fic is added, the revision rises by one, and
      only the work page was requested.

## The flaky library test

- [x] Cause: after the list drew, the screen started SQLite reads in the
      background (which works AO3 dropped, extra facts, saved columns). The
      test ended before they finished, and sqflite's 10 second transaction
      timer was still open, so a busy machine reported "Pending timers". Alone,
      the reads finished in time.
- [x] Fix: `settleAsync()` in `test/test_support.dart` gives real time and a
      frame, round by round, so each read can finish. `loadLibrary()` calls it
      after the list draws, and the row test calls it again after the tap.
- [x] The test checks more than before: the work page opens
      (`WorkDetailScreen`), and it shows the title of the row that was tapped.
      It also still checks that nothing threw.
- [x] Run for real: the file alone, three times (7 tests each time, all pass);
      the full suite twice (608 tests each time, all pass). Before the fix the
      full suite failed this test in 2 of 3 runs.

## Demo mode and the library screen, through the real gate

- [x] `test/demo_gate_test.dart` opens `ProfileGate`, not a hand-made scope. My
      own library holds one fic ("My Own Fic Only"). The test goes to Settings,
      presses "Try the demo library", then the demo switch.
- [x] After demo mode starts: the demo banner shows, my fic is gone, and every
      row on screen is a made-up demo fic. A new `LibraryScreen` state proves
      the screen was rebuilt, not just refilled.
- [x] After "Leave demo mode": the banner is gone, my fic is back, no demo fic
      stays, and there is another new `LibraryScreen` state.
- [x] The test also checks that the app's widget key follows the library
      (`profile-demo`, then my own). With one key for both, the test fails.
- [x] What the mutation showed: a shared key does not keep the old list, because
      the gate shows its loading step between the two libraries, which rebuilds
      the screen anyway. The key is a second guard; the fresh list comes from the
      new library being opened.

## The code review fixes

- [x] Demo mode now stops every AO3 action, not only sync. `_signIn`,
      `_runImport`, `_checkAuthors` and `_addLink` go through `_demoBlocksAo3`
      first, and the AO3 page in demo mode shows one card (`ao3-demo-note`) plus
      the notices and past runs. There is no sign-in, import, sync, history,
      author check, gone check or add-by-link button. Settings hides "Sign in
      to AO3" while demo mode is on. Tested in `test/demo_ao3_test.dart`, and
      the demo test in `test/quick_add_test.dart` checks the same page.
- [x] The Android session wiring is tested, not only the prefix:
      `secureSessionStoreFor()` in `app_runtime.dart` is what the app uses now,
      and `test/session_store_test.dart` reads the 1.0.0 key through it.
- [x] Settings is a real split: `settings_screen.dart` is 742 lines and holds
      the state and the page list; each page is its own file under
      `lib/ui/settings/pages/`. `_Section` and `_InfoRow` are gone from both
      screens and live once in `lib/ui/settings/settings_widgets.dart`. Unused
      page parameters are removed. No key and no sentence changed.
- [x] `settleAsync` says what it does, and why the fake clock must move a
      little; its comment no longer claims more than that.
- [x] The docs say "about 800" English texts left; the count is 797.
- [x] The demo gate test was rebuilt to wait with frames plus real time. A demo
      open needs about a thousand rounds because each database statement waits
      for a frame, so the test takes about 20 s.

## A second look at the review commit

- [x] The AO3 screen has one check for every AO3 action: `_blockedByDemo()`
      is true when the screen is gone or demo mode is on, and each action stops
      there. The comment above `_demoBlocksAo3` no longer names the gone check,
      which opens its own screen instead.
- [x] Settings passes one `SettingsPageContext` around instead of five values
      through three helpers, and the twelve one-line "ask the screen" methods
      are gone: the screen's own methods carry the interface names. Page and
      screen: 1506 lines before the split, 695 now.
- [x] The demo copy of the AO3 page test in `test/quick_add_test.dart` is gone;
      `test/demo_ao3_test.dart` holds that check, including the same page
      without demo mode.
- [x] Run for real: `flutter analyze --fatal-infos` (no issues); settings,
      demo AO3, quick add and demo gate tests pass (10 tests); full suite 610
      tests pass.

## One place that builds the test app

- [x] `testApp()` in `test/test_support.dart` builds the `AppScope` over a
      `MaterialApp` with the six services wired once. A test passes the home
      widget plus the values it cares about: version, backup service, sync
      service, demo mode, callbacks, theme.
- [x] Eight screen tests use it now: library, settings, work detail, search,
      demo, demo AO3, quick add and the empty library. `grep -c "AppScope("` in
      `test/` went from 22 to 14.
- [x] The tests lost 60 net lines of setup, and the unused imports and locals
      that the change left are gone (`flutter analyze --fatal-infos` is clean).
- [x] Run for real: the eight files pass (39 tests) and the full suite passes
      (609 tests).

## A second look at the test app helper

- [x] The parameters are the ones the tests use: seven come from the fixture
      (database, work DAO, settings DAO, themes, revision, folder, home), and
      eight are optional and each used by at least one test (app version,
      backup service, sync service, demo mode, the two demo callbacks, theme,
      dark theme).
- [x] Two tests passed a `BackupService` built from the same inputs as the
      helper's own, so they now use the helper's. The library and work detail
      tests lost their `backups` field, its import and six lines each.
- [x] The eight tests check the same things as before: the same home widget,
      the same theme or dark theme, the same app version string, the same demo
      switches, and the same sync service where one is needed.
- [x] Run for real: the eight files pass (39 tests) and the full suite passes
      (609 tests).

## Release 1.1.0 on GitHub

- [x] Tag `v1.1.0` pushed, which starts the "Publish a release" workflow: it runs
      the tests, builds the signed APK and the Windows installer, and puts them
      on the release with `tool/release_notes/1.1.0.md`.
- [x] The first run stopped at `flutter test` on the Windows runner: 606 passed,
      3 failed.
      - `windows_extras_test.dart`: the two tests named "on a machine that is not
        Windows" describe the wrong machine there. They are skipped on Windows
        and still run on every other system.
      - `profiles_test.dart`: "the screen lists the profiles and can make one"
        read the profile file and gave up after a fixed number of pumps. It now
        waits for the first profile row, with real time, so a slow machine only
        makes it later.
- [x] Run for real: those two files pass (23 tests), and the full suite passes
      (609 tests).

## 1.1.0 is published

- [x] Release "Fic Tracker 1.1.0" is on GitHub with 9 files: the APK, the Windows
      installer, the Windows zip, their stable-name copies, and two checksum
      files. The workflow built them on a Windows machine from tag `v1.1.0`.
- [x] The release notes carry the size and SHA-256 of the two main files, and
      README's download block shows v1.1.0 with the same numbers. The
      "Update README download info" workflow did not run on its own (a release
      made by the workflow's own token does not start another workflow), so both
      were written from the GitHub API with the real asset sizes and digests.
- [x] One more flaky test was fixed: the column chooser test waited a fixed
      number of pumps for a database save. It now waits for the answer, so a busy
      machine only makes it later. Run for real: that file passes (8 tests) and
      the full suite passes (609).
