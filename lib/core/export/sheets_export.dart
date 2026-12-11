/// The "Export for Google Sheets" workbook: eight tabs that open cleanly in
/// Google Sheets, Excel or LibreOffice.
///
/// Charts are not written by hand here. The numbers and formulas are in place,
/// so a chart is one click in Sheets.
library;

import 'dart:typed_data';

import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import 'xlsx_writer.dart';

/// The default bingo card, row by row, from the master prompt.
const List<List<String>> kDefaultBingo = <List<String>>[
  <String>[
    'Rarepair',
    'Under 5k',
    'Over 100k',
    'New-to-you fandom',
    'Enemies to lovers',
  ],
  <String>[
    'Fake dating',
    'Podfic or fanart-inspired',
    'Canon divergence AU',
    'Found family',
    'Five+1',
  ],
  <String>[
    'Epistolary',
    'Time travel/fix-it',
    'FREE SPACE',
    'Hurt/comfort',
    'Recced by a friend',
  ],
  <String>[
    'Modern AU',
    'Soulmate AU',
    'Finished in one sitting',
    'Crossover',
    'Slow burn (20+ chapters)',
  ],
  <String>[
    'Has fanart',
    'WIP caught up on',
    'Historical AU',
    'Non-English or translated',
    "Rival fandom's big ship",
  ],
];

