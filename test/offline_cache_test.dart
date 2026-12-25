import 'package:flutter_test/flutter_test.dart';
import 'package:my_track_evo/models/section.dart';
import 'package:my_track_evo/models/task_card.dart';
import 'package:my_track_evo/services/local_cache_service.dart';

void main() {
  final cardMap = {
    'id': 'c1',
    'section_id': 's1',
    'user_id': 'u1',
    'title': 'Задача',
    'description': '',
    'status': 'todo',
    'color': 'grey',
    'image_path': null,
    'created_at': '2026-12-25T10:00:00Z',
    'started_at': null,
    'done_at': null,
    'archived_at': null,
    'position': 0,
    'schedule_start': 540,
    'schedule_end': 600,
  };

  group('Распорядок дня', () {
    test('fromMap читает schedule_start/schedule_end', () {
      final card = TaskCard.fromMap(cardMap);
      expect(card.scheduleStart, 540);
      expect(card.scheduleEnd, 600);
      expect(card.inSchedule, true);
    });

    test('без полей расписания карточка не в распорядке', () {
      final card = TaskCard.fromMap({
        ...cardMap,
        'schedule_start': null,
        'schedule_end': null,
      });
      expect(card.inSchedule, false);
    });

    test('copyWith: установка и снятие расписания', () {
      final card = TaskCard.fromMap(cardMap);
      final moved = card.copyWith(scheduleStart: 600, scheduleEnd: 660);
      expect(moved.scheduleStart, 600);
      expect(moved.scheduleEnd, 660);
      final removed = moved.copyWith(
          clearScheduleStart: true, clearScheduleEnd: true);
      expect(removed.inSchedule, false);
    });

    test('toMap/fromMap сохраняет все поля', () {
      final card = TaskCard.fromMap(cardMap);
      final restored = TaskCard.fromMap(card.toMap());
      expect(restored.id, card.id);
      expect(restored.scheduleStart, card.scheduleStart);
      expect(restored.createdAt, card.createdAt);
    });
  });

  group('CacheSnapshot', () {
    test('JSON-снимок переживает запись и чтение', () {
      final snap = CacheSnapshot(
        sections: [
          Section(
            id: 's1',
            userId: 'u1',
            name: 'Раздел',
            position: 0,
            createdAt: DateTime.utc(2026, 12, 25),
          ),
        ],
        cards: [TaskCard.fromMap(cardMap)],
        dirtyCards: {'c1'},
        deletedSections: {'s-old'},
        pendingImages: {'u1/c1.png': '/tmp/c1.png'},
      );
      expect(snap.hasPending, true);
      final restored = CacheSnapshot.fromJson(snap.toJson());
      expect(restored.sections.single.name, 'Раздел');
      expect(restored.cards.single.scheduleStart, 540);
      expect(restored.dirtyCards, {'c1'});
      expect(restored.deletedSections, {'s-old'});
      expect(restored.pendingImages['u1/c1.png'], '/tmp/c1.png');
      restored.clearPending();
      expect(restored.hasPending, false);
    });
  });
}
