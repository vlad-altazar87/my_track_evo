import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/notification_settings.dart';
import '../models/section.dart';
import '../models/task_card.dart';

/// CRUD разделов и карточек в Supabase.
class DataService {
  DataService(this._client);

  final SupabaseClient _client;

  String get _uid => _client.auth.currentUser!.id;

  // ---------- Разделы ----------

  Future<List<Section>> fetchSections() async {
    final rows = await _client
        .from('sections')
        .select()
        .eq('user_id', _uid)
        .order('position');
    return rows.map(Section.fromMap).toList();
  }

  Future<Section> createSection(String name, int position) async {
    final row = await _client
        .from('sections')
        .insert({'user_id': _uid, 'name': name, 'position': position})
        .select()
        .single();
    return Section.fromMap(row);
  }

  /// Полная запись раздела (в т.ч. офлайн-созданного с клиентским id).
  Future<void> upsertSection(Section section) =>
      _client.from('sections').upsert(section.toMap());

  Future<void> renameSection(String id, String name) =>
      _client.from('sections').update({'name': name}).eq('id', id);

  Future<void> deleteSection(String id) =>
      _client.from('sections').delete().eq('id', id);

  /// Сохранение порядка разделов после перетаскивания.
  Future<void> updateSectionPositions(Map<String, int> positions) async {
    await Future.wait(positions.entries.map((e) =>
        _client.from('sections').update({'position': e.value}).eq('id', e.key)));
  }

  // ---------- Карточки ----------

  Future<List<TaskCard>> fetchCards({bool archived = false}) async {
    final query = _client.from('cards').select().eq('user_id', _uid);
    final rows = archived
        ? await query.not('archived_at', 'is', null).order('archived_at', ascending: false)
        : await query.filter('archived_at', 'is', null).order('position');
    return rows.map(TaskCard.fromMap).toList();
  }

  Future<TaskCard> createCard({
    required String sectionId,
    required String title,
    required String description,
    required CardStatus status,
    required String color,
    required double position,
    int? scheduleStart,
    int? scheduleEnd,
    DateTime? deadline,
  }) async {
    final now = DateTime.now().toUtc();
    final row = await _client
        .from('cards')
        .insert({
          'section_id': sectionId,
          'user_id': _uid,
          'title': title,
          'description': description,
          'status': status.dbValue,
          'color': color,
          'position': position,
          'created_at': now.toIso8601String(),
          if (status == CardStatus.doing)
            'started_at': now.toIso8601String(),
          if (status == CardStatus.done) 'done_at': now.toIso8601String(),
          'schedule_start': scheduleStart,
          'schedule_end': scheduleEnd,
          'deadline': deadline?.toUtc().toIso8601String(),
        })
        .select()
        .single();
    return TaskCard.fromMap(row);
  }

  Future<TaskCard> updateCard(TaskCard card) async {
    final row = await _client
        .from('cards')
        .update({
          'title': card.title,
          'description': card.description,
          'status': card.status.dbValue,
          'color': card.color,
          'started_at': card.startedAt?.toIso8601String(),
          'done_at': card.doneAt?.toIso8601String(),
          'archived_at': card.archivedAt?.toIso8601String(),
          'position': card.position,
          'section_id': card.sectionId,
          'schedule_start': card.scheduleStart,
          'schedule_end': card.scheduleEnd,
          'deadline': card.deadline?.toUtc().toIso8601String(),
        })
        .eq('id', card.id)
        .select()
        .single();
    return TaskCard.fromMap(row);
  }

  /// Полная запись карточки (в т.ч. офлайн-созданной с клиентским id).
  Future<void> upsertCard(TaskCard card) =>
      _client.from('cards').upsert(card.toMap());

  Future<TaskCard> archiveCard(TaskCard card) => updateCard(
      card.copyWith(archivedAt: DateTime.now().toUtc()));

  Future<TaskCard> restoreCard(TaskCard card) =>
      updateCard(card.copyWith(clearArchivedAt: true));

  Future<void> deleteCard(String id) =>
      _client.from('cards').delete().eq('id', id);

  /// Сохранение порядка карточек в столбце после перетаскивания.
  Future<void> updateCardPositions(Map<String, double> positions) async {
    await Future.wait(positions.entries.map((e) =>
        _client.from('cards').update({'position': e.value}).eq('id', e.key)));
  }

  // ---------- Настройки оповещений ----------

  Future<NotificationSettings?> fetchNotificationSettings() async {
    final row = await _client
        .from('notification_settings')
        .select()
        .eq('user_id', _uid)
        .maybeSingle();
    return row == null ? null : NotificationSettings.fromMap(row);
  }

  Future<void> upsertNotificationSettings(NotificationSettings settings) {
    final map = <String, dynamic>{'user_id': _uid, ...settings.toMap()};
    // Не затираем общую отметку дня распорядка, если она ещё не известна
    // (например, сразу после установки приложения).
    if (map['schedule_cleared_day'] == null) {
      map.remove('schedule_cleared_day');
    }
    return _client.from('notification_settings').upsert(map);
  }

  /// Общая для всех устройств отметка дня (yyyy-MM-dd), за который
  /// распорядок актуален или уже очищен. Upsert меняет только эту колонку.
  Future<void> markScheduleClearedDay(String day) =>
      _client.from('notification_settings').upsert({
        'user_id': _uid,
        'schedule_cleared_day': day,
      });

  // ---------- Поиск по всем разделам, включая архивы ----------

  Future<List<TaskCard>> searchCards(String query) async {
    final pattern = '%${query.replaceAll('%', '\\%')}%';
    final rows = await _client
        .from('cards')
        .select()
        .eq('user_id', _uid)
        .or('title.ilike.$pattern,description.ilike.$pattern')
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map(TaskCard.fromMap).toList();
  }
}
