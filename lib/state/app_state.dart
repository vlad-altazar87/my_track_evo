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
  Timer? _realtimeRetry;
  bool _disposed = false;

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
  /// При обрыве канала (сон Android, потеря сети) переподписываемся.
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
        .subscribe((status, error) {
      if (_disposed) return;
      if (status == RealtimeSubscribeStatus.channelError ||
          status == RealtimeSubscribeStatus.timedOut) {
        _realtimeRetry?.cancel();
        _realtimeRetry = Timer(const Duration(seconds: 5), () {
          if (!_disposed) _subscribeRealtime();
        });
      }
    });
  }

  void _scheduleRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce =
        Timer(const Duration(milliseconds: 600), () => refresh());
  }

  /// Перечитывает данные без индикатора загрузки.
  Future<void> refresh() async {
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
  }

  /// Вызывается при возвращении приложения из фона: на Android сокет
  /// Realtime за время сна умирает — переподписываемся и дочитываем данные.
  Future<void> syncNow() async {
    _subscribeRealtime();
    await refresh();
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

  /// Перемещение раздела в списке (drag-and-drop в drawer).
  /// [newIndex] — итоговый индекс после извлечения элемента (onReorderItem).
  Future<void> reorderSections(int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;
    final list = [...sections];
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    final updated = [
      for (var i = 0; i < list.length; i++) list[i].copyWith(position: i),
    ];
    await _data.updateSectionPositions({
      for (final s in updated)
        if (s.position != sections.firstWhere((o) => o.id == s.id).position)
          s.id: s.position,
    });
    sections = updated;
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
    await moveCardToIndex(
        card, status, cardsOf(card.sectionId, status: status).length);
  }

  /// Перемещение карточки на конкретную позицию столбца (порядок внутри
  /// столбца и перенос между столбцами). Позиции столбца перенумеровываются.
  /// При попадании в «В процессе» ставится started_at, в «Готово» — done_at;
  /// при уходе из столбца соответствующая отметка снимается.
  Future<void> moveCardToIndex(TaskCard card, CardStatus status, int index) async {
    final column = cardsOf(card.sectionId, status: status);
    final currentIndex = column.indexWhere((c) => c.id == card.id);
    final target = column.where((c) => c.id != card.id).toList();
    final i = index.clamp(0, target.length);
    if (card.status == status && currentIndex == i) return;

    final now = DateTime.now().toUtc();
    final moved = card.copyWith(
      status: status,
      position: i.toDouble(),
      startedAt: status == CardStatus.doing ? now : null,
      clearStartedAt: status != CardStatus.doing,
      doneAt: status == CardStatus.done ? now : null,
      clearDoneAt: status != CardStatus.done,
    );
    target.insert(i, moved);

    final renumbered = <String, double>{};
    for (var j = 0; j < target.length; j++) {
      final c = target[j];
      if (c.id != moved.id && c.position != j) {
        target[j] = c.copyWith(position: j.toDouble());
        renumbered[c.id] = j.toDouble();
      }
    }

    final updated = await _data.updateCard(moved);
    await _data.updateCardPositions(renumbered);
    target[i] = updated;
    for (final c in target) {
      final k = cards.indexWhere((o) => o.id == c.id);
      if (k >= 0) {
        cards[k] = c;
      } else {
        cards.add(c);
      }
    }
    notifyListeners();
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
    _disposed = true;
    _refreshDebounce?.cancel();
    _realtimeRetry?.cancel();
    _channel?.unsubscribe();
    super.dispose();
  }
}
