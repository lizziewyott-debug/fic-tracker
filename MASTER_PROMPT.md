# Fic Tracker Master Prompt

Build an app called "Fic Tracker" for Windows and Android to track, sync, download, read and organize my Archive of Our Own (AO3) bookmarks. I may not be a developer, so explain everything in plain steps.

## HOW TO WORK

- Save this whole prompt in the project as MASTER_PROMPT.md and keep a checklist of every requirement. Re-read it before each stage.
- If a Fic Tracker project already exists, back it up, check how it's built, and recommend whether to extend it or rebuild. Don't rebuild or lose data without my OK.
- Show me your plan first. Build one stage at a time, in the order under BUILD STAGES.
- After each stage, test it, tell me how to try it, and wait for my OK.
- Say clearly if something won't work on a device or couldn't be tested. Tell me before dropping or changing a requirement.

## RULES THAT ALWAYS APPLY

AO3
- AO3 has no official API and limits traffic. Make one request at a time across the whole app, at least 5 seconds apart, and honor "retry later" responses.
- Syncing and importing are one way, AO3 to app. The only change ever allowed to my AO3 account is editing the tags on my own bookmarks when I confirm it.
- Never post kudos, comments or anything else for me.
- Never delete a bookmark, on AO3 or in my library. Build no delete or remove-bookmark action. Never delete and recreate a bookmark to edit it.
- Test AO3 parsing against saved sample pages, not repeated live requests.

My data
- All data stays on my devices unless I export or share it. No ads, analytics or hidden data sending.
- Never store my AO3 password.
- Syncing never duplicates works or overwrites tags, notes or details I've changed. Let me reset a field to AO3's version.
- Keep previous downloaded copies when a work is updated or removed. Never overwrite or delete them automatically.
- Back up before any database change, import or app update, and restore automatically if a database change fails.
- Preview bulk changes and let me undo them.
- Include all my library data in backups, exports and sync files.

Everywhere
- My library and downloaded stories work offline and without signing in.
- Stay responsive with 10,000 works. Test with made-up data.
- Match every theme, on PC, phone and tablet.
- Everything works by keyboard on Windows, and supports screen readers on both.

## TECH

- Flutter and SQLite, one shared codebase for Windows and Android.
- Windows: a double-click installer. Android: a signed, installable APK. Neither needs anything else installed.
- Use the attached "Fic Tracker icon.ico" and make a matching Android icon. If it isn't attached, create one: a rounded square in deep plum (#5B2A5E), an open book with cream pages (#FFF6EC, #F6E7D8), a pink cover edge (#E9A6B8), curved text lines on the left page (#B98FB0) and a notched gold bookmark (#F2B33D) on the right. Flat, no words or AO3 logo.

## ANDROID

- Phone and tablet layouts, touch-friendly cards instead of wide tables, swipe page turns, and a working back button.
- Background sync that respects battery limits, with a Wi-Fi only option.
- Save downloads somewhere I can find them, and ask only for needed permissions.

## SIGN-IN

- Sign in on AO3's own login page in a built-in browser window, so private bookmarks work.
- Save the session with Windows encryption or Android secure storage. Ask me to sign in again when it expires.
- Sign Out deletes the saved session.

## IMPORTING AND AUTO SYNC

- Import all bookmarks, including every page. Add a single work by pasting its link.
- Capture title, authors and author links, work link, fandoms, relationships, characters, rating, warnings, tags, summary, words, chapters (posted/total), language, complete or WIP, last updated, series, and my bookmark tags and notes.
- Handle series and external bookmarks, restricted works and adult-content warnings.
- Sync when the app opens and every 24 hours while running. Let me change the frequency or turn it off, and include "Sync Now".
- Routine syncs fetch only what's new or changed where possible. Offer a full sync to catch edits and removals.
- Keep and flag deleted or hidden works.
- Notify me of new chapters on followed WIPs and new works by followed authors.
- Run in the background with progress, pause and resume. Show last sync time, changes and errors.
- Optionally import my AO3 History and "Marked for Later" lists. Put Marked for Later works in my TBR, don't mark history works Read without asking, and tell me if AO3 history is turned off.
- Quick add: share an AO3 link from my phone's browser into my TBR. On Windows, paste or drag it in.

## STATUSES

- Reading: Unread, To Be Read, Reading, Read, Re-reading, On Hold, Dropped
- Downloaded: yes/no, format, date, file location
- Work: Finished, WIP, Hiatus, Deleted
- Also: favorite, current chapter, personal rating, date started, date finished, times read, notes, custom labels
- For dropped stories, record why and where I stopped.

## BOOKMARK TAG EDITING

- Add, rename and remove tags on one bookmark or many. Suggest tags I've used and avoid duplicates.
- Edit only my bookmark tags, not the author's work tags. Keep bookmark notes, collections, private and rec settings exactly as they are.
- Nothing is sent until I press "Save to AO3", after a before-and-after preview.
- Check the current bookmark first. If it changed since the last sync, show both versions and let me choose.
- Show progress with pause and cancel. Confirm each save. Failed or offline edits stay "Pending" until I review and retry.
- Keep tag history, with "Undo" that saves the previous tags back.
- Importing a backup or sync file never sends edits to AO3 by itself, and saved edits aren't sent again.
- Before allowing bulk edits, ask me to pick one bookmark for a live test.

