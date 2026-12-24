import 'package:supabase_flutter/supabase_flutter.dart';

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

  Future<void> renameSection(String id, String name) =>
      _client.from('sections').update({'name': name}).eq('id', id);

  Future<void> deleteSection(String id) =>
      _client.from('sections').delete().eq('id', id);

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
          'image_path': card.imagePath,
          'started_at': card.startedAt?.toIso8601String(),
          'done_at': card.doneAt?.toIso8601String(),
          'archived_at': card.archivedAt?.toIso8601String(),
          'position': card.position,
          'section_id': card.sectionId,
        })
        .eq('id', card.id)
        .select()
        .single();
    return TaskCard.fromMap(row);
  }

  /// Перемещение между столбцами: при попадании в «В процессе» ставится
  /// started_at, при попадании в «Готово» — done_at; при уходе из столбца
  /// соответствующая отметка снимается.
  Future<TaskCard> moveCard(TaskCard card, CardStatus status, double position) {
    final now = DateTime.now().toUtc();
    return updateCard(card.copyWith(
      status: status,
      position: position,
      startedAt: status == CardStatus.doing ? now : null,
      clearStartedAt: status != CardStatus.doing,
      doneAt: status == CardStatus.done ? now : null,
      clearDoneAt: status != CardStatus.done,
    ));
  }

  Future<TaskCard> archiveCard(TaskCard card) => updateCard(
      card.copyWith(archivedAt: DateTime.now().toUtc()));

  Future<TaskCard> restoreCard(TaskCard card) =>
      updateCard(card.copyWith(clearArchivedAt: true));

  Future<void> deleteCard(String id) =>
      _client.from('cards').delete().eq('id', id);

  // ---------- Поиск по всем разделам ----------

  Future<List<TaskCard>> searchCards(String query) async {
    final pattern = '%${query.replaceAll('%', '\\%')}%';
    final rows = await _client
        .from('cards')
        .select()
        .eq('user_id', _uid)
        .filter('archived_at', 'is', null)
        .or('title.ilike.$pattern,description.ilike.$pattern')
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map(TaskCard.fromMap).toList();
  }
}
