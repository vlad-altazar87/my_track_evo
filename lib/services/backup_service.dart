import 'dart:convert';
import 'dart:typed_data';

import '../models/section.dart';
import '../models/task_card.dart';
import '../state/app_state.dart';
import 'storage_service.dart';

/// Результат разбора файла резервной копии.
class BackupData {
  const BackupData({
    required this.sections,
    required this.cards,
    required this.images,
    required this.skippedImages,
  });

  final List<Section> sections;

  /// Активные и архивные карточки вместе.
  final List<TaskCard> cards;

  /// Путь в Storage (уже переписан на текущего пользователя) -> байты.
  final Map<String, Uint8List> images;

  /// Сколько картинок не удалось включить в экспорт (не было в кэше/сети).
  final int skippedImages;
}

/// Экспорт и импорт базы для бэкапа (кнопки в настройках Windows).
/// Формат: JSON со всеми разделами, карточками, архивом
/// и картинками в base64.
class BackupService {
  BackupService(this._state, this._storage);

  final AppState _state;
  final StorageService _storage;

  static const format = 'my-track-evo-backup';

  Future<String> exportJson() async {
    final images = <String, String>{};
    var skipped = 0;
    for (final card in [..._state.cards, ..._state.archivedCards]) {
      final path = card.imagePath;
      if (path == null || images.containsKey(path)) continue;
      try {
        images[path] = base64Encode(await _storage.downloadImage(path));
      } catch (_) {
        skipped++;
      }
    }
    return jsonEncode({
      'format': format,
      'version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'sections': _state.sections.map((s) => s.toMap()).toList(),
      'cards': _state.cards.map((c) => c.toMap()).toList(),
      'archived': _state.archivedCards.map((c) => c.toMap()).toList(),
      'images': images,
      'skipped_images': skipped,
    });
  }

  /// Разбор и проверка файла. Все записи переписываются на текущего
  /// пользователя (uid), чтобы импорт работал и в другой профиль.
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
    final images = <String, Uint8List>{};
    final rawImages = (decoded['images'] as Map? ?? {});
    String remapPath(String path) {
      final slash = path.indexOf('/');
      return slash < 0 ? '$uid/$path' : '$uid${path.substring(slash)}';
    }

    for (final key in ['cards', 'archived']) {
      for (final m in (decoded[key] as List? ?? [])) {
        final map = Map<String, dynamic>.from(m as Map);
        map['user_id'] = uid;
        final oldPath = map['image_path'] as String?;
        if (oldPath != null) {
          final newPath = remapPath(oldPath);
          map['image_path'] = newPath;
          final raw = rawImages[oldPath];
          if (raw is String) {
            try {
              images[newPath] = base64Decode(raw);
            } catch (_) {}
          }
        }
        cards.add(TaskCard.fromMap(map));
      }
    }
    if (sections.isEmpty && cards.isEmpty) {
      throw const FormatException('Файл резервной копии пуст');
    }
    return BackupData(
      sections: sections,
      cards: cards,
      images: images,
      skippedImages: (decoded['skipped_images'] as num?)?.toInt() ?? 0,
    );
  }
}
