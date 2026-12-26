# Contributing to Fic Tracker

Thank you for helping. Please read this page first. Fic Tracker is unofficial
and is not affiliated with AO3 or the Organization for Transformative Works.

## Report a bug

Open a bug report on the Issues page. Use the bug form. It asks for:

- the app version, shown in Settings under "About",
- Windows or Android, and the Windows or Android version,
- the steps that led to the problem,
- what you expected, and what happened.

Remove private data before you post. Do not send your library file, your notes,
story text, your sign-in details, browser cookies, or a file path with your
name in it. A short made-up example is better than a real one.

The app has a demo mode. It shows a made-up library, and it never opens your
own library. Use it for a screenshot or a bug report, so no real fic is in the
picture.

## Propose a feature

Open a feature request on the Issues page. Say what you want to do and why. If
the idea is already in [MASTER_PROMPT.md](MASTER_PROMPT.md), say which part.

## Rules every contribution must follow

These rules come from the master prompt and they are not optional:

- One request to AO3 at a time, at least 10 seconds apart, for the whole app.
- Obey AO3's "retry later" answers. Wait the time it asks for.
- Importing and syncing go one way only: AO3 to the app.
- Never delete a bookmark, on AO3 or in the library. Do not add a delete or
  remove-bookmark action. Never delete and recreate a bookmark to edit it.
- Never post kudos, comments or anything else to AO3.
- The only change ever sent to AO3 is a bookmark tag edit that the user
  confirms. Do not add any other write.
- Test AO3 parsing with saved sample pages. Do not make repeated live requests
  to AO3.
- Keep your data on the device. No ads, no analytics, no hidden sending.
- Never store the AO3 password.
- Keep old downloaded copies. Never overwrite or delete them automatically.
- Back up before a database change, import or app update, and restore the old
  copy if the change fails.
- Syncing must never overwrite a tag, a note or a detail that the user changed.

## Never commit private data

Do not commit keys, keystores, tokens, sign-in sessions, your database, your
bookmarks, story files, backups, sync files, logs, or paths with a personal
name. Use made-up sample data only. The file `.gitignore` already blocks most of
these. Check `git status` before you commit.

## Set up the project

1. Install the Flutter SDK, channel `stable`, with Dart 3.4 or newer. Follow
the Flutter steps for your computer first.
2. Get the packages:

   ```
   flutter pub get
   ```

3. Run the app on this computer:

   ```
   flutter run -d windows
   ```

   On a phone, use `flutter run -d <device>`. `flutter devices` lists them.
4. Open the folder in an editor with the Dart and Flutter plug-ins. The
   `analysis_options.yaml` file already sets the rules.

## Run the tests

GitHub runs these three commands for every change. Run them yourself before a
pull request. All three must pass.

```
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test
```

- The first command lists every file with wrong spacing. Fix it with
  `dart format lib test`.
- `flutter analyze --fatal-infos` must print "No issues found!".
- `flutter test` runs every test with made-up data. It needs no phone and no
  network. It takes about two minutes.

To run one test file:

```
flutter test test/backup_test.dart
```

To run one test in a file, use part of its name:

```
flutter test test/backup_test.dart --plain-name "restore puts back"
```

On GitHub the workflow is `.github/workflows/build.yml`, job `quality`. It runs
on each push to `main`, on every pull request, and by hand from the Actions
tab. The Android and Windows builds run on `main` only, so a pull request is
checked in about two minutes. The tests cover backups with and without a
password, a backup place that is missing and a half-saved copy, a restore from
a chosen folder, the comparison of an old and a new copy, the health check and
safe mode.

Stage 8 adds `test/stage8_*_test.dart` with made-up data for Home widgets
(including Favorite tags and Fandoms), every side rail and Sync button state,
simplified sync, tag renames, sync reports, page-level resume, rollback, test
restore, local `.ficsync` transfer, portable Windows data paths, and the
automated accessibility checks below. Keep these tests with the features they
cover. Do not replace an older test file with a new one.

## Accessibility checks

Every screen must work with no mouse:

- Reach every action with Tab, see where focus is, and activate it with Enter
  or Space. Dialogs keep focus inside until they close.
- Give buttons and icons a plain label or tooltip, and announce progress and
  results to screen readers with `Semantics` or `SemanticsService.announce`.
- Use only the theme colours from `AppPalette`. Body and muted text must stay at
  4.5:1 or better against their background and cards. `test/theme_contrast_test.dart`
  checks every theme and status colour.
