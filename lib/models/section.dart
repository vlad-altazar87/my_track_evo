class Section {
  const Section({
    required this.id,
    required this.userId,
    required this.name,
    required this.position,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String name;
  final int position;
  final DateTime createdAt;

  factory Section.fromMap(Map<String, dynamic> map) => Section(
        id: map['id'] as String,
        userId: map['user_id'] as String,
        name: map['name'] as String,
        position: (map['position'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.parse(map['created_at'] as String),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'user_id': userId,
        'name': name,
        'position': position,
        'created_at': createdAt.toUtc().toIso8601String(),
      };

  Section copyWith({String? name, int? position}) => Section(
        id: id,
        userId: userId,
        name: name ?? this.name,
        position: position ?? this.position,
        createdAt: createdAt,
      );
}
