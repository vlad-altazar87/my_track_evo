import 'package:flutter_test/flutter_test.dart';
import 'package:my_track_evo/models/notification_settings.dart';
import 'package:my_track_evo/models/task_card.dart';

void main() {
  final baseMap = {
    'id': 'c1',
    'section_id': 's1',
    'user_id': 'u1',
    'title': 'Задача',
    'description': 'Описание',
    'status': 'todo',
    'color': 'grey',
    'image_path': null,
    'created_at': '2026-12-24T10:00:00Z',
    'started_at': null,
    'done_at': null,
    'archived_at': null,
    'position': 0,
  };

  group('TaskCard', () {
    test('fromMap читает все поля', () {
      final card = TaskCard.fromMap(baseMap);
      expect(card.id, 'c1');
      expect(card.status, CardStatus.todo);
      expect(card.color, 'grey');
      expect(card.isArchived, false);
      expect(card.createdAt, DateTime.utc(2026, 12, 24, 10));
    });

    test('неизвестный статус падает в todo', () {
      final card = TaskCard.fromMap({...baseMap, 'status': 'unknown'});
      expect(card.status, CardStatus.todo);
    });

    test('copyWith: попадание в «Готово» ставит doneAt', () {
      final card = TaskCard.fromMap(baseMap);
      final done = card.copyWith(
        status: CardStatus.done,
        doneAt: DateTime.utc(2026, 12, 25),
      );
      expect(done.status, CardStatus.done);
      expect(done.doneAt, DateTime.utc(2026, 12, 25));
    });

    test('copyWith: clearDoneAt снимает отметку', () {
      final card = TaskCard.fromMap({
        ...baseMap,
        'status': 'done',
        'done_at': '2026-12-25T10:00:00Z',
      });
      final moved = card.copyWith(status: CardStatus.doing, clearDoneAt: true);
      expect(moved.doneAt, null);
    });

    test('copyWith: попадание в «В процессе» ставит startedAt', () {
      final card = TaskCard.fromMap(baseMap);
      final doing = card.copyWith(
        status: CardStatus.doing,
        startedAt: DateTime.utc(2026, 12, 25),
      );
      expect(doing.status, CardStatus.doing);
      expect(doing.startedAt, DateTime.utc(2026, 12, 25));
    });

    test('copyWith: clearStartedAt снимает отметку', () {
      final card = TaskCard.fromMap({
        ...baseMap,
        'status': 'doing',
        'started_at': '2026-12-25T10:00:00Z',
      });
      final moved =
          card.copyWith(status: CardStatus.todo, clearStartedAt: true);
      expect(moved.startedAt, null);
    });

    test('архивация ставит archivedAt и isArchived', () {
      final card = TaskCard.fromMap(baseMap);
      final archived =
          card.copyWith(archivedAt: DateTime.utc(2026, 12, 26));
      expect(archived.isArchived, true);
      final restored = archived.copyWith(clearArchivedAt: true);
      expect(restored.isArchived, false);
    });

    test('clearImage убирает картинку', () {
      final card =
          TaskCard.fromMap({...baseMap, 'image_path': 'u1/c1.png'});
      expect(card.copyWith(clearImage: true).imagePath, null);
    });

    test('deadline читается, пишется и снимается', () {
      final card = TaskCard.fromMap(
          {...baseMap, 'deadline': '2026-12-30T15:00:00Z'});
      expect(card.deadline, DateTime.utc(2026, 12, 30, 15));
      expect(card.toMap()['deadline'], '2026-12-30T15:00:00.000Z');
      expect(card.copyWith(clearDeadline: true).deadline, null);
      final changed = card.copyWith(deadline: DateTime.utc(2027, 1, 1));
      expect(changed.deadline, DateTime.utc(2027, 1, 1));
    });

    test('распорядок дня читается и снимается', () {
      final card = TaskCard.fromMap(
          {...baseMap, 'schedule_start': 540, 'schedule_end': 600});
      expect(card.inSchedule, true);
      final removed = card.copyWith(
          clearScheduleStart: true, clearScheduleEnd: true);
      expect(removed.inSchedule, false);
    });
  });

  group('NotificationSettings', () {
    test('значения по умолчанию', () {
      const s = NotificationSettings();
      expect(s.deadlineRemindMinutes, 60);
      expect(s.deadlinePush, true);
      expect(s.deadlineEmail, false);
      expect(s.scheduleRemindMinutes, 15);
      expect(s.schedulePush, true);
      expect(s.scheduleEmail, false);
    });

    test('fromMap/toMap сохраняют значения', () {
      const s = NotificationSettings(
        deadlineRemindMinutes: 30,
        deadlineEmail: true,
        scheduleRemindMinutes: 5,
        schedulePush: false,
        tzOffsetMinutes: 180,
      );
      final restored = NotificationSettings.fromMap(s.toMap());
      expect(restored.deadlineRemindMinutes, 30);
      expect(restored.deadlineEmail, true);
      expect(restored.scheduleRemindMinutes, 5);
      expect(restored.schedulePush, false);
      expect(restored.tzOffsetMinutes, 180);
    });

    test('fromMap с пустой картой даёт значения по умолчанию', () {
      final s = NotificationSettings.fromMap({});
      expect(s.deadlineRemindMinutes, 60);
      expect(s.schedulePush, true);
    });
  });

  group('CardStatus', () {
    test('названия столбцов', () {
      expect(CardStatus.todo.title, 'Сделать');
      expect(CardStatus.doing.title, 'В процессе');
      expect(CardStatus.done.title, 'Готово');
    });

    test('подписи состояния карточки', () {
      expect(CardStatus.todo.stateLabel, 'Создана');
      expect(CardStatus.doing.stateLabel, 'В процессе');
      expect(CardStatus.done.stateLabel, 'Готово');
    });
  });
}
