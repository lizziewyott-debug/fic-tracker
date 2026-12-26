/// My own reading challenges: goals by story count, words or fandom, with a
/// progress bar for each one.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';
import '../export/csv_export.dart' show csvField;
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import 'dashboard_stats.dart';

enum ChallengeKind {
  stories('Stories'),
  words('Words'),
  fandom('Stories from a fandom');

  const ChallengeKind(this.label);

  final String label;

  static ChallengeKind fromName(Object? value) {
    for (final ChallengeKind kind in ChallengeKind.values) {
      if (kind.name == value?.toString()) {
        return kind;
      }
    }
    return ChallengeKind.stories;
  }
}

/// One challenge I set myself.
class ReadingChallenge {
  const ReadingChallenge({
    required this.id,
    required this.name,
    required this.kind,
    required this.target,
    this.fandom = '',
    required this.year,
  });

  final String id;
  final String name;
  final ChallengeKind kind;

  /// How many stories or words I want to reach. Never below 1.
  final int target;

  /// The fandom name for [ChallengeKind.fandom]. Ignored for other kinds.
  final String fandom;

  /// The year whose finished fics count towards this challenge.
  final int year;

  ReadingChallenge copyWith({
    String? name,
    ChallengeKind? kind,
    int? target,
    String? fandom,
    int? year,
  }) =>
      ReadingChallenge(
        id: id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        target: target ?? this.target,
        fandom: fandom ?? this.fandom,
        year: year ?? this.year,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'kind': kind.name,
        'target': target,
        'fandom': fandom,
        'year': year,
      };

  static ReadingChallenge? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = '${value['id'] ?? ''}'.trim();
    final String name = '${value['name'] ?? ''}'.trim();
    if (id.isEmpty || name.isEmpty) {
      return null;
    }
    final Object? rawTarget = value['target'];
    final int target = rawTarget is num ? rawTarget.toInt() : 1;
    final Object? rawYear = value['year'];
    final int year = rawYear is num ? rawYear.toInt() : DateTime.now().year;
    return ReadingChallenge(
      id: id,
      name: name,
      kind: ChallengeKind.fromName(value['kind']),
      target: target < 1 ? 1 : target,
      fandom: '${value['fandom'] ?? ''}'.trim(),
      year: year < 1000 || year > 9999 ? DateTime.now().year : year,
    );
  }
}

/// A challenge with how far I have got.
class ChallengeProgress {
  const ChallengeProgress({
    required this.challenge,
    required this.current,
  });

  final ReadingChallenge challenge;
  final int current;

  int get target => challenge.target;

  bool get done => current >= target;

  double get fraction =>
      target <= 0 ? 0 : (current / target).clamp(0.0, 1.0).toDouble();

  /// How many more I need. Zero when the challenge is done.
  int get remaining => current >= target ? 0 : target - current;

  static ChallengeProgress of(ReadingChallenge challenge, List<Work> works) {
    int current = 0;
    final String wanted = challenge.fandom.trim().toLowerCase();
    for (final Work work in works) {
      final DateTime? when = finishedOn(work);
      if (when == null || when.year != challenge.year) {
        continue;
      }
      switch (challenge.kind) {
        case ChallengeKind.stories:
          current++;
        case ChallengeKind.words:
          current += work.wordCount ?? 0;
        case ChallengeKind.fandom:
          if (wanted.isEmpty) {
            continue;
          }
          final bool matches = work.tags.any((Tag tag) =>
              tag.kind == TagKind.fandom &&
              tag.name.trim().toLowerCase() == wanted);
          if (matches) {
            current++;
          }
      }
    }
    return ChallengeProgress(challenge: challenge, current: current);
  }
}

/// Where my challenges are kept. The same key is in backups and sync files.
class ChallengesStore {
  ChallengesStore(this._settings);

  final SettingsDao _settings;

  static const String key = 'reading.challenges';

  Future<List<ReadingChallenge>> all() async {
    final String? raw = await _settings.read(key);
    if (raw == null || raw.trim().isEmpty) {
      return <ReadingChallenge>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        return <ReadingChallenge>[];
      }
      final List<ReadingChallenge> result = <ReadingChallenge>[];
      for (final Object? item in decoded) {
        final ReadingChallenge? challenge = ReadingChallenge.fromJson(item);
        if (challenge != null) {
          result.add(challenge);
        }
      }
      return result;
    } on Object {
      return <ReadingChallenge>[];
    }
  }

  Future<void> _save(List<ReadingChallenge> challenges) => _settings.write(
        key,
        jsonEncode(<Object?>[
          for (final ReadingChallenge c in challenges) c.toJson(),
        ]),
      );

  /// Adds a challenge and returns it. A blank name or a target below 1 is
  /// refused with null.
  Future<ReadingChallenge?> add({
    required String name,
    required ChallengeKind kind,
    required int target,
    String fandom = '',
    int? year,
  }) async {
    final String clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty || target < 1) {
      return null;
    }
    final List<ReadingChallenge> current = await all();
    final ReadingChallenge challenge = ReadingChallenge(
      id: 'challenge-${DateTime.now().microsecondsSinceEpoch}',
      name: clean.substring(0, clean.length > 80 ? 80 : clean.length),
      kind: kind,
      target: target,
      fandom: kind == ChallengeKind.fandom ? fandom.trim() : '',
      year: year ?? DateTime.now().year,
    );
    current.add(challenge);
    await _save(current);
    return challenge;
  }

  Future<bool> update(ReadingChallenge challenge) async {
    final List<ReadingChallenge> current = await all();
    final int at =
        current.indexWhere((ReadingChallenge c) => c.id == challenge.id);
    if (at < 0) {
      return false;
    }
    current[at] = challenge;
    await _save(current);
    return true;
  }

  Future<bool> remove(String id) async {
    final List<ReadingChallenge> current = await all();
    final int before = current.length;
    current.removeWhere((ReadingChallenge c) => c.id == id);
    if (current.length == before) {
      return false;
    }
    await _save(current);
    return true;
  }
}

/// Progress for every challenge, in the order I made them.
List<ChallengeProgress> challengeProgress(
  List<ReadingChallenge> challenges,
  List<Work> works,
) =>
    <ChallengeProgress>[
      for (final ReadingChallenge challenge in challenges)
        ChallengeProgress.of(challenge, works),
    ];

/// The column headings of the challenges export.
const List<String> kChallengeHeaders = <String>[
  'Name',
  'What to count',
  'Target',
  'Fandom',
  'Year',
  'Done so far',
  'Progress %',
  'Done?',
];

/// My challenges and their progress as one CSV table, ready for Excel or
/// Google Sheets. The text starts with a byte order mark and uses CRLF.
String challengesCsv(List<ChallengeProgress> items) {
  final StringBuffer buffer = StringBuffer();
  buffer.write('\uFEFF');
  buffer.write(kChallengeHeaders.map(csvField).join(','));
  buffer.write('\r\n');
  for (final ChallengeProgress item in items) {
    final ReadingChallenge challenge = item.challenge;
    buffer.write(<String>[
      challenge.name,
      challenge.kind.label,
      '${challenge.target}',
      challenge.fandom,
      '${challenge.year}',
      '${item.current}',
      '${(item.fraction * 100).round()}',
      item.done ? 'Yes' : 'No',
    ].map(csvField).join(','));
    buffer.write('\r\n');
  }
  return buffer.toString();
}
