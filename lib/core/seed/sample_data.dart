/// Made-up sample data for testing and for screenshots.
///
/// Everything here is invented: fandoms, people, titles and tags. It must never
/// contain a real AO3 work, a real author or a real person's name.
library;

import 'dart:math';

import '../models/author.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';

class SampleData {
  const SampleData._();

  static const List<String> fandoms = <String>[
    'The Glass Harbor Chronicles',
    'Ashfall Academy',
    'Ledger of Small Gods',
    'Neon Tides',
    'The Hollow Cartographers',
    'Salt & Cinder',
    "Tomorrow's Orchard",
    'The Winter Parliament',
    'Brasswing',
    'Lanternfall',
    'Quiet Machinery',
    'The Ninth Door',
  ];

  static const List<String> relationships = <String>[
    'Mara Vell/Ivo Sandberg',
    'Teodora Quill/Kestrel Ahn',
    'Rufus Barlow & Nell Okonkwo',
    'Sable Wren/Aldous Penn',
    'Juniper Hale/Briony Castellan',
    'Casper Lund/Odile Marchetti',
    'Hollis Vane & Petra Nakamura',
    'Emory Blackwood/Sunil Rahal',
    'Wren Delacroix/Tobias Grimsby',
    'Ilse Vandermeer/Corin Ashby',
    'Nadia Sorensen & Barnaby Quist',
    'Freya Lindqvist/Oziel Ferreira',
    'Kestrel Ahn & Teodora Quill',
    'Mara Vell & Ivo Sandberg',
    'Juniper Hale & Briony Castellan',
    'Oziel Ferreira/Nadia Sorensen',
  ];

  static const List<String> characters = <String>[
    'Mara Vell',
    'Ivo Sandberg',
    'Teodora Quill',
    'Kestrel Ahn',
    'Rufus Barlow',
    'Nell Okonkwo',
    'Sable Wren',
    'Aldous Penn',
    'Juniper Hale',
    'Briony Castellan',
    'Casper Lund',
    'Odile Marchetti',
    'Hollis Vane',
    'Petra Nakamura',
    'Emory Blackwood',
    'Sunil Rahal',
    'Wren Delacroix',
    'Tobias Grimsby',
    'Ilse Vandermeer',
    'Corin Ashby',
    'Nadia Sorensen',
    'Barnaby Quist',
    'Freya Lindqvist',
    'Oziel Ferreira',
  ];

  static const List<String> freeformTags = <String>[
    'Enemies to Lovers',
    'Fake Dating',
    'Slow Burn',
    'Found Family',
    'Time Travel Fix-It',
    'Canon Divergence AU',
    'Modern AU',
    'Soulmate AU',
    'Hurt/Comfort',
    'Mutual Pining',
    'Coffee Shop AU',
    'Epistolary',
    'Five Times',
    'Podfic Welcome',
    'Alternate Universe - Historical',
    'Fluff and Angst',
    'Bittersweet Ending',
    'First Kiss',
    'Domestic Fluff',
    'Secret Relationship',
    'Accidental Confession',
    'Only One Bed',
    'Post-Canon',
    'Pre-Canon',
    'Missing Scene',
    'Character Study',
    'Mild Horror Elements',
    'Letters and Longing',
    'Slow Dancing',
    'Not Beta Read',
  ];

  static const List<String> warnings = <String>[
    'Creator Chose Not To Use Archive Warnings',
    'No Archive Warnings Apply',
    'Graphic Depictions Of Violence',
    'Major Character Death',
    'Underage',
  ];

  static const List<String> ratings = <String>[
    'Not Rated',
    'General Audiences',
    'Teen And Up Audiences',
    'Mature',
    'Explicit',
  ];

  static const List<String> categories = <String>[
    'F/M',
    'M/M',
    'F/F',
    'Gen',
    'Multi',
  ];

  static const List<String> _languages = <String>[
    'English',
    'English',
    'English',
    'English',
    'English',
    'English',
    'English',
    'English',
    'Español',
    'Français',
    'Deutsch',
    'Português brasileiro',
    '中文-普通话 國語',
  ];

