/// Reading Bingo: cards, templates, automatic marks and the yearly archive.
///
/// My own record only: nothing leaves the device and nothing is sent to AO3.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
import '../models/work.dart';

class BingoSquare {
  const BingoSquare(
    this.text, {
    this.done = false,
    this.manual,
    this.rule = '',
  });

  final String text;
  final bool done;

  /// My own choice: true means marked, false means not marked, null means the
  /// square follows its automatic rule.
  final bool? manual;

  /// An optional tag word this square looks for. Empty uses the built-in rule.
  final String rule;

  BingoSquare copyWith({
    String? text,
    bool? done,
    bool? manual,
    bool clearManual = false,
    String? rule,
  }) =>
      BingoSquare(
        text ?? this.text,
        done: done ?? this.done,
        manual: clearManual ? null : (manual ?? this.manual),
        rule: rule ?? this.rule,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'text': text,
        'done': done,
        'manual': manual,
        if (rule.trim().isNotEmpty) 'rule': rule.trim(),
      };

  static BingoSquare fromJson(Object? value) {
    if (value is Map) {
      final String text = (value['text'] ?? '').toString();
      final bool done = value['done'] == true;
      final bool hasManual = value.containsKey('manual');
      final Object? manual = value['manual'];
      return BingoSquare(
        text,
        done: done,
        // A mark saved by the old single-card version has no manual field.
        // Keep that mark as my own choice so auto rules cannot erase it.
        manual: hasManual
            ? (manual is bool ? manual : null)
            : (done && text != 'FREE SPACE' ? true : null),
        rule: (value['rule'] ?? '').toString(),
      );
    }
    return const BingoSquare('');
  }
}

/// The squares from MASTER_PROMPT.md, row by row.
const List<String> kDefaultBingoSquares = <String>[
  'Rarepair',
  'Under 5k',
  'Over 100k',
  'New-to-you fandom',
  'Enemies to lovers',
  'Fake dating',
  'Podfic or fanart-inspired',
  'Canon divergence AU',
  'Found family',
  'Five+1',
  'Epistolary',
  'Time travel/fix-it',
  'FREE SPACE',
  'Hurt/comfort',
  'Recced by a friend',
  'Modern AU',
  'Soulmate AU',
  'Finished in one sitting',
  'Crossover',
  'Slow burn (20+ chapters)',
  'Has fanart',
  'WIP caught up on',
  'Historical AU',
  'Non-English or translated',
  "Rival fandom's big ship",
];

/// Words that count as a match for a built-in square.
const Map<String, List<String>> _bingoTagAliases = <String, List<String>>{
  'enemies to lovers': <String>['enemies to lovers', 'enemies-to-lovers'],
  'fake dating': <String>['fake dating', 'fake-dating'],
  'canon divergence au': <String>['canon divergence', 'canon-divergence'],
  'found family': <String>['found family', 'found-family'],
  'five+1': <String>['five+1', '5+1', '5 + 1', 'five + 1'],
  'epistolary': <String>['epistolary', 'letter', 'letters'],
  'time travel/fix-it': <String>[
    'time travel',
    'time-travel',
    'fix-it',
    'fix it',
  ],
  'hurt/comfort': <String>['hurt/comfort', 'hurt-comfort', 'hurt comfort'],
  'modern au': <String>['modern au', 'modern setting', 'modern-day'],
  'soulmate au': <String>['soulmate'],
  'historical au': <String>['historical'],
  'crossover': <String>['crossover'],
  'has fanart': <String>['fanart', 'fan art'],
  'podfic or fanart-inspired': <String>['podfic', 'fanart', 'fan art'],
  'non-english or translated': <String>['translated', 'translation'],
  'rare pair': <String>['rare pair', 'rarepair', 'rare-pair'],
  'rarepair': <String>['rare pair', 'rarepair', 'rare-pair'],
  "rival fandom's big ship": <String>['rival fandom'],
  'slow burn (20+ chapters)': <String>['slow burn'],
};