- Let text grow to at least twice the normal size. Use `Wrap`, `Expanded` or
  scrolling instead of fixed-width rows that clip. The Stage 8 layout tests
  pump the main screens at large text and fail on overflow.

Run `flutter test test/theme_contrast_test.dart` and the Stage 8 accessibility
tests before a pull request. No real screen reader is available in the test
environment, so say in your pull request what you tried on a real device.

## Portable Windows copy

The release workflow makes an extra file, `FicTracker-Portable.zip`, beside the
installer and APK. It is the same Windows build with a `portable.txt` marker
next to `fic_tracker.exe` and a short `Portable-Readme.txt`. When the marker is
present on Windows, `lib/core/profiles/portable_mode.dart` puts every profile,
database, backup and download in `FicTrackerData` next to the app. The copy does
not use the installer, AppData or the start-with-Windows registry entry.

The stable file names are `FicTracker-Setup.exe`, `FicTracker.apk` and
`FicTracker-Portable.zip`. Keep them stable so README links keep working. The
release workflow writes `SHA256SUMS.txt` with the versioned files, and
`.github/workflows/readme-release.yml` adds the portable zip and its checksum
to the README download table automatically.

## Pre-release versions

A version with a hyphen in its name is a pre-release, for example
`1.2.0-beta.1`. Publish it with `tool/publish.sh 1.2.0-beta.1`. The release
workflow then marks it as a GitHub pre-release, and the README stays correct
without a change:

- `/releases/latest` on GitHub skips pre-releases, so the README download
  links keep pointing at the newest stable release.
- The README update workflow reads `/releases/latest` and refuses a
  pre-release, so it never writes a beta link into the README.
- The app's normal update check reads the same address. Only the
  "Beta versions" switch asks for the full list, which holds pre-releases.

Test the release on your own device before you tell people about it. A stable
release with the same number replaces the beta later: `1.2.0` sorts after
`1.2.0-beta.1`.

If you changed the database, a backup, an import, a merge or a sync, add a test
that shows the old data comes back.

## Add a translation

English is the base language and the only complete one today. Your language
shows at once for the words you have translated; a word you have not done yet
shows in English. So a half-finished file is safe to use.

1. Copy `assets/i18n/en.json` to `assets/i18n/<code>.json`. The code is the
   language tag, such as `de`, `fr` or `pt-BR`.
2. Translate only the values, which are on the right of each colon. Keep every
   key on the left exactly as it is. Do not translate `AO3`, `Fic Tracker`,
   `EPUB`, `PDF`, `CSV`, `Excel`, URLs or file names.
3. Keep the meaning of the `help.*` text. Do not add advice of your own.
4. Add the language to `kLanguages` in `lib/core/i18n/language.dart`, with the
   English name and the name in your own language:

   ```dart
   const List<Language> kLanguages = <Language>[
     Language(kEnglishCode, 'English', 'English', complete: true),
     Language('de', 'German', 'Deutsch'),
   ];
   ```

   Add `complete: true` only when every key has your words. The Language
   screen shows the state of each language.
5. You do not need to change `pubspec.yaml`: the folder `assets/i18n/` is
   already listed.
6. Run the checks:

   ```
   flutter test test/i18n_test.dart
   flutter analyze --fatal-infos
   ```

7. Send it as a pull request on GitHub. Say which words you were unsure about.

Do not change `assets/i18n/en.json` unless you are fixing an English word. If
you do, run `python3 tool/generate_strings.py` after it, because the app keeps
the English words in `lib/core/i18n/english_strings.dart` too. A test fails when
the two files disagree.

`docs/translations.md` has the same steps with more detail.

## Before a pull request

- The three commands in "Run the tests" pass.
- The change uses made-up data in every test.
- New and changed screens pass the accessibility checks above.
- A new menu word goes into `assets/i18n/en.json`, and `python3
  tool/generate_strings.py` has been run.
- A new package or font is in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Code style

- Use explicit types. The code base writes `final String name = ...`, not
  `var`.
- Write comments that say why. Do not repeat what the code already says.
- Keep words plain. The app speaks to a reader who is not a developer.
- Put AO3 rules in the core code, not in a screen, so every screen gets them.
- Keep one screen per file, and keep the app working on Windows, phone and
  tablet.

## Licences

Only add a package or a font whose licence allows use and sharing. Add it and
its licence to [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
