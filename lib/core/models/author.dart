/// An author of a work.
library;

class Author {
  const Author({
    this.id,
    required this.name,
    this.ao3Url,
  });

  final int? id;
  final String name;

  /// Link to the author's AO3 profile. Null for a bookmark with no author.
  final String? ao3Url;

  Author copyWith({int? id, String? name, String? ao3Url}) {
    return Author(
      id: id ?? this.id,
      name: name ?? this.name,
      ao3Url: ao3Url ?? this.ao3Url,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'name': name,
      'ao3_url': ao3Url,
    };
  }

  static Author fromMap(Map<String, Object?> map) {
    return Author(
      id: map['id'] as int?,
      name: (map['name'] as String?) ?? '',
      ao3Url: map['ao3_url'] as String?,
    );
  }

  @override
  String toString() => name;
}
