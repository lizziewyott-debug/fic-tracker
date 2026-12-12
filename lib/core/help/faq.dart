/// The help text shown inside the app. Short answers, plain words.
library;

class HelpEntry {
  const HelpEntry(this.topic, this.title, this.body);

  final String topic;
  final String title;
  final String body;
}

const List<HelpEntry> kHelpEntries = <HelpEntry>[
  HelpEntry('Start', 'First steps', '''
1. Sign in to AO3 in the app. Use the AO3 button in Settings.
2. Press Sync Now. Your bookmarks come in, one page at a time, at least 5
   seconds apart.
3. Your library works offline after that. Signing in again is only needed to
   read private bookmarks or to send a tag edit.'''),
  HelpEntry('Import', 'Bring in an AO3 bookmark export',
      '''Settings, then Import. Choose the .html file that AO3 gave you. Choose
whether to update works you already have. Nothing on AO3 changes.'''),
  HelpEntry('Reading', 'Read and keep my place',
      '''Open a work, then Read. Tap a chapter in the list to jump to it. The
app remembers the chapter and how far down you were. A swipe turns the page on
a phone.'''),
  HelpEntry('Backups', 'Back up and restore',
      '''Settings, then Back up now. A copy of the whole library goes to the
folder you chose. To go back, open Backups and choose Restore. Fic Tracker puts
the copy back and keeps the current library aside first.'''),
  HelpEntry('Devices', 'Sync between my devices',
      '''Settings, then Between my devices. Export Now writes one .ficsync file.
Copy it to the other device, then choose Import a file there. It merges, never
replaces: the newest change wins for each field, and if both devices changed
the same words, you choose.'''),
  HelpEntry('Tags', 'Edit my bookmark tags on AO3',
      '''Open a work and press the tag button. Choose the tags, look at the
before-and-after preview, then press Save to AO3. Nothing is sent before that.
Only your bookmark tags change. The tags on the work itself, your notes,
collections, private and rec settings stay as they are. This is the only change
Fic Tracker ever makes to your AO3 account.'''),
  HelpEntry('Safety', 'What Fic Tracker never does',
      '''It never posts kudos or comments. It never deletes a bookmark, on AO3 or
in the library, and it builds no action for that. It never stores your AO3
password. It sends nothing except AO3 requests and the sync file you make.'''),
  HelpEntry('Privacy', 'Where my data stays',
      '''On this device only. There are no ads, no analytics and no hidden
sending. Settings, then Privacy shows what is kept and how big it is.'''),
  HelpEntry('Keys', 'Keyboard',
      '''On Windows: arrow keys move in a list, Enter opens, Esc closes a
dialog, Ctrl+F searches the library, and Ctrl+T turns the page in the reader.
Every button can be reached with Tab.'''),
  HelpEntry('Finding', 'Search everything',
      '''Open "Search everything" from the library. It looks in titles, authors,
tags, my notes, my quotes and reviews, and the words inside saved stories.
Press "Read the saved files now" so a later search can look inside them.'''),
  HelpEntry('Select', 'Change many fics at once',
      '''Long-press a fic, or Ctrl-click, Shift-click, or drag with the mouse, to
tick several. The bar at the top says how many are ticked. Press Actions to
choose a change. More than five fics ask first, and Undo puts the old values
back.'''),
  HelpEntry('Coping', 'Merge copies of the same fic',
      '''Tick the copies, press Actions, then "Merge copies of the same fic".
Choose the fic to keep. The notes, reading place, tags and details of the
others join it, and Undo puts every row back. AO3 is not changed.'''),
  HelpEntry('Plan', 'A reading plan',
      '''Open a fic and press "Reading plan for this fic". Choose the day you want
to finish. The app works out the pace from the fic's chapters or words and says
when you are behind. Pause it or remove it on any day.'''),
  HelpEntry('Related', 'Sequels, translations and podfics',
      '''A fic page shows related fics from AO3 after you press "Find related
fics". The app reads that page only then, one request at a time, and marks what
is already in your library.'''),
  HelpEntry('Notes', 'My content notes',
      '''On a fic page, add a private note such as "Sad ending". It is never
posted to AO3. A switch shows the notes on the TBR list and Currently Reading
too.'''),
  HelpEntry('Problems', 'If something looks wrong',
      '''Settings, then Health check. It reads the library, the backup folder,
the downloads and the AO3 request spacing, and tells you what to do next. If a
check fails, restore a backup before you change anything else.'''),
];

/// Entries whose topic, title or body contains [text], in the given order.
List<HelpEntry> searchHelp(String text) {
  final String needle = text.trim().toLowerCase();
  if (needle.isEmpty) {
    return kHelpEntries;
  }
  return <HelpEntry>[
    for (final HelpEntry entry in kHelpEntries)
      if (entry.topic.toLowerCase().contains(needle) ||
          entry.title.toLowerCase().contains(needle) ||
          entry.body.toLowerCase().contains(needle))
        entry,
  ];
}