  static const List<String> _handles = <String>[
    'quiet_lantern',
    'saltbreeze',
    'inkwell_heron',
    'papermoth',
    'harborlight_fic',
    'brasswing_archivist',
    'nine_doors',
    'copperkettle',
    'mossandmaps',
    'windrose',
    'halfwritten',
    'static_and_salt',
    'linden_and_lace',
    'smallgods_smallhours',
    'tidewrit',
    'notebookmoth',
    'orchard_ghost',
    'plumecraft',
    'glassbead',
    'winterparliament',
    'emberloan',
    'faintmargins',
    'quillandquiet',
    'softmachinery',
  ];

  static const List<String> _titleAdjectives = <String>[
    'Quiet',
    'Bitter',
    'Golden',
    'Hollow',
    'Salt',
    'Bright',
    'Small',
    'Late',
    'Borrowed',
    'Unquiet',
    'Patient',
    'Restless',
  ];

  static const List<String> _titleNouns = <String>[
    'Harbor',
    'Ledger',
    'Orchard',
    'Compass',
    'Lantern',
    'Harvest',
    'Machine',
    'Tide',
    'Door',
    'Garden',
    'Archive',
    'Winter',
    'Ember',
    'Chorus',
    'Marginalia',
    'Chandlery',
  ];

  static const List<String> _bookmarkTagPool = <String>[
    'comfort read',
    'annual reread',
    'check ending',
    'book club',
    'top ten',
    'podfic',
    'rainy day',
    'mood: soft',
    'mood: sharp',
    'long haul',
    'short and sweet',
    'rec to friends',
  ];

  static const List<String> _labelPool = <String>[
    'cozy',
    'needs review',
    'kindle',
    'series reread',
  ];

  static const List<String> _seriesNames = <String>[
    'The Harbor Cycle',
    'Ashfall Quartet',
    'Small Gods, Long Roads',
    'Tidewater Papers',
    'The Ninth Door Sequence',
    'Brasswing Annals',
    'Winter Parliament Records',
    'Orchard Year',
  ];

  static const List<String> _noteLines = <String>[
    'Read this on a train and missed my stop.',
    'Chapter 9 wrecked me. In a good way.',
    'Keep for the prose, not the plot.',
    'The slow burn actually pays off.',
    'Good comfort read when the day is long.',
    'Author writes dialogue like music.',
    'Second half is stronger than the first.',
    'Would reread for the last scene alone.',
    'Spoiled the ending for myself. Worth it.',
    'Reminded me why I like this fandom.',
  ];

  static const List<String> _dropReasons = <String>[
    'Lost interest after the plot reset.',
    'Style was not for me.',
    'Too much secondhand embarrassment.',
    'Waiting for it to finish first.',
    'Tone turned much darker than the tags said.',
  ];

  static const List<String> _summaryOpeners = <String>[
    'A quiet story about the space between two people who should not get along.',
    'The harbor keeps its own records, and someone has been editing them.',
    'One late shift, one broken machine, and a promise nobody meant to make.',
    'A letter arrives forty years late and changes the whole winter.',
    'Two rivals share a table, a lamp, and far too much honesty.',
    'The orchard blooms out of season, and only one person notices.',
    'An archivist finds a name that should not exist anymore.',
    'Everyone said the door was sealed. It is not sealed tonight.',
  ];

  static const List<String> _summaryClosers = <String>[
    'They figure it out slowly.',
    'It takes a great deal of tea to get there.',
    'Nobody says the important thing until chapter nine.',
    'There is a happy ending, but the road bends first.',
    'Some things are easier to say in writing.',
    'The weather does most of the talking.',
    'They keep meeting in kitchens.',
    'It is mostly about staying.',
  ];

  /// Builds [count] made-up works. The same seed always gives the same data.
  static List<Work> generate(
    int count, {
    int randomSeed = 42,
    String? source = WorkSources.sample,
  }) {
    final Random random = Random(randomSeed);
    return List<Work>.generate(
      count,
      (int index) => _buildWork(random, index, source: source),
      growable: false,
    );
  }

  /// Author names used only by the made-up sample data.
  static const List<String> sampleAuthorHandles = _handles;

  /// Fandom names used only by the made-up sample data.
  static const List<String> sampleFandoms = fandoms;

