import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/section.dart';
import '../models/task_card.dart';
import '../services/data_service.dart';
import '../services/storage_service.dart';

enum BoardView { list, extended, tiles }

/// Центральное состояние: разделы, карточки, архив, синхронизация.
class AppState extends ChangeNotifier {
  AppState(this._data, this.storage);

  final DataService _data;
  final StorageService storage;

  List<Section> sections = [];
  List<TaskCard> cards = [];
  List<TaskCard> archivedCards = [];
  bool loading = false;
  String? error;
  BoardView view = BoardView.extended;

  /// Столбец, который показан на узком экране (по одному столбцу).
  CardStatus mobileColumn = CardStatus.todo;

  RealtimeChannel? _channel;
  Timer? _refreshDebounce;

  List<TaskCard> cardsOf(String sectionId, {CardStatus? status}) => cards
      .where((c) =>
          c.sectionId == sectionId && (status == null || c.status == status))
      .toList()
    ..sort((a, b) => a.position.compareTo(b.position));

  List<TaskCard> archivedOf(String sectionId) =>
      archivedCards.where((c) => c.sectionId == sectionId).toList();

  void setView(BoardView view) {
    this.view = view;
    notifyListeners();
  }

  void setMobileColumn(CardStatus status) {
    mobileColumn = status;
    notifyListeners();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        _data.fetchSections(),
        _data.fetchCards(),
        _data.fetchCards(archived: true),
      ]);
      sections = results[0] as List<Section>;
      cards = results[1] as List<TaskCard>;
      archivedCards = results[2] as List<TaskCard>;
      _subscribeRealtime();
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void reset() {
    _channel?.unsubscribe();
    _channel = null;
    sections = [];
    cards = [];
    archivedCards = [];
    error = null;
    notifyListeners();
  }

  /// Изменения с других устройств приходят через Supabase Realtime.
  void _subscribeRealtime() {
    _channel?.unsubscribe();
    final client = Supabase.instance.client;
    _channel = client
        .channel('my-track-evo-sync')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'cards',
          callback: (_) => _scheduleRefresh(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sections',
          callback: (_) => _scheduleRefresh(),
        )
        .subscribe();
  }

  void _scheduleRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () async {
      try {
        final results = await Future.wait([
          _data.fetchSections(),
          _data.fetchCards(),
          _data.fetchCards(archived: true),
        ]);
        sections = results[0] as List<Section>;
        cards = results[1] as List<TaskCard>;
        archivedCards = results[2] as List<TaskCard>;
        notifyListeners();
      } catch (_) {
        // Тихо игнорируем: следующий запрос восстановит состояние.
      }
    });
  }

  void _replaceCard(TaskCard card) {
    final i = cards.indexWhere((c) => c.id == card.id);
    if (i >= 0) {
      cards[i] = card;
    } else {
      cards.add(card);
    }
    archivedCards.removeWhere((c) => c.id == card.id);
    notifyListeners();
  }

  // ---------- Разделы ----------

  Future<void> createSection(String name) async {
    final section = await _data.createSection(name, sections.length);
    sections.add(section);
    notifyListeners();
  }

  Future<void> renameSection(String id, String name) async {
    await _data.renameSection(id, name);
    final i = sections.indexWhere((s) => s.id == id);
    if (i >= 0) sections[i] = sections[i].copyWith(name: name);
    notifyListeners();
  }

  Future<void> deleteSection(String id) async {
    await _data.deleteSection(id);
    sections.removeWhere((s) => s.id == id);
    cards.removeWhere((c) => c.sectionId == id);
    archivedCards.removeWhere((c) => c.sectionId == id);
    notifyListeners();
  }

  // ---------- Карточки ----------

  Future<TaskCard> createCard({
    required String sectionId,
    required String title,
    required String description,
    required CardStatus status,
    required String color,
    Uint8List? imageBytes,
    String imageExtension = 'png',
  }) async {
    final position = cardsOf(sectionId, status: status).length.toDouble();
    var card = await _data.createCard(
      sectionId: sectionId,
      title: title,
      description: description,
      status: status,
      color: color,
      position: position,
    );
    if (imageBytes != null) {
      final path = await storage.uploadImage(
        cardId: card.id,
        bytes: imageBytes,
        extension: imageExtension,
      );
      card = await _data.updateCard(card.copyWith(imagePath: path));
    }
    _replaceCard(card);
    return card;
  }

  Future<void> saveCard(
    TaskCard card, {
    Uint8List? imageBytes,
    String imageExtension = 'png',
    bool removeImage = false,
  }) async {
    var updated = card;
    if (removeImage && card.imagePath != null) {
      await storage.deleteImage(card.imagePath!);
      updated = updated.copyWith(clearImage: true);
    }
    if (imageBytes != null) {
      final path = await storage.uploadImage(
        cardId: card.id,
        bytes: imageBytes,
        extension: imageExtension,
      );
      storage.invalidate(path);
      updated = updated.copyWith(imagePath: path);
    }
    updated = await _data.updateCard(updated);
    _replaceCard(updated);
  }

  Future<void> moveCard(TaskCard card, CardStatus status) async {
    if (card.status == status) return;
    final position = cardsOf(card.sectionId, status: status).length.toDouble();
    final updated = await _data.moveCard(card, status, position);
    _replaceCard(updated);
  }

  Future<void> archiveCard(TaskCard card) async {
    final updated = await _data.archiveCard(card);
    cards.removeWhere((c) => c.id == card.id);
    archivedCards.removeWhere((c) => c.id == card.id);
    archivedCards.insert(0, updated);
    notifyListeners();
  }

  Future<void> restoreCard(TaskCard card) async {
    final updated = await _data.restoreCard(card);
    archivedCards.removeWhere((c) => c.id == card.id);
    _replaceCard(updated);
  }

  Future<void> deleteCard(TaskCard card) async {
    if (card.imagePath != null) {
      try {
        await storage.deleteImage(card.imagePath!);
      } catch (_) {
        // Картинка могла быть уже удалена — не блокируем удаление карточки.
      }
    }
    await _data.deleteCard(card.id);
    cards.removeWhere((c) => c.id == card.id);
    archivedCards.removeWhere((c) => c.id == card.id);
    notifyListeners();
  }

  Future<List<TaskCard>> search(String query) => _data.searchCards(query);

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    _channel?.unsubscribe();
    super.dispose();
  }
}
