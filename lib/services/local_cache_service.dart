import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/section.dart';
import '../models/task_card.dart';

/// Локальный снимок данных пользователя и очередь офлайн-изменений.
/// «Грязные» строки при появлении связи отправляются в Supabase (upsert),
/// удалённые — удаляются (tombstone).
class CacheSnapshot {
  CacheSnapshot({
    List<Section>? sections,
    List<TaskCard>? cards,
    List<TaskCard>? archived,
    Set<String>? dirtySections,
    Set<String>? dirtyCards,
    Set<String>? deletedSections,
    Set<String>? deletedCards,
  })  : sections = sections ?? [],
        cards = cards ?? [],
        archived = archived ?? [],
        dirtySections = dirtySections ?? {},
        dirtyCards = dirtyCards ?? {},
        deletedSections = deletedSections ?? {},
        deletedCards = deletedCards ?? {};

  List<Section> sections;
  List<TaskCard> cards;
  List<TaskCard> archived;
  Set<String> dirtySections;
  Set<String> dirtyCards;
  Set<String> deletedSections;
  Set<String> deletedCards;

  bool get hasPending =>
      dirtySections.isNotEmpty ||
      dirtyCards.isNotEmpty ||
      deletedSections.isNotEmpty ||
      deletedCards.isNotEmpty;

  void clearPending() {
    dirtySections.clear();
    dirtyCards.clear();
    deletedSections.clear();
    deletedCards.clear();
  }

  Map<String, dynamic> toJson() => {
        'sections': sections.map((s) => s.toMap()).toList(),
        'cards': cards.map((c) => c.toMap()).toList(),
        'archived': archived.map((c) => c.toMap()).toList(),
        'dirtySections': dirtySections.toList(),
        'dirtyCards': dirtyCards.toList(),
        'deletedSections': deletedSections.toList(),
        'deletedCards': deletedCards.toList(),
      };

  factory CacheSnapshot.fromJson(Map<String, dynamic> json) => CacheSnapshot(
        sections: (json['sections'] as List? ?? [])
            .map((m) => Section.fromMap(m as Map<String, dynamic>))
            .toList(),
        cards: (json['cards'] as List? ?? [])
            .map((m) => TaskCard.fromMap(m as Map<String, dynamic>))
            .toList(),
        archived: (json['archived'] as List? ?? [])
            .map((m) => TaskCard.fromMap(m as Map<String, dynamic>))
            .toList(),
        dirtySections:
            (json['dirtySections'] as List? ?? []).cast<String>().toSet(),
        dirtyCards: (json['dirtyCards'] as List? ?? []).cast<String>().toSet(),
        deletedSections:
            (json['deletedSections'] as List? ?? []).cast<String>().toSet(),
        deletedCards:
            (json['deletedCards'] as List? ?? []).cast<String>().toSet(),
      );
}

/// Хранение снимка в файле `<uid>.json`.
class LocalCacheService {
  Directory? _dir;

  Future<Directory?> _cacheDir() async {
    try {
      final dir = _dir ??= await () async {
        final base = await getApplicationSupportDirectory();
        final dir = Directory('${base.path}/offline_cache');
        await dir.create(recursive: true);
        return dir;
      }();
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<CacheSnapshot?> load(String uid) async {
    try {
      final dir = await _cacheDir();
      if (dir == null) return null;
      final file = File('${dir.path}/$uid.json');
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return CacheSnapshot.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String uid, CacheSnapshot snapshot) async {
    try {
      final dir = await _cacheDir();
      if (dir == null) return;
      final file = File('${dir.path}/$uid.json');
      await file.writeAsString(jsonEncode(snapshot.toJson()), flush: true);
    } catch (_) {
      // Кэш — необязательный: без него приложение просто работает онлайн.
    }
  }
}
