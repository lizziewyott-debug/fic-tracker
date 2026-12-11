/// The saved 5x5 Reading Bingo card. My own record only: nothing leaves the
/// device and nothing is sent to AO3.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';

class BingoSquare {
  const BingoSquare(this.text, {this.done = false});

  final String text;
  final bool done;

  BingoSquare copyWith({String? text, bool? done}) =>
      BingoSquare(text ?? this.text, done: done ?? this.done);

  Map<String, Object?> toJson() =>
      <String, Object?>{'text': text, 'done': done};

  static BingoSquare fromJson(Object? value) {
    if (value is Map) {
      return BingoSquare(
        (value['text'] ?? '').toString(),
        done: value['done'] == true,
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

class BingoCard {
  BingoCard(List<BingoSquare> squares)
      : squares = List<BingoSquare>.unmodifiable(squares);

  factory BingoCard.fresh() => BingoCard(<BingoSquare>[
        for (final String text in kDefaultBingoSquares)
          BingoSquare(text, done: text == 'FREE SPACE'),
      ]);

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
  BingoCard toggle(int index) {
    if (index < 0 || index >= squares.length) {
      return this;
    }
    if (squares[index].text == 'FREE SPACE') {
      return this;
    }
    final List<BingoSquare> next = <BingoSquare>[...squares];
    final BingoSquare square = next[index];
    next[index] = square.copyWith(done: !square.done);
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