String _date(DateTime? value) {
  if (value == null) {
    return '';
  }
  return '${value.year}-${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

String _monthKey(DateTime? value) => value == null
    ? ''
    : '${value.year}-${value.month.toString().padLeft(2, '0')}';

List<SheetCell> _header(List<String> names) => <SheetCell>[
      for (final String name in names) SheetCell.text(name, bold: true)
    ];

/// Story Log columns, used by the formulas on the other tabs.
const List<String> _logHeaders = <String>[
  'Title',
  'Authors',
  'AO3 link',
  'Fandoms',
  'Relationships',
  'Characters',
  'Additional tags',
  'Rating',
  'Reading status',
  'Work status',
  'Words',
  'Chapters posted',
  'My rating',
  'Finished',
  'Month',
];

/// Column letters on Story Log, for the formulas.
const String _logStatus = r'$I';
const String _logWorkStatus = r'$J';
const String _logWords = r'$K';
const String _logRating = r'$M';
const String _logMonth = r'$O';

List<SheetCell> _logRow(Work work) {
  String joined(Iterable<Tag> tags) => tags.map((Tag t) => t.name).join(' | ');
  return <SheetCell>[
    SheetCell.text(work.title),
    SheetCell.text(work.authorLine),
    if (work.workUrl == null)
      const SheetCell.text('')
    else
      SheetCell.text(work.workUrl!, link: work.workUrl),
    SheetCell.text(joined(work.fandoms)),
    SheetCell.text(joined(work.relationships)),
    SheetCell.text(
        joined(work.tags.where((Tag t) => t.kind == TagKind.character))),
    SheetCell.text(
        joined(work.tags.where((Tag t) => t.kind == TagKind.freeform))),
    SheetCell.text(work.rating ?? ''),
    SheetCell.text(work.readingStatus.label),
    SheetCell.text(work.workStatus.label),
    if (work.wordCount == null)
      const SheetCell.text('')
    else
      SheetCell.number(work.wordCount!),
    if (work.chaptersPosted == null)
      const SheetCell.text('')
    else
      SheetCell.number(work.chaptersPosted!),
    if (work.personalRating == null)
      const SheetCell.text('')
    else
      SheetCell.number(work.personalRating!),
    SheetCell.text(_date(work.dateFinished)),
    SheetCell.text(_monthKey(work.dateFinished)),
  ];
}

/// One cell that shows a total, with the formula beside it.
List<SheetCell> _totalRow(String label, String formula) => <SheetCell>[
      SheetCell.text(label, bold: true),
      SheetCell.formula(formula),
    ];

/// Builds the workbook bytes.
Uint8List buildSheetsWorkbook(
  List<Work> works, {
  int wordGoal = 1200000,
  List<String>? bingoSquares,
}) {
  final List<Work> reading = works
      .where((Work w) => w.readingStatus == ReadingStatus.reading)
      .toList();
  final List<Work> wips = works.where((Work w) => w.isWip).toList();
  final List<Work> tbr = works
      .where((Work w) => w.readingStatus == ReadingStatus.toBeRead)
      .toList();

  final Sheet storyLog = Sheet(
    name: 'Story Log',
    rows: <List<SheetCell>>[
      _header(_logHeaders),
      for (final Work work in works) _logRow(work),
    ],
    autoFilter: true,
    widths: <double>[40, 22, 30, 26, 26, 26, 30, 8, 14, 14, 10, 10, 10, 12, 10],
  );

  final Sheet dashboard = Sheet(
    name: 'Dashboard',
    freezeHeader: false,
    widths: <double>[34, 16],
    rows: <List<SheetCell>>[
      _header(<String>['Figure', 'Number']),
      _totalRow('Works in the library', "COUNTA('Story Log'!A:A)-1"),
      _totalRow('Words saved', "SUM('Story Log'!$_logWords)"),
      _totalRow('Works finished', "COUNTIF('Story Log'!$_logStatus,\"Read\")"),
      _totalRow('Reading now', "COUNTIF('Story Log'!$_logStatus,\"Reading\")"),
      _totalRow(
          'Works in progress', "COUNTIF('Story Log'!$_logWorkStatus,\"WIP\")"),
      _totalRow(
          'Works dropped', "COUNTIF('Story Log'!$_logStatus,\"Dropped\")"),
      _totalRow('Average of my ratings',
          "IFERROR(AVERAGE('Story Log'!$_logRating),0)"),
      <SheetCell>[
        const SheetCell.text('Year goal (words)', bold: true),
        const SheetCell.number(0),
      ],
    ],
  );

  final Sheet currently = Sheet(
    name: 'Currently Reading',
    rows: <List<SheetCell>>[
      _header(<String>[
        'Title',
        'Authors',
        'Chapter',
        'Chapters',
        'Words',
        'My rating',
        'AO3 link',
      ]),
      for (final Work work in reading)
        <SheetCell>[
          SheetCell.text(work.title),
          SheetCell.text(work.authorLine),
          SheetCell.number(work.currentChapter ?? 0),
          SheetCell.number(work.chaptersTotal ?? 0),
          SheetCell.number(work.wordCount ?? 0),
          SheetCell.number(work.personalRating ?? 0),
          if (work.workUrl == null)
            const SheetCell.text('')
          else
            SheetCell.text(work.workUrl!, link: work.workUrl),
        ],
    ],
    widths: <double>[40, 22, 10, 10, 10, 10, 30],
  );

  final Sheet wipSheet = Sheet(
    name: 'WIP Tracker',
    rows: <List<SheetCell>>[
      _header(<String>[
        'Title',
        'Authors',
        'Updated on AO3',
        'Chapters',
        'Words',
        'Days since update',
        'Overdue',
      ]),
      for (final Work work in wips)
        <SheetCell>[
          SheetCell.text(work.title),
          SheetCell.text(work.authorLine),
          SheetCell.text(_date(work.lastUpdated)),
          SheetCell.text(work.chapterLabel),
          SheetCell.number(work.wordCount ?? 0),
          if (work.lastUpdated == null)
            const SheetCell.text('')
          else
            SheetCell.number(
                DateTime.now().difference(work.lastUpdated!).inDays),
          if (work.lastUpdated == null)
            const SheetCell.text('')
          else
            SheetCell.text(
                DateTime.now().difference(work.lastUpdated!).inDays > 30
                    ? 'Yes'
                    : 'No'),
        ],
    ],
    widths: <double>[40, 22, 16, 14, 10, 18, 10],
  );

  final Sheet tbrSheet = Sheet(
    name: 'TBR List',
    rows: <List<SheetCell>>[
      _header(<String>[
        'Title',
        'Authors',
        'Priority',
        'Recommended by',
        'Words',
        'Fandoms',
      ]),
      for (final Work work in tbr)
        <SheetCell>[
          SheetCell.text(work.title),
          SheetCell.text(work.authorLine),
          SheetCell.text(work.priority.label),
          SheetCell.text(work.recommendedBy ?? ''),
          SheetCell.number(work.wordCount ?? 0),
          SheetCell.text(work.fandoms.map((Tag t) => t.name).join(' | ')),
        ],
    ],
    widths: <double>[40, 22, 12, 20, 10, 26],
  );

  final List<List<SheetCell>> goalRows = <List<SheetCell>>[
    _header(<String>['Month', 'Works finished', 'Words read']),
    <SheetCell>[
      const SheetCell.text('Year goal (words)', bold: true),
      SheetCell.number(wordGoal),
    ],
  ];
  for (int month = 1; month <= 12; month++) {
    final String key = '2026-${month.toString().padLeft(2, '0')}';
    goalRows.add(<SheetCell>[
      SheetCell.text(key),
      SheetCell.formula("COUNTIF('Story Log'!$_logMonth,\"$key\")"),
      SheetCell.formula(
          "SUMIF('Story Log'!$_logMonth,\"$key\",'Story Log'!$_logWords)"),
    ]);
  }
  final Sheet goals = Sheet(
    name: 'Reading Goals',
    rows: goalRows,
    widths: <double>[30, 18, 18],
  );

  // Fandom and tag figures: a crossover counts under each of its fandoms.
  final Map<String, int> fandomCount = <String, int>{};
  final Map<String, Map<String, int>> tagByFandom =
      <String, Map<String, int>>{};
  bool crossover = false;
  for (final Work work in works) {
    final List<Tag> fandoms = work.fandoms;
    if (fandoms.length > 1) {
      crossover = true;
    }
    for (final Tag fandom in fandoms) {
      fandomCount[fandom.name] = (fandomCount[fandom.name] ?? 0) + 1;
      final Map<String, int> tags =
          tagByFandom.putIfAbsent(fandom.name, () => <String, int>{});
      for (final Tag tag in work.workTags) {
        if (tag.kind == TagKind.fandom) {
          continue;
        }
        tags[tag.name] = (tags[tag.name] ?? 0) + 1;
      }
    }
  }
  final List<String> topFandoms = fandomCount.keys.toList()
    ..sort((String a, String b) => fandomCount[b]!.compareTo(fandomCount[a]!));

  final List<List<SheetCell>> statRows = <List<SheetCell>>[
    _header(<String>['Fandom', 'Works', 'Tag', 'Works with tag']),
    if (crossover)
      <SheetCell>[
        const SheetCell.text('Crossover works are counted under each fandom',
            bold: true),
      ],
    for (final String fandom in topFandoms)
      for (final MapEntry<String, int> entry
          in (tagByFandom[fandom]!.entries.toList()
            ..sort((MapEntry<String, int> a, MapEntry<String, int> b) =>
                b.value.compareTo(a.value))))
        <SheetCell>[
          SheetCell.text(fandom),
          SheetCell.number(fandomCount[fandom]!),
          SheetCell.text(entry.key),
          SheetCell.number(entry.value),
        ],
  ];
  final Sheet stats = Sheet(
    name: 'Fandom and Tag Stats',
    rows: statRows,
    autoFilter: true,
    widths: <double>[30, 8, 40, 14],
  );

  final List<String> squares = bingoSquares ??
      <String>[for (final List<String> row in kDefaultBingo) ...row];
  final Sheet bingo = Sheet(
    name: 'Reading Bingo',
    freezeHeader: false,
    widths: <double>[24, 24, 24, 24, 24],
    rows: <List<SheetCell>>[
      for (int row = 0; row < 5; row++)
        <SheetCell>[
          for (int col = 0; col < 5; col++)
            SheetCell.text(
                row * 5 + col < squares.length ? squares[row * 5 + col] : '',
                bold: row == 2 && col == 2),
        ],
    ],
  );

  return WorkbookBuilder(<Sheet>[
    dashboard,
    storyLog,
    currently,
    wipSheet,
    tbrSheet,
    goals,
    stats,
    bingo,
  ]).build();
}
