import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_track_evo/services/backup_service.dart';

void main() {
  final sectionMap = {
    'id': 's1',
    'user_id': 'u1',
    'name': 'Раздел',
    'position': 0,
    'created_at': '2026-12-24T10:00:00Z',
  };
  final cardMap = {
    'id': 'c1',
    'section_id': 's1',
    'user_id': 'u1',
    'title': 'Карточка',
    'description': '',
    'status': 'todo',
    'color': 'grey',
    'image_path': 'u1/c1.png',
    'position': 0,
    'created_at': '2026-12-24T10:00:00Z',
    'deadline': '2026-12-30T15:00:00Z',
  };

  String backupJson({Map<String, dynamic>? extra}) => jsonEncode({
        'format': BackupService.format,
        'version': 1,
        'sections': [sectionMap],
        'cards': [cardMap],
        'archived': [],
        'images': {'u1/c1.png': base64Encode([1, 2, 3])},
        ...?extra,
      });

  group('BackupService.parse', () {
    test('чужой формат отклоняется', () {
      expect(() => BackupService.parse('{}', 'u2'), throwsFormatException);
      expect(
        () => BackupService.parse(jsonEncode({'format': 'other'}), 'u2'),
        throwsFormatException,
      );
    });

    test('пустой файл отклоняется', () {
      expect(
        () => BackupService.parse(
            jsonEncode({'format': BackupService.format}), 'u2'),
        throwsFormatException,
      );
    });

    test('записи и пути картинок переписываются на текущего пользователя', () {
      final data = BackupService.parse(backupJson(), 'u2');
      expect(data.sections.single.userId, 'u2');
      final card = data.cards.single;
      expect(card.userId, 'u2');
      expect(card.imagePath, 'u2/c1.png');
      expect(card.deadline, DateTime.utc(2026, 12, 30, 15));
      expect(data.images['u2/c1.png'], [1, 2, 3]);
    });

    test('архивные карточки попадают в общий список', () {
      final archived = {...cardMap, 'id': 'c2', 'archived_at': '2026-12-25T10:00:00Z'};
      final data = BackupService.parse(
          backupJson(extra: {'archived': [archived]}), 'u2');
      expect(data.cards.length, 2);
      expect(data.cards.where((c) => c.isArchived).length, 1);
    });

    test('битая картинка пропускается, карточка остаётся', () {
      final data = BackupService.parse(
          backupJson(extra: {'images': {'u1/c1.png': '!!!'}}), 'u2');
      expect(data.cards.single.imagePath, 'u2/c1.png');
      expect(data.images, isEmpty);
    });
  });
}