/// True when [square] can mark itself from my library and reading data.
bool bingoSquareAutoMatches(BingoSquare square, List<Work> works) {
  final String text = square.text.trim().toLowerCase();
  if (text == 'free space') {
    return true;
  }
  bool tagHas(String needle) {
    final String clean = needle.trim().toLowerCase();
    if (clean.isEmpty) {
      return false;
    }
    return works.any(
      (Work w) => w.tags.any((t) => t.name.toLowerCase().contains(clean)),
    );
  }

  final String rule = square.rule.trim().toLowerCase();
  if (rule.isNotEmpty) {
    return tagHas(rule);
  }
  if (text == 'under 5k') {
    return works.any(
      (Work w) =>
          w.wordCount != null && w.wordCount! > 0 && w.wordCount! < 5000,
    );
  }
  if (text == 'over 100k') {
    return works.any((Work w) => (w.wordCount ?? 0) > 100000);
  }
  if (text == 'new-to-you fandom') {
    final Map<String, int> counts = <String, int>{};
    for (final Work w in works) {
      final Set<String> seen = <String>{};
      for (final tag in w.fandoms) {
        final String name = tag.name.trim().toLowerCase();
        if (name.isNotEmpty && seen.add(name)) {
          counts[name] = (counts[name] ?? 0) + 1;
        }
      }
    }
    return counts.values.any((int n) => n == 1);
  }
  if (text == 'recced by a friend') {
    return works.any((Work w) => (w.recommendedBy ?? '').trim().isNotEmpty);
  }
  if (text == 'finished in one sitting') {
    return works.any((Work w) {
      final DateTime? start = w.dateStarted;
      final DateTime? end = w.dateFinished;
      return start != null &&
          end != null &&
          start.year == end.year &&
          start.month == end.month &&
          start.day == end.day;
    });
  }
  if (text == 'wip caught up on') {
    return works.any(
      (Work w) =>
          w.isWip &&
          w.chaptersPosted != null &&
          w.chaptersPosted! > 0 &&
          w.currentChapter != null &&
          w.currentChapter! >= w.chaptersPosted!,
    );
  }
  if (text == 'non-english or translated') {
    final bool otherLanguage = works.any((Work w) {
      final String language = (w.language ?? '').trim().toLowerCase();
      return language.isNotEmpty && !language.startsWith('english');
    });
    return otherLanguage || tagHas('translated') || tagHas('translation');
  }
  if (text == 'crossover') {
    if (works.any((Work w) => w.fandoms.length >= 2)) {
      return true;
    }
  }
  if (text == 'slow burn (20+ chapters)') {
    if (works.any((Work w) => (w.chaptersPosted ?? 0) >= 20)) {
      return true;
    }
  }
  if (text == 'has fanart') {
    if (tagHas('fanart') || tagHas('fan art')) {
      return true;
    }
  }
  if (text == 'podfic or fanart-inspired') {
    if (tagHas('podfic') || tagHas('fanart') || tagHas('fan art')) {
      return true;
    }
  }
  if (tagHas(text)) {
    return true;
  }
  for (final String alias in _bingoTagAliases[text] ?? const <String>[]) {
    if (tagHas(alias)) {
      return true;
    }
  }
  return false;
}

class BingoCard {
  BingoCard(List<BingoSquare> squares)
      : squares = List<BingoSquare>.unmodifiable(squares);

  factory BingoCard.fresh() => BingoCard(<BingoSquare>[
        for (final String text in kDefaultBingoSquares)
          BingoSquare(text, done: text == 'FREE SPACE'),
      ]);

  factory BingoCard.fromTexts(Iterable<String> texts) {
    final List<String> list = texts.toList();
    return BingoCard(<BingoSquare>[
      for (int i = 0; i < 25; i++)
        BingoSquare(
          i < list.length ? list[i] : '',
          done: i < list.length && list[i] == 'FREE SPACE',
        ),
    ]);
  }

  factory BingoCard.fromJson(Object? value) {
    if (value is List && value.length == 25) {
      return BingoCard(<BingoSquare>[
        for (final Object? square in value) BingoSquare.fromJson(square),
      ]);
    }
    return BingoCard.fresh();
  }

  final List<BingoSquare> squares;

  int get doneCount => squares.where((BingoSquare s) => s.done).length;

  List<Object?> toJson() =>
      <Object?>[for (final BingoSquare square in squares) square.toJson()];

  /// Marks one square done or not done. The free space stays done.
  ///
  /// A tap is always my own choice, so the square stops following its
  /// automatic rule until I clear the override.
  BingoCard toggle(int index) {
    if (index < 0 || index >= squares.length) {
      return this;
    }
    if (squares[index].text == 'FREE SPACE') {
      return this;
    }
    final List<BingoSquare> next = <BingoSquare>[...squares];
    final BingoSquare square = next[index];
    final bool done = !square.done;
    next[index] = square.copyWith(done: done, manual: done);
    return BingoCard(next);
  }

