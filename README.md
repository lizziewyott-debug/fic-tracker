# Fic Tracker

Fic Tracker is an app for Windows and Android. It keeps a library of your
Archive of Our Own (AO3) bookmarks. It reads AO3 only when you ask it to. It
saves the facts you need: title, author, tags, summary, chapters, your notes
and your reading progress.

**Fic Tracker is unofficial. It is not affiliated with AO3 or the Organization
for Transformative Works (OTW).**

Your library stays on your device. There are no ads and no analytics.

## Download

[**Get the latest release**](https://github.com/lizziewyott-debug/fic-tracker/releases/latest) — Windows and Android, free.

- [Windows installer](https://github.com/lizziewyott-debug/fic-tracker/releases/latest/download/FicTracker-Setup.exe) (`.exe`)
- [Android app](https://github.com/lizziewyott-debug/fic-tracker/releases/latest/download/FicTracker.apk) (`.apk`)
- [Portable Windows zip](https://github.com/lizziewyott-debug/fic-tracker/releases/latest/download/FicTracker-Portable.zip) (`.zip`, no install, keeps your data beside the app)
- [All releases and release notes](https://github.com/lizziewyott-debug/fic-tracker/releases)

These links always point at the newest release. You never need to change them.

<!-- release-info:start -->
**Latest: v1.6.1 · 31 December 2026**

| File | Size | SHA-256 |
| --- | --- | --- |
| `FicTracker-Setup.exe` | 14,916,313 bytes (14.2 MiB) | `497e27fd41ac3619d0f20f2f7f0ded5f4ad371e787930c137a215f00a6b1ab3a` |
| `FicTracker.apk` | 81,633,341 bytes (77.9 MiB) | `1b15002533b3f79bcad4cd765af000a8303a961a868fdf85fb79847caa75db70` |
| `FicTracker-Portable.zip` | 18,608,195 bytes (17.7 MiB) | `b13c177ff47a8ed5f837a4d339b93355672a682a4272ef8145236f91d8f12482` |
<!-- release-info:end -->

**Windows:** run `FicTracker-Setup.exe`. If Windows says “Windows protected your
PC” and names an unknown publisher, this is normal for a new app that has no
paid Windows signing certificate. Press **More info**, then **Run anyway**. The
installer asks for no administrator password.

**Android:** open the `.apk` from your browser or file manager. If Android asks,
allow “Install unknown apps” for that app only. Play Protect may warn that the
app is not from Google Play; choose **Install anyway**. After that the app
updates itself from inside the app.

**Windows portable:** unzip the whole folder into a place you can write to,
such as Documents or a USB drive. Run `fic_tracker.exe` from there. There is no
installer and no administrator prompt. Your library, settings, backups and
downloads stay in the `FicTrackerData` folder next to `fic_tracker.exe`, and a
bar at the top of the app says so. Keep `portable.txt` beside `fic_tracker.exe`.
Move or remove the app by moving or deleting the whole folder. This copy does
not add anything to Program Files, AppData or Windows startup.

**Check the file:** in Windows PowerShell run
`Get-FileHash .\FicTracker-Setup.exe -Algorithm SHA256` (for the portable zip use
`Get-FileHash .\FicTracker-Portable.zip -Algorithm SHA256`). On Android or Linux
run `sha256sum FicTracker.apk`. The result must match the value in the release
notes.

Full steps, including how to update and how to keep your library: [How to
install](#how-to-install).

Fic Tracker is unofficial. There is no AO3 logo anywhere in the app or in these
files.

## What works today

**Home and the side rail**
- Home is built from widgets you can show, hide, reorder and resize, with a
  skippable tour the first time. On a phone each widget folds.
- **Favorite tags** counts your own tags and bookmark tags, with ignore list,
  synonyms, groups, pinning, hiding, renaming for display and "Why is this
  listed?". **Fandoms** ranks by fic count, words read or average rating, marks
  new fandoms this year, and respects blocked tags, spoilers and tag groups.
- On Windows and tablets a collapsible side rail can be resized by dragging and
  remembers its width. On phones there is a bottom bar with a **More** menu, and
  the system Back button returns to Home. On Windows a Back button in the side
  rail header or top bar returns to Home from every other page. Labels and focus
  order work for keyboard and screen readers.
- A **Sync** button is always near the top. It shows "Sign in to sync",
  "Complete AO3 check", "Needs attention", live progress and the last sync
  time. Tap it to start, or open its menu for Quick sync, Full sync, report and
  settings. Progress is announced to screen readers.

**My library**
- An empty library starts with three buttons: sign in to AO3, add a fic by its
  link, or try the demo library with made-up fics. No trip through Settings.
- A list of your works, with search, sort and filters.
- Cards on a phone and a wider table on a PC.
- A work page for each story: reading status, favourite, my rating, current
  chapter, dates, times read, notes, my own labels, and why I dropped it.
- Eight reading statuses: Unread, To Be Read, Reading, Read, Re-reading, On
  Hold, Dropped and Pending. Import and sync set the status from your AO3
  bookmark tags when a tag names one, for example Reading, Reread, To Be Read,
  On Hold or Dropped. A bookmark with no status tag and no choice from you in
  the app becomes Pending. After a sync, when a sync pauses, and after a
  bookmarks page is imported from the built-in browser, a pop-up asks you to
  give every Pending fic a status. This also happens after a stopped or failed
  sync that already saved some fics. You must choose a status for each fic, or
  keep Pending, before the pop-up closes. You can set all of them at once.
  A status you set by hand counts as your choice, so a later sync keeps it
  and does not ask again. Older untagged fics whose status came from a removed
  AO3 status tag or from Marked for Later become Pending and open the chooser.
  It has an option to also add the
  chosen status as a tag on the
  original AO3 bookmark. That option is off by default. When it is on, you see
  a before-and-after preview first, and for more than one bookmark you pick
  one for a live test. Only bookmark tags change; notes, collections, private
  and rec settings stay as they are.
- Work status: Finished, WIP, Hiatus, Deleted.
- Works that AO3 no longer shows stay in your library, with a flag.
- A speed test with 10,000 made-up works, so you can see the list stays quick.

**Finding and selecting**
- One search box for the whole library: titles, authors, tags, my notes, my
  quotes, my reviews, and the words inside saved stories. Each result says
  where it matched.
- An author's page reads AO3 only when I open it, one request at a time, and
  marks the fics already in my library.
- Tag groups: combine tags that name the same thing, so counts and filters
  agree. Character names are merged only when I say so.
- Tick fics on the library, the TBR list, search results, an author's page and
  a shelf. Ctrl-click, Shift-click, a long press or a mouse drag ticks them.
- Batch changes: reading status, favourite, rating, dates, shelves, my own
  labels, moods and tropes, a column, blocking, and the trash. It says what
  will change first, skips a fic that already has the value, and Undo puts the
  old values back. The last ten batches are kept in Settings.
- Merge copies of the same fic into one, with Undo. The tags and authors of
  every copy stay.
- **Library layouts:** list or cover grid. Each grid cover is drawn from the
  fic's first fandom and title letter. No cover art is downloaded and no AO3
  logo is used. Group, tick and use the arrow keys in the grid too.
- **Share a shelf** as Markdown or HTML for Tumblr or Discord, with a preview.
  Private notes, reviews and ratings stay out unless you choose to add them.

**Sync with AO3**
- Sign in on AO3's own sign-in page inside the app. Your AO3 password is never
  stored.
- **Open the AO3 browser in the app and go to your own bookmarks page before a
  sync.** Fic Tracker reads the pages shown in that browser, so the sync needs
  your bookmarks page open there to work.
- Import all bookmarks, every page. Add one work by pasting its link.
- **Pages per import:** choose 1, 2, 3, 5, 10, 20, a custom number, or All in
  AO3 settings, Import settings or Sync settings. The choice is remembered and
  can be changed before any run. Before starting, the app shows the page size
  and a time estimate from the number of requests and the 5-second spacing.
- A page-limited run reads at most that many bookmark pages, then stops
  cleanly. It saves its place after every page: the last AO3 bookmark reached
  and its date, the page number, the list size, the fixed date-bookmarked sort
  order and the run date. Resuming checks the saved page and the pages around
  it, overlaps one page and skips bookmarks already in the library by AO3
  bookmark ID. New bookmarks at the top of the list are read first, and that
  check counts toward the page amount.
- When pages remain, the side rail Sync button and the Home Needs attention
  widget show **Continue import (10 pages)** using the chosen amount. The AO3
  import screen adds **Import next 10 pages**, **Import all remaining**, **Start
  over from page 1** and **Jump to page N**, with a warning that a jump may
  skip bookmarks. Starting over never deletes anything.
- The progress line says, for example, "Pages 11 to 20 of 62 imported. 42
  pages left. 1,000 bookmarks in your library." with a progress bar, and "Import
  finished" at the end. The sync report and import health report keep the
  position, and run history keeps the date, pages read, bookmarks added,
  changed and skipped.
- **A partial import never marks a fic as deleted, hidden, missing from your
  bookmarks or possibly deleted.** Missing bookmarks are checked only after a
  complete pass through every page. Each source keeps its own saved position:
  your own bookmarks, another user name, a pseud, and each saved-pages import,
  per profile. Positions are included in backups, left out of sync files, and
  checked against the library before a restored backup uses them.
- Routine sync for new and changed works, and a full sync to catch edits and
  removals.
- **One Sync action** reads your bookmarks, checks followed WIPs, finds hidden
  or deleted fics, updates changes and downloads new updates if you turned that
  on. Other tools live under **More options**.
- A first-time **Connect to AO3** guide: sign in, confirm your name, choose
  everything or bookmarks only, then start the first sync.
- **Simple** sync settings have auto sync, how often, Wi-Fi only and download
  new updates. Everything else is under **Advanced**.
- One plain progress panel shows what is happening and the time left. Close it
  while the sync runs, or pause and cancel. A sync report keeps a history, lists
  what changed per fic with filters, shows import health, and saves a diagnostic
  page without your user name. Open the Library filtered to changed fics.
- **Page-level resume** continues from the exact bookmark or work page where a
  stopped sync paused, so pages are never duplicated or restarted.
- If sign-in expires or AO3 shows a check, one **Fix it** button opens the
  browser and continues by itself. The browser stays hidden until you press
  **Fix it**. Automatic sync does not start until an AO3 sign-in is saved.
  Blocked or rate-limited pages stop with a plain message and do not open the
  browser. Temporary errors retry with longer waits.
- Routine syncs skip unchanged cached pages; a full check runs weekly by
  default and can be turned off.
- Optional import of your AO3 History and your "Marked for Later" list.
  History works are not marked Read without your answer.
- Wi-Fi only switch.
- A notice when a followed work gets a new chapter.
- AO3 is asked for one page at a time, at least 10 seconds apart. When AO3 says
  "try again later", the app waits.

**Downloads**
- AO3's own EPUB, PDF, MOBI, AZW3 and HTML files.
- Link files you already have. Missing and outdated files are flagged.
- Auto-download of new bookmarks and updated works, off by default.
- An offline queue of your next To Be Read stories, off by default. You choose
  how many.
- "Mass Download" for all works, for the filtered list or for works you tick.
  Choose file types and a folder. Skip files you already have, or download
  them again. See the file count and the time needed. Pause, resume and cancel.
  "Retry Failed" tries the failed files again.
- A storage view: space used, and clear chosen files after you confirm. Old
  copies can be cleared too.
- Send to e-reader: copy a file to a connected Kindle or Kobo, or read how to
  use Send to Kindle.

**Reader**
- Opens EPUB, PDF, MOBI, AZW3, HTML, TXT and DOCX. Original files are never
  changed. Scripts are blocked.
- Chapter list, next and previous, search inside a story, and two views: one
  page or one chapter.
- Font, size, spacing and margins. Serif, sans, even width and OpenDyslexic.
- App themes plus sepia, and a high contrast mode.
- A reading ruler you can move.
- Your exact place is saved. Opening an Unread story marks it Reading. The app
  asks before it marks a story Read.
- Bookmarks in a story, highlights and notes, and a quote collection you can
  search.
- When you finish a story, a reminder to leave kudos or a comment, with a link
  to AO3.
- A notice in Downloads when a downloaded story was updated, so you can see
  what changed.

**Reading plans and my own notes**
- A reading plan for any fic: choose the day to finish. The app works out the
  pace from the fic's chapters or words, shows a progress bar, and says when I
  am behind. Pause it, change the day, or remove it.
- The reader asks before it marks the last chapter as Read, and Undo puts the
  old values back.
- Related fics from AO3, only when I press the button: inspirations, sequels,
  prequels, translations, podfics and remixes, with markers for what is already
  in my library.
- Private content notes of my own, such as "Sad ending", from 14 presets and
  my own words. They show on the fic, and on reading lists when I turn that on.

**Organizing**
- Shelves, and smart shelves that fill themselves from my rules.
- Pick My Next Read, with a list of fics I keep out of the pick.
- Series tracking: reading order, how far I am, and the missing parts.
- A duplicate finder, cleanup lists (unread over a year, WIPs with no recent
  update), blocked authors and tags, and private notes about authors.
- The trash: fics go there instead of being deleted, and come back from
  Settings.

**Files**
- Export to CSV, Excel or Google Sheets, with a preview before the file is
  written. My reviews export too.
- Import a spreadsheet from an old tracker. It shows every row first, and
  makes a backup. AO3's own HTML export goes in through Settings, then Import.

**Themes**
- Light and Dark, or follow the system.
- 14 light colour themes and 14 dark colour themes, each with a coloured
  background.
- AO3 Light and AO3 Dark, close to AO3's own look. No AO3 logo.
- Custom themes, with a readability warning.
- Colour-coded statuses, ratings and priorities, each with a text label.
- Theme files: send a theme to a friend as a small text file, and open one a
  friend sent you. You see a preview and a readability warning before it is
  used, and nothing in the file ever runs as code.

**Just for me**
- Language: there is a language setting, and every one of the 58 screens reads
  its words from a translation file, about 3,400 words in all. English is the
  only complete language, and the app says so. A half-finished translation is
  safe: a missing word shows in English. `docs/translations.md` shows how a
  translation is added.
- Profiles: more than one library on this device, each with its own sign-in,
  settings, backups, downloads and sync files. One is open at a time, and
  switching takes one press. A profile can have a PIN, asked for when it opens.
  The profile you already had keeps its files, so nothing moves.
- Windows extras, all off until you turn them on: the close button sends the
  app to the system tray, the app starts with Windows, and one hotkey
  (Ctrl+Alt+F to begin with) opens Quick add. On Android these are not there.
- Demo mode: a made-up library of 40 works, for screenshots, a tutorial or a
  bug report. It opens in a folder of its own and never opens your library. A
  label stays at the top while it is on, so a picture cannot be mistaken for a
  real one. It lasts until you close the app.

**Between my devices**
- One `.ficsync` file carries the whole library: every work, notes, tags, the
  reading place and shared settings.
- "Export Now" and "Import a file" in Settings, with a preview of what an
  import would change before it changes anything.
- A backup is made before every import, and "Undo last import" puts the library
  back.
- It merges, never replaces: newest change wins per field, and when both
  devices changed the same text you choose which words stay. Importing the same
  file twice changes nothing.
- A damaged file, or one from a newer Fic Tracker, is refused whole.
- No AO3 password, no AO3 session, no PIN, no folder path and no story file
  path ever goes into the file. Story files are optional, off by default.
- The newest five exports are kept. A cloud folder (Drive, OneDrive, Dropbox)
  works when you choose the folder it keeps on the device.

**Bookmark tags on AO3**
- Edit my own bookmark tags on one work or on many, with suggestions and no
  duplicates.
- A before-and-after preview. Nothing is sent until "Save to AO3".
- Only the bookmark tags change. AO3's own work tags, my notes, collections,
  private and rec settings stay exactly as they are.
- A bookmark tag that names a reading status (for example Reading, Read,
  Reread, To Be Read, On Hold or Dropped) becomes the fic's reading status on
  import and sync. Other bookmark tags do not change it.
- AO3 is asked for the current bookmark first. If it changed since the last
  sync, I see both and choose.
- For a bulk change I first try one bookmark, then decide about the rest.
- A failed edit waits as "Pending" until I send it again. Every accepted change
  has an Undo in the history.
- Rename a bookmark tag everywhere on AO3 after a preview of every affected fic,
  with the same save rules and gap between requests.
- Tag presets, cleanup suggestions, usage counts and local tag changes with
  Undo. Nothing changes on AO3 until you press "Save to AO3".

**Updates**
- Fic Tracker looks for a new version when it opens and once a day. You can
  turn this off.
- "Check for Updates", "Update Now" and "Later" are in Settings.
- The download is checked before it is used. If it is wrong or the update
  fails, the version you have keeps working and your library is not touched.
- On Windows the app closes, the installer runs, and the app starts again by
  itself. On Android the phone's own installer opens, and you confirm it.
- The check asks GitHub for the newest release and nothing else. No account is
  needed, and nothing about you or your library is sent.
- **What's new** shows plain release notes after an update, and you can open
  them again in Settings.
- **Roll back** restores the backup made before the last update, then offers the
  earlier version. Android shows the exact manual steps. **Test restore** checks
  a backup in a temporary copy and reports its counts without touching your
  library. A performance check tries 10,000 made-up fics and deletes them.
- Errors say what happened, what is safe and what to try next.
- A "Beta versions" switch is off by default. When you turn it on, the check
  can offer a pre-release before the main release. A pre-release is marked as
  such on GitHub and in the app, and it may have bugs. The switch can go back
  at any time. The download links in this README always point to the latest
  stable release, never to a pre-release.

**About and privacy**
- Settings > About shows the version, the app's licence, the licences of the
  packages it uses, and links to the project on GitHub: releases, what changed,
  the issue forms, the translation guide and how to help. Copy a link and paste
  it in your browser.
- The same page has the privacy statement in plain words and opens the privacy
  page. That page lists what is kept on this device and can erase it.

**Backups**
- One-click backup and restore.
- Scheduled backups: you choose how often, where, and how many to keep.
- Every backup is checked. The app warns you if one fails.
- A backup is made before a sync or an import.

**Bookmarks, browser and cleanup**
- One built-in browser is shared by sign-in, automatic import, page-by-page
  import and browser controls. Sign-in cookies stay between runs. A Browser
  check screen shows the runtime version, JavaScript, cookies and whether AO3
  loads. Reset browser data clears browser cookies only.
- The browser has Back, Forward, Reload, Stop, Home, Save this page, Open in my
  regular browser, and an address display. Links outside AO3 ask first.
- Automatic import reads your bookmarks from the signed-in browser page by page,
  at least 10 seconds apart. It finds your username from the signed-in page. It
  also reads pseud pages and other users' public bookmarks, labelled as someone
  else's, and stops safely on checks, limits and errors.
- Bookmark pages are read from their structure, so any AO3 skin or custom work
  skin gives the same result. Hidden sections, adult notices, restricted and
  deleted works are handled.
- Import from saved pages: save pages from a regular browser with Ctrl+S,
  "Webpage, HTML only", choose one or many files, preview, and import with the
  same reader.
- Sample and import cleanup: each fic records its source and import batch.
  Settings has Remove sample bookmarks, Undo an import and Find possible sample
  fics. Every removal has a preview, confirmation, a backup first, the trash
  and Undo. It never changes AO3 and never touches existing real fics.

## Troubleshooting

**Automatic import does not fetch my bookmarks**
- Open the AO3 browser in the app and go to your own bookmarks page, then try
  again. The sync reads the pages shown in that browser, so it needs your
  bookmarks page open there to work.
1. Open Settings > AO3 and sign in. Check that your AO3 name shows there.
2. Open Settings > AO3 > Browser check. On Windows it shows the WebView2
   runtime version. If the runtime is missing or old, use the button to get the
   official Microsoft WebView2 runtime and open Fic Tracker again.
3. Press Reset browser data only if the browser is blank, frozen or forgets your
   sign-in. It clears browser cookies and does not touch your library. Sign in
   again after it.
4. If automatic import stops on a Cloudflare check, rate limit or sign-in page,
   finish the check in the built-in browser, then press Import again. The app
   obeys AO3's "try later" wait and never tries to bypass a check.
5. If the username could not be found, type it when asked. The app loads the
   bookmarks page to check it before saving it.
6. If automatic import still does not work, save your bookmarks pages in your
   regular browser with Ctrl+S and "Webpage, HTML only", then use Settings >
   AO3 > Import from saved pages. Choose the files, check the preview and press
   Import.

**The built-in browser is blank, flickers or ignores typing**
- Open Settings > AO3 > Browser check and read the plain result.
- On Windows, install or update Microsoft WebView2 if the check asks for it.
- Reset browser data clears cookies and browser storage only. Your library is
  not changed.
- Save this page saves what you see as an HTML file for diagnosis. The file can
  contain your private bookmarks, so keep it on your device and do not share it
  publicly.

**I want to remove sample fics without touching real fics**
- Use Settings > AO3 > Sample bookmarks and import undo. It shows a preview
  and lets you untick fics. It backs up first, moves chosen fics to the trash
  and offers Undo. Old sample fics can be found with Find possible sample fics;
  nothing is selected for you. AO3 is never changed.

## What is not built yet

- Read aloud, a reading speed estimate, a focus timer, a bedtime reminder,
  "Previously on…", and character and ship notes.
- A fingerprint lock. A profile can have a PIN of 4 to 12 digits, and only a
  scrambled copy of it is kept.
- Zoom and page layout for PDFs. A PDF shows as plain text.
- Quick add from the Android share sheet. Pasting a link works on both
  platforms.
- Sync while the app is closed. Sync runs while the app is open.
- A way to follow an author, so their new fics bring a notice. The check and
  the notice exist; no screen sets an author to "followed" yet.
- Amazon's newer HuffCdic MOBI/AZW3 packing is refused with a plain message.
- The AO3 bookmark tag edit has never been run against the live site. Try one
  bookmark first.
- English is the only complete language. Other languages are welcome, and no
  other language is shipped yet, so every menu is in English today.
- The Windows tray, "start with Windows" and the hotkey are written, but they
  have not been tried on a real Windows computer yet.
- On Windows, AO3's sign-in lives in the built-in browser and is shared by all
  profiles. Separate AO3 sign-ins per profile work on Android.
- Keyboard use and screen readers are built in (focus order, labels, tooltips
  and text beside every colour), and automated checks cover contrast for all
  30 built-in themes and large-text layouts on the main screens. No screen
  reader has been tried on a real computer or phone yet. Check with yours and
  tell me what is wrong.
- Reading positions travel between devices, but story files travel only when
  you turn on "Include downloaded story files"; files from an import are put in
  a `sync-files` folder and are not linked to a work automatically.

## How to install

Get the files from the [Releases page](../../releases).

**Windows**
1. Download `fic-tracker-<version>-setup.exe`.
2. Open the file and follow the steps. It installs for the current user, so
   Windows does not ask for an administrator password.
3. Open Fic Tracker from the Start menu.

**Windows portable**
1. Download `FicTracker-Portable.zip` and unzip the whole folder somewhere you
   can write to.
2. Run `fic_tracker.exe`. Your data stays in `FicTrackerData` next to it.
3. To update, unzip a newer portable zip beside it and keep the
   `FicTrackerData` folder. To remove it, delete the whole folder.

**Android**
1. Download `fic-tracker-<version>.apk`.
2. Open the file. If Android asks, allow install from this source.
3. Open Fic Tracker.

If Android refuses the new file, the app was installed from a build signed with
a different key. Make a backup in Settings, uninstall the old app, install the
new file, then restore the backup.

## How to build from source

You need the Flutter SDK, channel `stable`, with Dart 3.4 or newer. Follow
the Flutter install steps for your computer first.

```
flutter pub get
flutter test
flutter build windows --release
flutter build apk --release
```

The Windows program is in `build\windows\x64\runner\Release`. The Android file
is `build\app\outputs\flutter-apk\app-release.apk`.

The Windows installer is built with Inno Setup from
`tool/windows/installer.iss`. The GitHub workflows do this for you.

To publish both files as a release, one command does it:

```
tool/publish.sh 0.6.0
```

It sets the version, commits, makes the tag and pushes. GitHub then builds the
signed APK and the Windows installer and puts them on the release. The signing
key lives in GitHub secrets, never in the repository.

## Privacy

- Your library, your notes and your reading places stay on your device.
- Demo mode uses a made-up library in a separate folder. It never opens or
  changes your own library.
- There is no sign-in to Fic Tracker, no ads, no analytics and no hidden
  sending of data.
- Your AO3 password is never stored. The app keeps the AO3 session only, with
  Windows encryption or Android secure storage.
- A profile's PIN is never stored. The app keeps a salted, scrambled copy; the
  digits are not written down anywhere, and a backup and a sync file skip them.
- AO3 is read one page at a time, at least 10 seconds apart. The app obeys
  "retry later".
- The app never deletes a bookmark, and never posts kudos or comments.

## Screenshots

There are no screenshots in this repository yet. When they are added, they will
show made-up sample works only, never a real library.

## The full plan

Every requirement is in [MASTER_PROMPT.md](MASTER_PROMPT.md), and
[CHECKLIST.md](CHECKLIST.md) shows what is done and what is still open.
[CHANGELOG.md](CHANGELOG.md) says in plain words what changed in each version.

## Licence

Fic Tracker is released under the MIT licence. See [LICENSE](LICENSE).
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) lists the licences of the
packages and the font it uses.