  /// True when a title has one of the shapes the sample generator uses. Used
  /// only as a supporting reason: a title alone never marks a fic as sample.
  static bool looksLikeSampleTitle(String title) {
    final String text = title.trim();
    if (text.isEmpty) {
      return false;
    }
    final String adjectives = _titleAdjectives.join('|');
    final String nouns = _titleNouns.join('|');
    final RegExp pattern = RegExp(
      '^(?:The )?(?:$adjectives) (?:$nouns)(?:, (?:$adjectives) (?:$nouns))?\$'
      '|^Notes on a (?:$adjectives) (?:$nouns) and a (?:$nouns)\$'
      '|^All the (?:$adjectives) (?:$nouns)\$',
    );
    return pattern.hasMatch(text);
  }

  static Work _buildWork(Random random, int index, {String? source}) {
    final List<Tag> tags = <Tag>[];
    int position = 0;

    void add(String name, TagKind kind) {
      tags.add(Tag(name: name, kind: kind, position: position));
      position++;
    }

    // Fandoms: mostly one, sometimes a crossover.
    final int fandomCount =
        random.nextInt(100) < 15 ? 2 + random.nextInt(2) : 1;
    for (final String fandom in _pickDistinct(random, fandoms, fandomCount)) {
      add(fandom, TagKind.fandom);
    }

    // Relationships: one to three. The same pairing can appear in reverse order.
    final List<String> chosenRelationships = <String>[];
    final String firstPairing =
        relationships[random.nextInt(relationships.length)];
    chosenRelationships.add(firstPairing);
    final int extraRelationships =
        random.nextInt(100) < 45 ? 1 + random.nextInt(2) : 0;
    for (int i = 0; i < extraRelationships; i++) {
      final String candidate = random.nextInt(100) < 25
          ? _reversePairing(firstPairing)
          : relationships[random.nextInt(relationships.length)];
      if (!chosenRelationships.contains(candidate)) {
        chosenRelationships.add(candidate);
      }
    }
    for (final String pairing in chosenRelationships) {
      add(pairing, TagKind.relationship);
    }

    // Characters.
    final int characterCount = 2 + random.nextInt(4);
    for (final String character
        in _pickDistinct(random, characters, characterCount)) {
      add(character, TagKind.character);
    }

    // Rating.
    final String rating = ratings[random.nextInt(ratings.length)];
    add(rating, TagKind.rating);

    // Warnings: none to four.
    final int warningCount =
        random.nextInt(100) < 20 ? 0 : 1 + random.nextInt(4);
    for (final String warning
        in _pickDistinct(random, warnings, warningCount)) {
      add(warning, TagKind.warning);
    }

    // Categories: one or two, such as F/M or M/M.
    final String category = categories[random.nextInt(categories.length)];
    add(category, TagKind.category);
    if (random.nextInt(100) < 15) {
      final String second = categories[random.nextInt(categories.length)];
      if (second != category) {
        add(second, TagKind.category);
      }
    }

    // Freeform tags.
    final int freeformCount = 2 + random.nextInt(7);
    for (final String freeform
        in _pickDistinct(random, freeformTags, freeformCount)) {
      add(freeform, TagKind.freeform);
    }

    // My bookmark tags.
    final int bookmarkCount = 1 + random.nextInt(4);
    for (final String bookmark
        in _pickDistinct(random, _bookmarkTagPool, bookmarkCount)) {
      add(bookmark, TagKind.bookmark);
    }

    // My custom labels.
    if (random.nextInt(100) < 30) {
      final int labelCount = 1 + random.nextInt(2);
      for (final String label
          in _pickDistinct(random, _labelPool, labelCount)) {
        add(label, TagKind.customLabel);
      }
    }

    // Chapters and status.
    final int totalRoll = random.nextInt(100);
    final int chaptersTotal = totalRoll < 55
        ? 1
        : totalRoll < 90
            ? 2 + random.nextInt(19)
            : 21 + random.nextInt(80);
    // A one-chapter work is always posted in full.
    final bool completed = chaptersTotal == 1 || random.nextInt(100) < 60;
    final int chaptersPosted =
        completed ? chaptersTotal : 1 + random.nextInt(chaptersTotal - 1);

    final bool deletedOnAo3 = random.nextInt(100) < 2;
    final WorkStatus workStatus = deletedOnAo3
        ? WorkStatus.deleted
        : completed
            ? WorkStatus.finished
            : random.nextInt(100) < 15
                ? WorkStatus.hiatus
                : WorkStatus.wip;

    // My reading status. The first works cover every status once, so a small
    // sample still shows them all.
    final ReadingStatus readingStatus = index < ReadingStatus.values.length
        ? ReadingStatus.values[index]
        : _weightedReadingStatus(random);

    final Priority priority = index < Priority.values.length
        ? Priority.values[index]
        : random.nextInt(100) < 35
            ? Priority.high
            : random.nextInt(100) < 55
                ? Priority.medium
                : random.nextInt(100) < 70
                    ? Priority.low
                    : Priority.none;

    final int currentChapter = 1 + random.nextInt(chaptersPosted);

    // Dates.
    final DateTime now = DateTime.now();
    final DateTime lastUpdated = now.subtract(
        Duration(days: random.nextInt(1096), hours: random.nextInt(24)));
    final DateTime createdAt =
        lastUpdated.subtract(Duration(days: 1 + random.nextInt(400)));

    DateTime? dateStarted;
    DateTime? dateFinished;
    int timesRead = 0;
    int? personalRating;
    switch (readingStatus) {
      case ReadingStatus.read:
        dateStarted = now.subtract(Duration(days: 20 + random.nextInt(300)));
        dateFinished = dateStarted.add(Duration(days: 1 + random.nextInt(20)));
        timesRead = random.nextInt(100) < 35 ? 2 + random.nextInt(3) : 1;
        personalRating = 1 + random.nextInt(5);
      case ReadingStatus.rereading:
        dateStarted = now.subtract(Duration(days: 1 + random.nextInt(40)));
        timesRead = 2 + random.nextInt(3);
        personalRating = 1 + random.nextInt(5);
      case ReadingStatus.reading:
        dateStarted = now.subtract(Duration(days: 1 + random.nextInt(120)));
        personalRating =
            random.nextInt(100) < 30 ? 1 + random.nextInt(5) : null;
      case ReadingStatus.onHold:
        dateStarted = now.subtract(Duration(days: 30 + random.nextInt(200)));
        personalRating =
            random.nextInt(100) < 20 ? 1 + random.nextInt(5) : null;
      case ReadingStatus.dropped:
        dateStarted = now.subtract(Duration(days: 40 + random.nextInt(300)));
      case ReadingStatus.unread:
      case ReadingStatus.toBeRead:
      case ReadingStatus.pending:
        break;
    }

    final bool isDownloaded = random.nextInt(100) < 40;
    final DownloadFormat? format =
        isDownloaded ? DownloadFormat.values[random.nextInt(5)] : null;

    final bool hasSeries = random.nextInt(100) < 20;

    final List<Author> authors = <Author>[];
    final int authorCount = random.nextInt(100) < 20 ? 2 : 1;
    final Set<String> usedHandles = <String>{};
    for (int i = 0; i < authorCount; i++) {
      String handle = _handles[random.nextInt(_handles.length)];
      while (!usedHandles.add(handle)) {
        handle = _handles[random.nextInt(_handles.length)];
      }
      authors.add(
        Author(
          name: handle,
          ao3Url: 'https://archiveofourown.org/users/$handle/pseuds/$handle',
        ),
      );
    }

    final String title = _title(random);
    final String ao3Id = '${100000000 + index}';

    return Work(
      ao3Id: ao3Id,
      title: title,
      summary: '${_summaryOpeners[random.nextInt(_summaryOpeners.length)]} '
          '${_summaryClosers[random.nextInt(_summaryClosers.length)]}',
      workUrl: 'https://archiveofourown.org/works/$ao3Id/chapter/1',
      rating: rating,
      language: _languages[random.nextInt(_languages.length)],
      wordCount: 800 + random.nextInt(399201),
      chaptersPosted: chaptersPosted,
      chaptersTotal: chaptersTotal,
      workStatus: workStatus,
      lastUpdated: lastUpdated,
      isExternal: random.nextInt(100) < 3,
      isDeletedOnAo3: deletedOnAo3,
      isHidden: random.nextInt(100) < 1,
      seriesName:
          hasSeries ? _seriesNames[random.nextInt(_seriesNames.length)] : null,
      seriesUrl: hasSeries
          ? 'https://archiveofourown.org/series/${100000 + random.nextInt(900000)}'
          : null,
      seriesPosition: hasSeries ? 1 + random.nextInt(4) : null,
      readingStatus: readingStatus,
      isFavorite: random.nextInt(100) < 25,
      currentChapter: currentChapter,
      personalRating: personalRating,
      dateStarted: dateStarted,
      dateFinished: dateFinished,
      timesRead: timesRead,
      notes: random.nextInt(100) < 33
          ? _noteLines[random.nextInt(_noteLines.length)]
          : null,
      dropReason: readingStatus == ReadingStatus.dropped
          ? _dropReasons[random.nextInt(_dropReasons.length)]
          : null,
      droppedAtChapter: readingStatus == ReadingStatus.dropped
          ? 'chapter $currentChapter'
          : null,
      priority: priority,
      recommendedBy:
          random.nextInt(100) < 12 ? 'a friend from the book club' : null,
      isDownloaded: isDownloaded,
      downloadFormat: format,
      downloadedAt: isDownloaded
          ? now.subtract(Duration(days: random.nextInt(200)))
          : null,
      filePath: isDownloaded
          ? 'FicTracker/Downloads/${_slug(title)}.${format!.extension}'
          : null,
      createdAt: createdAt,
      updatedAt: lastUpdated,
      lastSyncedAt: now.subtract(Duration(hours: random.nextInt(48))),
      importSource: source,
      authors: authors,
      tags: tags,
    );
  }

