enum CardStatus { todo, doing, done }

extension CardStatusX on CardStatus {
  String get dbValue => name;

  String get title => switch (this) {
        CardStatus.todo => 'Сделать',
        CardStatus.doing => 'В процессе',
        CardStatus.done => 'Готово',
      };

  /// Текущее состояние карточки для видов «Список» и «Плитка».
  String get stateLabel => switch (this) {
        CardStatus.todo => 'Создана',
        CardStatus.doing => 'В процессе',
        CardStatus.done => 'Готово',
      };

  static CardStatus fromDb(String value) =>
      CardStatus.values.firstWhere((s) => s.name == value,
          orElse: () => CardStatus.todo);
}

class TaskCard {
  const TaskCard({
    required this.id,
    required this.sectionId,
    required this.userId,
    required this.title,
    required this.description,
    required this.status,
    required this.color,
    required this.imagePath,
    required this.createdAt,
    required this.startedAt,
    required this.doneAt,
    required this.archivedAt,
    required this.position,
  });

  final String id;
  final String sectionId;
  final String userId;
  final String title;
  final String description;
  final CardStatus status;

  /// Имя одного из 10 базовых цветов (см. AppCardColors).
  final String color;

  /// Путь к картинке в бакете Supabase Storage, null если картинки нет.
  final String? imagePath;

  final DateTime createdAt;
  final DateTime? startedAt;
  final DateTime? doneAt;
  final DateTime? archivedAt;
  final double position;

  bool get isArchived => archivedAt != null;

  factory TaskCard.fromMap(Map<String, dynamic> map) => TaskCard(
        id: map['id'] as String,
        sectionId: map['section_id'] as String,
        userId: map['user_id'] as String,
        title: map['title'] as String? ?? '',
        description: map['description'] as String? ?? '',
        status: CardStatusX.fromDb(map['status'] as String? ?? 'todo'),
        color: map['color'] as String? ?? 'grey',
        imagePath: map['image_path'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
        startedAt: map['started_at'] == null
            ? null
            : DateTime.parse(map['started_at'] as String),
        doneAt: map['done_at'] == null
            ? null
            : DateTime.parse(map['done_at'] as String),
        archivedAt: map['archived_at'] == null
            ? null
            : DateTime.parse(map['archived_at'] as String),
        position: (map['position'] as num?)?.toDouble() ?? 0,
      );

  TaskCard copyWith({
    String? sectionId,
    String? title,
    String? description,
    CardStatus? status,
    String? color,
    String? imagePath,
    bool clearImage = false,
    DateTime? startedAt,
    bool clearStartedAt = false,
    DateTime? doneAt,
    bool clearDoneAt = false,
    DateTime? archivedAt,
    bool clearArchivedAt = false,
    double? position,
  }) =>
      TaskCard(
        id: id,
        sectionId: sectionId ?? this.sectionId,
        userId: userId,
        title: title ?? this.title,
        description: description ?? this.description,
        status: status ?? this.status,
        color: color ?? this.color,
        imagePath: clearImage ? null : (imagePath ?? this.imagePath),
        createdAt: createdAt,
        startedAt:
            clearStartedAt ? null : (startedAt ?? this.startedAt),
        doneAt: clearDoneAt ? null : (doneAt ?? this.doneAt),
        archivedAt:
            clearArchivedAt ? null : (archivedAt ?? this.archivedAt),
        position: position ?? this.position,
      );
}