  BingoCard setText(int index, String text) {
    if (index < 0 || index >= squares.length) {
      return this;
    }
    final List<BingoSquare> next = <BingoSquare>[...squares];
    next[index] = next[index].copyWith(text: text.trim());
    return BingoCard(next);
  }

  BingoCard setRule(int index, String rule) {
    if (index < 0 || index >= squares.length) {
      return this;
    }
    final List<BingoSquare> next = <BingoSquare>[...squares];
    next[index] = next[index].copyWith(rule: rule.trim());
    return BingoCard(next);
  }

  /// Removes my override from one square so it follows its rule again.
  BingoCard clearManual(int index) {
    if (index < 0 || index >= squares.length) {
      return this;
    }
    final List<BingoSquare> next = <BingoSquare>[...squares];
    next[index] = next[index].copyWith(clearManual: true);
    return BingoCard(next);
  }

  /// Returns a card where every square without my override follows its
  /// automatic rule. Free space stays marked.
  BingoCard withAutoMarks(List<Work> works) {
    final List<BingoSquare> next = <BingoSquare>[];
    for (final BingoSquare square in squares) {
      if (square.text == 'FREE SPACE') {
        next.add(square.copyWith(done: true, clearManual: true));
        continue;
      }
      if (square.manual != null) {
        next.add(square.copyWith(done: square.manual));
        continue;
      }
      next.add(square.copyWith(done: bingoSquareAutoMatches(square, works)));
    }
    return BingoCard(next);
  }

  BingoCard reset() => BingoCard.fresh();
}

class BingoStore {
  BingoStore(this._settings);

  factory BingoStore.fromSettings(SettingsDao settings) => BingoStore(settings);

  final SettingsDao _settings;

  static const String cardKey = 'bingo.card';

  Future<BingoCard> load() async {
    final String? raw = await _settings.read(cardKey);
    if (raw == null || raw.trim().isEmpty) {
      return BingoCard.fresh();
    }
    try {
      return BingoCard.fromJson(jsonDecode(raw));
    } on FormatException {
      return BingoCard.fresh();
    }
  }

  Future<void> save(BingoCard card) async {
    await _settings.write(cardKey, jsonEncode(card.toJson()));
  }
}

/// One named card for one year. Archived cards go to the past-years list.
class BingoCardData {
  const BingoCardData({
    required this.id,
    required this.name,
    required this.year,
    required this.card,
    this.archived = false,
    this.archivedAt,
  });

  final String id;
  final String name;
  final int year;
  final BingoCard card;
  final bool archived;
  final DateTime? archivedAt;

  BingoCardData copyWith({
    String? name,
    int? year,
    BingoCard? card,
    bool? archived,
    DateTime? archivedAt,
  }) =>
      BingoCardData(
        id: id,
        name: name ?? this.name,
        year: year ?? this.year,
        card: card ?? this.card,
        archived: archived ?? this.archived,
        archivedAt: archivedAt ?? this.archivedAt,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'year': year,
        'card': card.toJson(),
        if (archived) 'archived': true,
        if (archivedAt != null)
          'archivedAt': archivedAt!.millisecondsSinceEpoch,
      };

  static BingoCardData? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = (value['id'] ?? '').toString().trim();
    final String name = (value['name'] ?? '').toString().trim();
    if (id.isEmpty || name.isEmpty) {
      return null;
    }
    final Object? yearValue = value['year'];
    final Object? archivedValue = value['archivedAt'];
    return BingoCardData(
      id: id,
      name: name,
      year: yearValue is num ? yearValue.toInt() : DateTime.now().year,
      card: BingoCard.fromJson(value['card']),
      archived: value['archived'] == true,
      archivedAt: archivedValue is num
          ? DateTime.fromMillisecondsSinceEpoch(archivedValue.toInt())
          : null,
    );
  }
}

/// An editable set of square texts and rules used to start a new card.
class BingoTemplate {
  const BingoTemplate({
    required this.id,
    required this.name,
    required this.squares,
  });

  factory BingoTemplate.classic() => const BingoTemplate(
        id: 'classic',
        name: 'Classic card',
        squares: <BingoSquare>[],
      );

  final String id;
  final String name;

  /// Empty means the classic squares in [kDefaultBingoSquares].
  final List<BingoSquare> squares;