## DOWNLOADS

- Use AO3's own EPUB, PDF, MOBI, AZW3 and HTML options.
- Link files I already have. Flag missing and outdated files.
- Optional auto-download of new bookmarks and updated works, and an offline queue of my next few TBR stories (I choose how many). Both off by default.
- "Mass Download" button for all bookmarks, the filtered list or selected works: choose file types and a folder, remember my choices, skip current files (with a re-download option), show file count and estimated time, allow pause, resume and cancel (even after closing), and list failures with "Retry Failed".
- Storage manager: show space used and let me clear selected files, including old copies, after confirming.
- Send to e-reader: copy to a connected Kindle or Kobo in a supported format, or explain Send to Kindle.

## READER

- Open EPUB, PDF, MOBI, AZW3, HTML, TXT and DOCX in the app. Converting behind the scenes is fine, but never change original files. Block scripts.
- If a file won't open, say why and offer another program or format.
- Chapter list, next/previous, search within a story, scroll or page view, zoom and fit-to-width for PDFs.
- Adjustable font, size, spacing and margins; app themes plus sepia.
- Accessibility: dyslexia-friendly font, high contrast and a movable reading ruler.
- Remember my exact place and update progress. Opening an Unread story marks it Reading. Ask before marking it Read.
- Bookmarks (places in a story), highlights and notes, plus a searchable quote collection linking back to each story.
- Read aloud with device voices: voice, speed, play/pause, skip, sentence highlighting, sleep timer and saved position.
- Reading time estimates from my own speed (adjustable), a focus timer and an optional bedtime reminder.
- "Previously on...": when a WIP updates, show my highlights, notes and the end of the last chapter. No AI summaries.
- Alert me when chapters I've read are edited or removed, detected when a new copy is downloaded.
- Word replacement for Y/N and other placeholders, per story or everywhere.
- Character and ship notes for each story or series.
- When I finish, remind me to leave kudos or a comment, with a link to AO3.

## SCREENS

1. Dashboard: stories and words read this year, chapters read, fandoms, currently reading, WIPs followed, % of goal, words by month, status breakdown, updates due this week
2. Library: searchable, sortable, filterable, with bulk editing, custom columns and a choice of which columns show
3. Currently Reading: chapter progress bars
4. WIP Tracker: update frequency and day, last update, next expected, overdue flag, calendar
5. TBR List: High/Medium/Low priority, who recommended it
6. Reading Goals: annual word goal (default 1,200,000), monthly table, ahead/behind pace
7. Fandom and Tag Stats: top tags per fandom. A crossover counts under each of its fandoms.
8. Reading Bingo: editable, saved 5x5 card. Default squares by row:
   - Rarepair; Under 5k; Over 100k; New-to-you fandom; Enemies to lovers
   - Fake dating; Podfic or fanart-inspired; Canon divergence AU; Found family; Five+1
   - Epistolary; Time travel/fix-it; FREE SPACE; Hurt/comfort; Recced by a friend
   - Modern AU; Soulmate AU; Finished in one sitting; Crossover; Slow burn (20+ chapters)
   - Has fanart; WIP caught up on; Historical AU; Non-English or translated; Rival fandom's big ship

## ORGANIZING AND FINDING

- Shelves with drag-and-drop ordering (a work can be on several), and smart shelves built from my rules.
- Saved searches.
- "Where was that fic?": full-text search of downloaded stories that jumps to the passage.
- "Pick My Next Read": random TBR choice filtered by fandom, length, mood, trope or time available, with "Pick Again".
- My own mood and trope tags.
- Series tracking: reading order, progress, missing works and a prompt to start the next one.
- Bookmark cleanup: list works unread for over a year and WIPs with no recent update (adjustable), for review only.
- Duplicate finder across my spreadsheet, linked files and AO3. I choose what to merge, keeping all notes and progress.
- Blocked authors and tags, and hide filters for random picks. Hiding never deletes.
- Spoiler control: optionally hide tags and summaries for unread works.
- Private notes about authors.

## TAG RULES (for display, filters and stats; original AO3 tags stay saved)

- Combine relationship tags with the same names in a different order, such as "Character A/Character B" and "Character B/Character A", including three or more.
- Keep "/" (romantic) and "&" (platonic) separate. Ignore capitalization and extra spaces.
- Combine character names only when I've marked them as the same person. Never guess, and let me merge or unmerge.
- Count each work once under a combined tag and display the most common order.
- Treat the first relationship tag as the main pairing unless I change it.

## LOOKING BACK

- Reading calendar showing what I read each day.
- Reread history with date, rating and thoughts.
- Year in Review (fandoms, ships, authors, longest read, words, stories) as a shareable image. Let me hide items first.
- Rec cards with title, author, link and my recommendation. Private notes only if I add them.
- Reading streaks and badges, which I can turn off.