  static String _title(Random random) {
    final String a = _titleAdjectives[random.nextInt(_titleAdjectives.length)];
    final String n = _titleNouns[random.nextInt(_titleNouns.length)];
    switch (random.nextInt(5)) {
      case 0:
        return '$a $n';
      case 1:
        return 'The $a $n';
      case 2:
        final String a2 =
            _titleAdjectives[random.nextInt(_titleAdjectives.length)];
        final String n2 = _titleNouns[random.nextInt(_titleNouns.length)];
        return '$a $n, $a2 $n2';
      case 3:
        final String n2 = _titleNouns[random.nextInt(_titleNouns.length)];
        return 'Notes on a $a $n and a $n2';
      default:
        return 'All the $a $n';
    }
  }

  /// Swaps the two sides of "A/B" or "A & B". Used to make tags that differ
  /// only in order, as AO3 users really write them.
  static String _reversePairing(String pairing) {
    if (pairing.contains('/')) {
      final List<String> parts = pairing.split('/');
      if (parts.length == 2) {
        return '${parts[1]}/${parts[0]}';
      }
    }
    if (pairing.contains(' & ')) {
      final List<String> parts = pairing.split(' & ');
      if (parts.length == 2 && !parts[1].contains('&')) {
        return '${parts[1]} & ${parts[0]}';
      }
    }
    return pairing;
  }

