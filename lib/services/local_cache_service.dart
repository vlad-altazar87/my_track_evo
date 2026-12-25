import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../models/section.dart';
import '../models/task_card.dart';

/// Локальный снимок данных пользователя и очередь офлайн-изменений.
/// «Грязные» строки при появлении связи отправляются в Supabase (upsert),
/// удалённые — удаляются (tombstone), картинки — догружаются в Storage.
class CacheSnapshot {
  CacheSnapshot({
    List<Section>? sections,
    List<TaskCard>? cards,
    List<TaskCard>? archived,
    Set<String>? dirtySections,
    Set<String>? dirtyCards,
    Set<String>? deletedSections,
    Set<String>? deletedCards,
    Map<String, String>? pendingImages,
  })  : sections = sections ?? [],
        cards = cards ?? [],
        archived = archived ?? [],
        dirtySections = dirtySections ?? {},
        dirtyCards = dirtyCards ?? {},
        deletedSections = deletedSections ?? {},
        deletedCards = deletedCards ?? {},
        pendingImages = pendingImages ?? {};

  List<Section> sections;
  List<TaskCard> cards;
  List<TaskCard> archived;
  Set<String> dirtySections;
  Set<String> dirtyCards;
  Set<String> deletedSections;
  Set<String> deletedCards;

  /// Путь в Storage -> локальный файл с байтами, ожидающими загрузки.
  Map<String, String> pendingImages;

  bool get hasPending =>
      dirtySections.isNotEmpty ||
      dirtyCards.isNotEmpty ||
      deletedSections.isNotEmpty ||
      deletedCards.isNotEmpty ||
      pendingImages.isNotEmpty;

  void clearPending() {
    dirtySections.clear();
    dirtyCards.clear();
    deletedSections.clear();
    deletedCards.clear();
    pendingImages.clear();
  }

  Map<String, dynamic> toJson() => {
        'sections': sections.map((s) => s.toMap()).toList(),
        'cards': cards.map((c) => c.toMap()).toList(),
        'archived': archived.map((c) => c.toMap()).toList(),
        'dirtySections': dirtySections.toList(),
        'dirtyCards': dirtyCards.toList(),
        'deletedSections': deletedSections.toList(),
        'deletedCards': deletedCards.toList(),
        'pendingImages': pendingImages,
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
        pendingImages:
            (json['pendingImages'] as Map? ?? {}).cast<String, String>(),
      );
}

/// Хранение снимка в файле `<uid>.json` и ожидающих картинок на диске.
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

  /// Сохраняет байты картинки, ожидающей загрузки в Storage.
  /// Возвращает путь локального файла (null при ошибке записи).
  Future<String?> savePendingImage(
      String uid, String storagePath, Uint8List bytes) async {
    try {
      final dir = await _cacheDir();
      if (dir == null) return null;
      final images = Directory('${dir.path}/${uid}_images');
      await images.create(recursive: true);
      final name = storagePath.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File('${images.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> readPendingImage(String filePath) async {
    try {
      return await File(filePath).readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> removePendingImage(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
