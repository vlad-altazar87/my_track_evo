import 'dart:convert';

import '../models/section.dart';
import '../models/task_card.dart';
import '../state/app_state.dart';

/// Результат разбора файла резервной копии.
class BackupData {
  const BackupData({
    required this.sections,
    required this.cards,
  });

  final List<Section> sections;

  /// Активные и архивные карточки вместе.
  final List<TaskCard> cards;
}

/// Экспорт и импорт базы для бэкапа (кнопки в настройках Windows).
/// Формат: JSON со всеми разделами, карточками и архивом.
class BackupService {
  BackupService(this._state);

  final AppState _state;

  static const format = 'my-track-evo-backup';

  Future<String> exportJson() async {
    return jsonEncode({
      'format': format,
      'version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'sections': _state.sections.map((s) => s.toMap()).toList(),
      'cards': _state.cards.map((c) => c.toMap()).toList(),
      'archived': _state.archivedCards.map((c) => c.toMap()).toList(),
    });
  }

  /// Разбор и проверка файла. Все записи переписываются на текущего
  /// пользователя (uid), чтобы импорт работал и в другой профиль.
  /// Старые копии с картинками импортируются без них.
  static BackupData parse(String source, String uid) {
    final dynamic decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> || decoded['format'] != format) {
      throw const FormatException('Это не файл резервной копии My Track Evo');
    }
    final sections = <Section>[];
    for (final m in (decoded['sections'] as List? ?? [])) {
      final map = Map<String, dynamic>.from(m as Map);
      map['user_id'] = uid;
      sections.add(Section.fromMap(map));
    }
    final cards = <TaskCard>[];
    for (final key in ['cards', 'archived']) {
      for (final m in (decoded[key] as List? ?? [])) {
        final map = Map<String, dynamic>.from(m as Map);
        map['user_id'] = uid;
        cards.add(TaskCard.fromMap(map));
      }
    }
    if (sections.isEmpty && cards.isEmpty) {
      throw const FormatException('Файл резервной копии пуст');
    }
    return BackupData(sections: sections, cards: cards);
  }
}