  static ReadingStatus _weightedReadingStatus(Random random) {
    final int roll = random.nextInt(100);
    if (roll < 25) {
      return ReadingStatus.unread;
    }
    if (roll < 55) {
      return ReadingStatus.toBeRead;
    }
    if (roll < 72) {
      return ReadingStatus.read;
    }
    if (roll < 82) {
      return ReadingStatus.reading;
    }
    if (roll < 90) {
      return ReadingStatus.rereading;
    }
    if (roll < 95) {
      return ReadingStatus.onHold;
    }
    return ReadingStatus.dropped;
  }

  static String _slug(String text) {
    final String lower = text.toLowerCase();
    final StringBuffer buffer = StringBuffer();
    bool gap = false;
    for (int i = 0; i < lower.length; i++) {
      final String ch = lower[i];
      final bool ok = (ch.codeUnitAt(0) >= 97 && ch.codeUnitAt(0) <= 122) ||
          (ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57);
      if (ok) {
        if (gap && buffer.isNotEmpty) {
          buffer.write('-');
        }
        gap = false;
        buffer.write(ch);
      } else {
        gap = true;
      }
    }
    return buffer.isEmpty ? 'work' : buffer.toString();
  }

  /// Takes up to [count] different items from [pool], random order.
  static List<T> _pickDistinct<T>(Random random, List<T> pool, int count) {
    final int length = pool.length;
    final int take = count < length ? count : length;
    if (take <= 0) {
      return <T>[];
    }
    final List<int> indices = List<int>.generate(length, (int i) => i);
    for (int i = 0; i < take; i++) {
      final int j = i + random.nextInt(length - i);
      final int swap = indices[i];
      indices[i] = indices[j];
      indices[j] = swap;
    }
    return List<T>.generate(take, (int i) => pool[indices[i]], growable: false);
  }
}