## THEMES

- Light, Dark and "Follow system". In color themes the background itself is a color, with matching accents.
- Light: Blush, Sage, Sky, Lavender, Butter, Peach, Mint, Rose, Periwinkle, Seafoam, Apricot, Lilac, Sand, Coral
- Dark: Plum, Forest, Midnight Blue, Wine, Deep Teal, Cocoa, Eggplant, Moss, Navy, Crimson, Slate Blue, Espresso, Mulberry, Burnt Orange
- AO3 Light: AO3's default look (white, deep red #990000, similar fonts and tag styling). AO3 Dark: like AO3's "Reversi" skin. No AO3 logo.
- Custom themes with a readability warning; save, rename or delete them.
- Color-coded statuses, ratings and priorities that match the theme, easy to tell apart, with text labels.
- Theme picker with live previews. Keep text readable everywhere.

## EXPORTS, BACKUPS AND SPREADSHEET

- Export to CSV and Excel. Import my existing tracker spreadsheet (.xlsx).
- "Export for Google Sheets": an .xlsx with tabs for Dashboard, Story Log, Currently Reading, WIP Tracker, TBR List, Reading Goals, Fandom and Tag Stats, and Reading Bingo, keeping links, colors, formulas and charts that work in Sheets. Show me how to open it there.
- One-click backup and restore, plus scheduled backups: I choose how often, where and how many. Check each can be restored and warn me if one fails.

## SYNCING BETWEEN DEVICES

- A versioned .ficsync file, the same on both, with all library data and shared settings. Downloaded files are optional (off by default, show size first). Never include passwords, sign-in sessions, the PIN or device folder paths.
- "Export Sync File" and "Import Sync File": file picker and drag-and-drop on Windows; share sheet, file picker and direct opening on Android.
- Optional automatic cloud export (off by default) to Google Drive, OneDrive, Dropbox or another folder. On Android, check what actually works. If direct sign-in is needed, explain setup first, access only this app's files and store the sign-in securely.
- Export after changes and on close, plus "Export Now" and Wi-Fi only. Each device writes its own file and keeps 5 versions. Retry and tell me if it keeps failing.
- Offer to import a newer file from my other device. Optional auto-import still asks about conflicts.
- Merge, never replace. Match by AO3 ID and permanent IDs. Newest change wins per field, but if both devices edited the same text, let me choose. Use the most recently read position. Carry deletions of notes, shelves and the like. Importing twice changes nothing.
- Preview manual or offered imports, back up first, offer "Undo Last Import", and reject damaged or newer-version files without half-importing.

## PRIVACY, SAFETY AND HELP

- Privacy lock: PIN, fingerprint or Windows Hello where supported, auto-lock, a safe PIN reset that keeps data, and an option to hide titles and mature works in notifications.
- Trash bin: recover deleted notes, shelves and other items for 30 days.
- Keyboard shortcuts I can view and change.
- Skippable, replayable first-run tutorial and a help page for each screen.
- "Report a Problem": an error log without sign-in data, notes, titles or personal paths, which I review before sharing.

## GITHUB (open source)

- Help me set up Git and sign in. Never ask me to paste a password or token into the chat. Wait for my OK before making anything public.
- Check files and Git history. Never upload keys, passwords, tokens, sessions, my database, bookmarks, spreadsheet, stories, backups, sync files, logs or personal paths. Use only made-up sample data.
- Push to a public repository named fic-tracker with a .gitignore.
- Check the licenses of everything used, recommend a compatible one, and let me choose. Add LICENSE and third-party notices.
- README: working features, screenshots with made-up data, install and build steps, a privacy note, and a link to MASTER_PROMPT.md. If I attach my existing README.md, start from it and keep its prompt list.
- State that this is unofficial and not affiliated with AO3 or the Organization for Transformative Works.
- Add CONTRIBUTING.md and bug and feature request forms. Contributions must follow the AO3 rules above.

## RELEASES AND AUTO UPDATES

- Publish the Windows installer and signed APK under GitHub Releases with version numbers and notes.
- Check for updates on opening and daily, with "Check for Updates", "Update Now", "Later" and an off switch.
- Windows installs and restarts after I agree. Android opens the installer for me to confirm.
- Verify downloads. If an update fails, keep the current version working and my data intact.
- Sign every APK with the same key and tell me how to back it up.
- One simple command or button builds and publishes both. Keep keys in GitHub secrets, never exposed to others' pull requests.

## BUILD STAGES

1. Database, library, themes and backups, running on Windows and Android
2. Sign-in, import and auto sync
3. Downloads and reader
4. Main screens, spreadsheet import and exports
5. Windows installer and signed APK. Use these for a while before continuing.
6. GitHub and auto updates
7. Syncing between devices
8. Bookmark tag editing
9. Organizing, finding and tag rules
10. Extra reading features and looking back
11. Privacy, safety, help and final testing

Start by showing me your plan for stage 1.
