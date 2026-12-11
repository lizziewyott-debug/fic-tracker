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

## Propose a feature

Open a feature request on the Issues page. Say what you want to do and why. If
the idea is already in [MASTER_PROMPT.md](MASTER_PROMPT.md), say which part.

## Rules every contribution must follow

These rules come from the master prompt and they are not optional:

- One request to AO3 at a time, at least 5 seconds apart, for the whole app.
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

## Before a pull request

Run these two commands. Both must pass:

```
flutter analyze
flutter test
```

`flutter analyze` must print "No issues found!". If you changed a database
change or a backup, add a test that proves the old copy comes back.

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
