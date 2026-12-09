/// A tag, exactly as AO3 spells it.
library;

import 'enums.dart';

class Tag {
  const Tag({
    this.id,
    required this.name,
    required this.kind,
    this.position = 0,
  });

  final int? id;

  /// The tag text, unchanged. Capitalisation and spacing stay as AO3 sent them.
  final String name;

  final TagKind kind;

  /// Order in which AO3 listed the tag. The first relationship is the main
  /// pairing until the user changes it.
  final int position;

  Tag copyWith({int? id, String? name, TagKind? kind, int? position}) {
    return Tag(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      position: position ?? this.position,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'name': name,
      'kind': kind.dbValue,
      'position': position,
    };
  }

  static Tag fromMap(Map<String, Object?> map) {
    return Tag(
      id: map['id'] as int?,
      name: (map['name'] as String?) ?? '',
      kind: TagKind.fromDb(map['kind']),
      position: (map['position'] as int?) ?? 0,
    );
  }

  @override
  String toString() => name;
}