  List<BingoSquare> get effectiveSquares => squares.length == 25
      ? squares
      : <BingoSquare>[
          for (final String text in kDefaultBingoSquares)
            BingoSquare(text, done: false),
        ];

  BingoTemplate copyWith({String? name, List<BingoSquare>? squares}) =>
      BingoTemplate(
        id: id,
        name: name ?? this.name,
        squares: squares ?? this.squares,
      );

  /// A fresh card that uses this template's texts and rules.
  BingoCard toCard() => BingoCard(<BingoSquare>[
        for (final BingoSquare square in effectiveSquares)
          BingoSquare(
            square.text,
            done: square.text == 'FREE SPACE',
            rule: square.rule,
          ),
      ]);

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'squares': <Object?>[
          for (final BingoSquare s in squares)
            <String, Object?>{
              'text': s.text,
              if (s.rule.isNotEmpty) 'rule': s.rule
            },
        ],
      };

  static BingoTemplate? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = (value['id'] ?? '').toString().trim();
    final String name = (value['name'] ?? '').toString().trim();
    if (id.isEmpty || name.isEmpty) {
      return null;
    }
    final List<BingoSquare> squares = <BingoSquare>[];
    final Object? raw = value['squares'];
    if (raw is List) {
      for (final Object? item in raw) {
        if (item is Map) {
          squares.add(BingoSquare(
            (item['text'] ?? '').toString(),
            rule: (item['rule'] ?? '').toString(),
          ));
        } else {
          squares.add(BingoSquare((item ?? '').toString()));
        }
      }
    }
    return BingoTemplate(
      id: id,
      name: name,
      squares: squares.length == 25 ? squares : const <BingoSquare>[],
    );
  }
}

const String kBingoCardsKey = 'bingo.cards';
const String kBingoTemplatesKey = 'bingo.templates';

int _bingoNextId() => DateTime.now().microsecondsSinceEpoch;

/// Reads and writes many cards, templates and the yearly archive.
class BingoLibraryStore {
  BingoLibraryStore(this._settings);

  final SettingsDao _settings;

  /// All cards. If there are none yet, the old single card is used so no card
  /// is lost when the app updates.
  Future<List<BingoCardData>> loadCards() async {
    final String? raw = await _settings.read(kBingoCardsKey);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List && decoded.isNotEmpty) {
          final List<BingoCardData> cards = <BingoCardData>[
            for (final Object? item in decoded)
              if (BingoCardData.fromJson(item) case final BingoCardData c) c,
          ];
          if (cards.isNotEmpty) {
            return cards;
          }
        }
      } on FormatException {
        // Fall back to the old single card below.
      }
    }
    final BingoCard legacy = await BingoStore(_settings).load();
    return <BingoCardData>[
      BingoCardData(
        id: 'legacy-${DateTime.now().year}',
        name: 'My Reading Bingo card',
        year: DateTime.now().year,
        card: legacy,
      ),
    ];
  }

  Future<void> saveCards(List<BingoCardData> cards) async {
    await _settings.write(
      kBingoCardsKey,
      jsonEncode(<Object?>[for (final BingoCardData c in cards) c.toJson()]),
    );
  }

  Future<List<BingoTemplate>> loadTemplates() async {
    final String? raw = await _settings.read(kBingoTemplatesKey);
    if (raw == null || raw.trim().isEmpty) {
      return <BingoTemplate>[BingoTemplate.classic()];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) {
        final List<BingoTemplate> templates = <BingoTemplate>[
          for (final Object? item in decoded)
            if (BingoTemplate.fromJson(item) case final BingoTemplate t) t,
        ];
        if (templates.isNotEmpty) {
          return templates;
        }
      }
    } on FormatException {
      // Use the classic template.
    }
    return <BingoTemplate>[BingoTemplate.classic()];
  }

  Future<void> saveTemplates(List<BingoTemplate> templates) async {
    await _settings.write(
      kBingoTemplatesKey,
      jsonEncode(<Object?>[
        for (final BingoTemplate template in templates) template.toJson(),
      ]),
    );
  }

  /// Makes a new active card and returns the new list.
  static BingoCardData newCard({
    required String name,
    required int year,
    required BingoCard card,
  }) =>
      BingoCardData(
        id: 'bingo-${_bingoNextId()}',
        name: name.trim().isEmpty ? 'Reading Bingo card' : name.trim(),
        year: year,
        card: card,
      );

  static String newTemplateId() => 'template-${_bingoNextId()}';
}
