import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../models/notification_settings.dart';
import '../models/section.dart';
import '../models/task_card.dart';
import '../services/data_service.dart';
import '../services/local_cache_service.dart';
import '../services/storage_service.dart';

enum BoardView { list, extended, tiles }

/// Центральное состояние: разделы, карточки, архив, синхронизация.
///
/// Данные сначала показываются из локального кэша (без спиннера),
/// затем дочитываются из Supabase. Изменения без сети применяются
/// локально и помечаются «грязными»; при появлении связи они
/// отправляются в базу (upsert), удаления — tombstone-очередью.
class AppState extends ChangeNotifier {
  AppState(this._data, this.storage, {LocalCacheService? cache})
      : _cache = cache ?? LocalCacheService();

  final DataService _data;
  final StorageService storage;
  final LocalCacheService _cache;

  List<Section> sections = [];
  List<TaskCard> cards = [];
  List<TaskCard> archivedCards = [];
  bool loading = false;
  String? error;
  BoardView view = BoardView.extended;

  /// Есть ли связь с базой (для индикатора Online).
  bool online = true;

  /// Карточка, подсвеченная после перехода из поиска.
  String? highlightedCardId;

  /// Столбец, который показан на узком экране (по одному столбцу).
  CardStatus mobileColumn = CardStatus.todo;

  /// Настройки оповещений о дедлайнах и распорядке дня.
  NotificationSettings notificationSettings = const NotificationSettings();
  bool _settingsDirty = false;

  RealtimeChannel? _channel;
  Timer? _refreshDebounce;
  Timer? _realtimeRetry;
  Timer? _pingTimer;
  Timer? _highlightTimer;
  bool _disposed = false;
  bool _syncing = false;
  Future<void>? _flushRunning;
  bool _flushAgain = false;
  int _imageQueueSeq = 0;
  final Map<String, int> _imageQueueVersion = {};
  CacheSnapshot _snapshot = CacheSnapshot();

  String? get _uid {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  List<TaskCard> cardsOf(String sectionId, {CardStatus? status}) => cards
      .where((c) =>
          c.sectionId == sectionId && (status == null || c.status == status))
      .toList()
    ..sort((a, b) => a.position.compareTo(b.position));

  List<TaskCard> archivedOf(String sectionId) =>
      archivedCards.where((c) => c.sectionId == sectionId).toList();

  /// Все карточки распорядка дня (кроме архивных), по всем разделам.
  List<TaskCard> get scheduledCards =>
      cards.where((c) => c.inSchedule).toList()
        ..sort((a, b) => a.scheduleStart!.compareTo(b.scheduleStart!));

  void setView(BoardView view) {
    this.view = view;
    notifyListeners();
  }

  void setMobileColumn(CardStatus status) {
    mobileColumn = status;
    notifyListeners();
  }

  /// Подсветка карточки после перехода из поиска (гаснет через 4 секунды).
  void highlightCard(String id) {
    highlightedCardId = id;
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 4), () {
      if (_disposed) return;
      highlightedCardId = null;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> load() async {
    final uid = _uid;
    if (uid != null && sections.isEmpty) {
      final snap = await _cache.load(uid);
      if (snap != null && !_disposed) {
        _snapshot = snap;
        sections = snap.sections;
        cards = snap.cards;
        archivedCards = snap.archived;
        notifyListeners();
      }
    }
    loading = sections.isEmpty;
    error = null;
    notifyListeners();
    await _loadLocalSettings();
    _startPing();
    await syncNow();
    if (!online && sections.isEmpty) {
      error = 'Нет соединения с базой данных';
    }
    loading = false;
    notifyListeners();
    _precacheImages();
    // Часовой пояс устройства мог смениться — серверу он нужен
    // для расчёта времени распорядка дня в письмах.
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    if (notificationSettings.tzOffsetMinutes != offset) {
      unawaited(updateNotificationSettings(notificationSettings));
    }
  }

  /// Настройки оповещений: сначала локальная копия, затем серверная.
  Future<void> _loadLocalSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('notification_settings');
      if (raw != null && !_disposed) {
        notificationSettings =
            NotificationSettings.fromMap(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
  }

  Future<void> _saveLocalSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'notification_settings', jsonEncode(notificationSettings.toMap()));
    } catch (_) {}
  }

  /// Прогрев кэша картинок после загрузки данных, чтобы доска
  /// показывала их сразу, без ожидания запроса каждым виджетом.
  void _precacheImages() {
    final paths = [...cards, ...archivedCards]
        .map((c) => c.imagePath)
        .whereType<String>()
        .toSet();
    unawaited(storage.precacheImages(paths));
  }

  void reset() {
    _channel?.unsubscribe();
    _channel = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _highlightTimer?.cancel();
    highlightedCardId = null;
    sections = [];
    cards = [];
    archivedCards = [];
    _snapshot = CacheSnapshot();
    notificationSettings = const NotificationSettings();
    _settingsDirty = false;
    error = null;
    notifyListeners();
  }

  // ---------- Настройки оповещений ----------

  Future<void> updateNotificationSettings(NotificationSettings settings) async {
    notificationSettings = settings.copyWith(
      tzOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
    );
    _saveLocalSettings();
    notifyListeners();
    try {
      await _data.upsertNotificationSettings(notificationSettings);
      _settingsDirty = false;
      _setOnline(true);
    } catch (e) {
      if (!_isNetworkError(e)) rethrow;
      _settingsDirty = true;
      _setOnline(false);
    }
  }

  // ---------- Импорт резервной копии ----------

  /// Восстановление из бэкапа: разделы и карточки upsert-ятся по id
  /// (существующие обновляются, новые добавляются, ничего не удаляется),
  /// картинки загружаются в Storage. При обрыве сети изменения
  /// остаются в офлайн-очереди.
  Future<void> importBackup({
    required List<Section> importSections,
    required List<TaskCard> importCards,
    required Map<String, Uint8List> images,
  }) async {
    for (final entry in images.entries) {
      try {
        await storage.uploadImageToPath(entry.key, entry.value);
      } catch (e) {
        if (!_isNetworkError(e)) rethrow;
        _setOnline(false);
        await _queueImage(entry.key, entry.value);
      }
    }
    for (final section in importSections) {
      try {
        await _data.upsertSection(section);
      } catch (e) {
        if (!_isNetworkError(e)) rethrow;
        _setOnline(false);
        _snapshot.dirtySections.add(section.id);
      }
      final i = sections.indexWhere((s) => s.id == section.id);
      if (i >= 0) {
        sections[i] = section;
      } else {
        sections.add(section);
      }
    }
    sections.sort((a, b) => a.position.compareTo(b.position));
    for (final card in importCards) {
      try {
        await _data.upsertCard(card);
      } catch (e) {
        if (!_isNetworkError(e)) rethrow;
        _setOnline(false);
        _snapshot.dirtyCards.add(card.id);
      }
      _replaceCard(card);
    }
    _persist();
    await refresh();
    _precacheImages();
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
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'notification_settings',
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
  /// Несинхронизированные локальные изменения сохраняются поверх серверных.
  Future<void> refresh() async {
    try {
      final results = await Future.wait([
        _data.fetchSections(),
        _data.fetchCards(),
        _data.fetchCards(archived: true),
      ]);
      sections = _mergeSections(results[0] as List<Section>);
      cards = _mergeCards(results[1] as List<TaskCard>, cards);
      archivedCards =
          _mergeCards(results[2] as List<TaskCard>, archivedCards)
            ..sort((a, b) => (b.archivedAt ?? DateTime(0))
                .compareTo(a.archivedAt ?? DateTime(0)));
      if (!_settingsDirty) {
        try {
          final serverSettings = await _data.fetchNotificationSettings();
          if (serverSettings != null) {
            notificationSettings = serverSettings;
            _saveLocalSettings();
          }
        } catch (_) {}
      }
      _setOnline(true);
      _persist();
      _precacheImages();
      notifyListeners();
    } catch (_) {
      _setOnline(false);
    }
  }

  List<Section> _mergeSections(List<Section> fetched) {
    final local = {for (final s in sections) s.id: s};
    final result = fetched
        .where((s) => !_snapshot.deletedSections.contains(s.id))
        .map((s) =>
            _snapshot.dirtySections.contains(s.id) ? (local[s.id] ?? s) : s)
        .toList();
    for (final id in _snapshot.dirtySections) {
      if (local.containsKey(id) && !result.any((s) => s.id == id)) {
        result.add(local[id]!);
      }
    }
    result.sort((a, b) => a.position.compareTo(b.position));
    return result;
  }

  List<TaskCard> _mergeCards(List<TaskCard> fetched, List<TaskCard> current) {
    final local = {
      for (final c in [...cards, ...archivedCards]) c.id: c,
    };
    final result = fetched
        .where((c) => !_snapshot.deletedCards.contains(c.id))
        .map((c) =>
            _snapshot.dirtyCards.contains(c.id) ? (local[c.id] ?? c) : c)
        .toList();
    for (final id in _snapshot.dirtyCards) {
      final c = local[id];
      if (c != null &&
          c.isArchived == (current == archivedCards) &&
          !result.any((o) => o.id == id)) {
        result.add(c);
      }
    }
    result.sort((a, b) => a.position.compareTo(b.position));
    return result;
  }

  /// Вызывается при возвращении приложения из фона и при появлении сети:
  /// переподписка Realtime, досылка офлайн-изменений, дочитывание данных.
  Future<void> syncNow() async {
    if (_syncing || _disposed) return;
    _syncing = true;
    try {
      _subscribeRealtime();
      // Возврат из фона/появление сети — пробуем догрузить картинки.
      storage.retryFailedNetworks();
      await _flushPending();
      await refresh();
    } finally {
      _syncing = false;
    }
  }

  // ---------- Связь с базой ----------

  void _startPing() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 15), (_) => _ping());
    _ping();
  }

  Future<void> _ping() async {
    if (_disposed) return;
    final ok = await _connectionOk();
    if (_disposed) return;
    final wasOnline = online;
    _setOnline(ok);
    if (ok && (!wasOnline || _snapshot.hasPending)) {
      await syncNow();
    }
  }

  Future<bool> _connectionOk() async {
    try {
      final res = await http.get(
        Uri.parse('${AppConfig.supabaseUrl}/auth/v1/health'),
        headers: {'apikey': AppConfig.supabaseAnonKey},
      ).timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  void _setOnline(bool value) {
    final wasOnline = online;
    if (online == value) return;
    online = value;
    if (value && !wasOnline) {
      // Связь восстановилась — перезапускаем картинки, не дошедшие ранее.
      storage.retryFailedNetworks();
    }
    notifyListeners();
  }

  bool _isNetworkError(Object e) {
    if (e is StorageFailure) return e.isNetwork;
    if (e is SocketException ||
        e is TimeoutException ||
        e is http.ClientException) {
      return true;
    }
    final msg = e.toString().toLowerCase();
    return msg.contains('failed host lookup') ||
        msg.contains('connection') ||
        msg.contains('network') ||
        msg.contains('socket') ||
        msg.contains('timed out') ||
        msg.contains('clientexception');
  }

  /// Досылка офлайн-очереди: картинки, затем разделы (FK), карточки,
  /// потом удаления. При ошибке всё остаётся в очереди до следующей попытки.
  /// Если вызов пришёл во время уже идущей досылки — после неё очередь
  /// прогоняется ещё раз, чтобы не потерять изменения.
  Future<void> _flushPending() {
    final running = _flushRunning;
    if (running != null) {
      _flushAgain = true;
      return running;
    }
    final future = _runFlush();
    _flushRunning = future;
    return future;
  }

  Future<void> _runFlush() async {
    try {
      do {
        _flushAgain = false;
        final ok = await _flushPendingOnce();
        if (!ok) break;
      } while (_flushAgain && _snapshot.hasPending);
    } finally {
      _flushRunning = null;
    }
  }

  /// Загружает в Storage картинки из офлайн-очереди. Каждый элемент
  /// обрабатывается независимо: ошибка одной картинки не блокирует
  /// остальные. Возвращает true, если были сетевые сбои.
  Future<bool> _flushPendingImages() async {
    var hadNetworkError = false;
    for (final e in _snapshot.pendingImages.entries.toList()) {
      final path = e.key;
      final file = e.value;
      final version = _imageQueueVersion[path];
      try {
        final bytes = await _cache.readPendingImage(file);
        if (bytes == null) {
          debugPrint('Очередь картинок: файл для $path не найден — '
              'карточка останется без картинки');
          if (_imageQueueVersion[path] == version) {
            _snapshot.pendingImages.remove(path);
            _imageQueueVersion.remove(path);
            _clearMissingImagePath(path);
          }
          continue;
        }
        if (!StorageService.isValidCardImageBytes(bytes)) {
          debugPrint('Очередь картинок: повреждённые байты для $path '
              '(${bytes.length} байт) — пропускаю');
          if (_imageQueueVersion[path] == version) {
            _snapshot.pendingImages.remove(path);
            _imageQueueVersion.remove(path);
            await _cache.removePendingImage(file);
            _clearMissingImagePath(path);
          }
          continue;
        }
        await storage.uploadImageToPath(path, bytes);
        // Если за время загрузки картинку заменили/удалили — не трогаем
        // новую очередь, она уйдёт следующим проходом.
        if (_imageQueueVersion[path] == version) {
          _snapshot.pendingImages.remove(path);
          _imageQueueVersion.remove(path);
          await _cache.removePendingImage(file);
        }
      } catch (e) {
        final failure =
            StorageFailure.classify(e, operation: 'upload', path: path);
        debugPrint('Очередь картинок: не удалось загрузить $path: $failure');
        if (failure.isNetwork) {
          hadNetworkError = true;
        }
        // Запись остаётся в очереди (карточка не уходит с битой ссылкой),
        // но остальные картинки всё равно пробуем.
      }
    }
    return hadNetworkError;
  }

  /// Если файл очереди потерян или повреждён, карточка не должна уйти
  /// в облако со ссылкой на несуществующую картинку — очищаем путь.
  void _clearMissingImagePath(String path) {
    var changed = false;
    for (final list in [cards, archivedCards]) {
      for (var i = 0; i < list.length; i++) {
        if (list[i].imagePath == path) {
          final fixed = list[i].copyWith(clearImage: true);
          list[i] = fixed;
          _snapshot.dirtyCards.add(fixed.id);
          changed = true;
        }
      }
    }
    storage.invalidate(path);
    if (changed) notifyListeners();
  }

  Future<bool> _flushPendingOnce() async {
    if (!_snapshot.hasPending) return true;
    try {
      final attempted = _snapshot.pendingImages.keys.toSet();
      var imageNetworkError = await _flushPendingImages();
      // Пока грузились картинки, в очередь могла добавиться новая — дожимаем
      // один раз; уже неотправленные не крутим в цикле.
      final newlyQueued = _snapshot.pendingImages.keys
          .any((p) => !attempted.contains(p));
      if (newlyQueued) {
        imageNetworkError =
            await _flushPendingImages() || imageNetworkError;
      }
      for (final s in sections
          .where((s) => _snapshot.dirtySections.contains(s.id))
          .toList()) {
        _snapshot.dirtySections.remove(s.id);
        try {
          await _data.upsertSection(s);
        } catch (_) {
          if (sections.any((o) => o.id == s.id)) {
            _snapshot.dirtySections.add(s.id);
          }
          rethrow;
        }
      }
      final dirtyCards = [...cards, ...archivedCards]
          .where((c) => _snapshot.dirtyCards.contains(c.id))
          .toList();
      final pendingCards = dirtyCards
          .where((c) =>
              c.imagePath == null ||
              !_snapshot.pendingImages.containsKey(c.imagePath))
          .toList();
      // Карточка с ещё не загруженной картинкой остаётся в dirtyCards и
      // уйдёт следующим проходом синхронизации.
      for (final c in pendingCards) {
        _snapshot.dirtyCards.remove(c.id);
        try {
          await _data.upsertCard(c);
        } catch (_) {
          if ([...cards, ...archivedCards].any((o) => o.id == c.id)) {
            _snapshot.dirtyCards.add(c.id);
          }
          rethrow;
        }
      }
      for (final id in _snapshot.deletedCards.toList()) {
        await _data.deleteCard(id);
        _snapshot.deletedCards.remove(id);
      }
      for (final id in _snapshot.deletedSections.toList()) {
        await _data.deleteSection(id);
        _snapshot.deletedSections.remove(id);
      }
      if (_settingsDirty) {
        await _data.upsertNotificationSettings(notificationSettings);
        _settingsDirty = false;
      }
      _setOnline(!imageNetworkError);
      _persist();
      return true;
    } catch (e) {
      debugPrint('Синхронизация: ошибка отправки очереди: $e');
      if (_isNetworkError(e)) _setOnline(false);
      return false;
    }
  }

  void _persist() {
    final uid = _uid;
    if (uid == null) return;
    _snapshot.sections = sections;
    _snapshot.cards = cards;
    _snapshot.archived = archivedCards;
    _cache.save(uid, _snapshot);
  }

  void _replaceCard(TaskCard card) {
    cards.removeWhere((c) => c.id == card.id);
    archivedCards.removeWhere((c) => c.id == card.id);
    if (card.isArchived) {
      archivedCards.insert(0, card);
    } else {
      cards.add(card);
    }
    notifyListeners();
  }

  /// Картинка, сохраняемая локально: сразу в кэш (память + диск) и в
  /// очередь загрузки в Storage. Карточка видна сразу, даже без сети.
  Future<void> _queueImage(String path, Uint8List bytes) async {
    storage.storeInCache(path, bytes);
    final uid = _uid;
    if (uid != null) {
      final file = await _cache.savePendingImage(uid, path, bytes);
      if (file != null) {
        _snapshot.pendingImages[path] = file;
        _imageQueueVersion[path] = ++_imageQueueSeq;
      }
    }
  }

  /// Убирает картинку из очереди на загрузку (если она ещё не ушла в Storage).
  Future<void> _cancelPendingImage(String path) async {
    final file = _snapshot.pendingImages.remove(path);
    _imageQueueVersion.remove(path);
    if (file != null) await _cache.removePendingImage(file);
  }

  /// Удаление картинки из Storage в фоне: ошибка сети не должна блокировать
  /// сохранение карточки (лишний файл в бакете не критичен).
  void _deleteRemoteImage(String path) {
    unawaited(storage.deleteImage(path).catchError((_) {}));
  }

  // ---------- Разделы ----------

  Future<void> createSection(String name) async {
    Section section;
    try {
      section = await _data.createSection(name, sections.length);
      _setOnline(true);
    } catch (e) {
      if (!_isNetworkError(e)) rethrow;
      _setOnline(false);
      section = Section(
        id: _newUuid(),
        userId: _uid ?? '',
        name: name,
        position: sections.length,
        createdAt: DateTime.now().toUtc(),
      );
      _snapshot.dirtySections.add(section.id);
    }
    sections.add(section);
    notifyListeners();
    _persist();
  }

  Future<void> renameSection(String id, String name) async {
    try {
      await _data.renameSection(id, name);
      _setOnline(true);
    } catch (e) {
      if (!_isNetworkError(e)) rethrow;
      _setOnline(false);
      _snapshot.dirtySections.add(id);
    }
    final i = sections.indexWhere((s) => s.id == id);
    if (i >= 0) sections[i] = sections[i].copyWith(name: name);
    notifyListeners();
    _persist();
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
    final changed = {
      for (final s in updated)
        if (s.position != sections.firstWhere((o) => o.id == s.id).position)
          s.id: s.position,
    };
    try {
      await _data.updateSectionPositions(changed);
      _setOnline(true);
    } catch (e) {
      if (!_isNetworkError(e)) rethrow;
      _setOnline(false);
      _snapshot.dirtySections.addAll(changed.keys);
    }
    sections = updated;
    notifyListeners();
    _persist();
  }

  Future<void> deleteSection(String id) async {
    final affected = [...cards, ...archivedCards]
        .where((c) => c.sectionId == id)
        .toList();
    try {
      await _data.deleteSection(id);
      _setOnline(true);
      _snapshot.dirtySections.remove(id);
      _snapshot.deletedSections.remove(id);
      for (final c in affected) {
        _snapshot.dirtyCards.remove(c.id);
        _snapshot.deletedCards.remove(c.id);
        if (c.imagePath != null) {
          await _cancelPendingImage(c.imagePath!);
          storage.invalidate(c.imagePath!);
        }
      }
    } catch (e) {
      if (!_isNetworkError(e)) rethrow;
      _setOnline(false);
      _snapshot.deletedSections.add(id);
      _snapshot.dirtySections.remove(id);
      for (final c in affected) {
        _snapshot.deletedCards.add(c.id);
        _snapshot.dirtyCards.remove(c.id);
        if (c.imagePath != null) {
          await _cancelPendingImage(c.imagePath!);
          storage.invalidate(c.imagePath!);
        }
      }
    }
    sections.removeWhere((s) => s.id == id);
    cards.removeWhere((c) => c.sectionId == id);
    archivedCards.removeWhere((c) => c.sectionId == id);
    notifyListeners();
    _persist();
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
    int? scheduleStart,
    int? scheduleEnd,
    DateTime? deadline,
  }) async {
    final position = cardsOf(sectionId, status: status).length.toDouble();
    final now = DateTime.now().toUtc();
    final id = _newUuid();
    final uid = _uid ?? '';
    var card = TaskCard(
      id: id,
      sectionId: sectionId,
      userId: uid,
      title: title,
      description: description,
      status: status,
      color: color,
      imagePath: null,
      createdAt: now,
      startedAt: status == CardStatus.doing ? now : null,
      doneAt: status == CardStatus.done ? now : null,
      archivedAt: null,
      position: position,
      scheduleStart: scheduleStart,
      scheduleEnd: scheduleEnd,
      deadline: deadline,
    );
    if (imageBytes != null) {
      final path = '$uid/$id.$imageExtension';
      await _queueImage(path, imageBytes);
      card = card.copyWith(imagePath: path);
    }
    _snapshot.dirtyCards.add(card.id);
    // Local-first: карточка сразу появляется на доске, а вставка в облако
    // и загрузка картинки идут фоном (очередь с повторами при обрыве сети).
    _replaceCard(card);
    _persist();
    unawaited(_flushPending());
    return card;
  }

  Future<void> saveCard(
    TaskCard card, {
    Uint8List? imageBytes,
    String imageExtension = 'png',
    bool removeImage = false,
  }) async {
    var updated = card;
    final uid = _uid ?? card.userId;
    if (removeImage && card.imagePath != null) {
      final oldPath = card.imagePath!;
      await _cancelPendingImage(oldPath);
      storage.invalidate(oldPath);
      _deleteRemoteImage(oldPath);
      updated = updated.copyWith(clearImage: true);
    }
    if (imageBytes != null) {
      final oldPath = updated.imagePath;
      // При замене картинки путь всегда новый: иначе другие устройства
      // видят тот же путь и продолжают показывать старую картинку из кэша.
      final suffix = oldPath == null
          ? ''
          : '_${DateTime.now().millisecondsSinceEpoch}';
      final path = '$uid/${card.id}$suffix.$imageExtension';
      if (oldPath != null && oldPath != path) {
        await _cancelPendingImage(oldPath);
        storage.invalidate(oldPath);
        _deleteRemoteImage(oldPath);
      }
      await _queueImage(path, imageBytes);
      updated = updated.copyWith(imagePath: path);
    }
    _snapshot.dirtyCards.add(updated.id);
    // Применяем локально сразу, синхронизация — фоном.
    _replaceCard(updated);
    _persist();
    unawaited(_flushPending());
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

    for (final c in target) {
      final k = cards.indexWhere((o) => o.id == c.id);
      if (k >= 0) {
        cards[k] = c;
      } else {
        cards.add(c);
      }
    }
    _snapshot.dirtyCards.add(moved.id);
    _snapshot.dirtyCards.addAll(renumbered.keys);
    notifyListeners();
    _persist();
    unawaited(_flushPending());
  }

  Future<void> archiveCard(TaskCard card) async {
    final updated = card.copyWith(archivedAt: DateTime.now().toUtc());
    cards.removeWhere((c) => c.id == card.id);
    archivedCards.removeWhere((c) => c.id == card.id);
    archivedCards.insert(0, updated);
    _snapshot.dirtyCards.add(card.id);
    notifyListeners();
    _persist();
    unawaited(_flushPending());
  }

  Future<void> restoreCard(TaskCard card) async {
    final updated = card.copyWith(clearArchivedAt: true);
    archivedCards.removeWhere((c) => c.id == card.id);
    _snapshot.dirtyCards.add(card.id);
    _replaceCard(updated);
    _persist();
    unawaited(_flushPending());
  }

  Future<void> deleteCard(TaskCard card) async {
    final path = card.imagePath;
    if (path != null) {
      await _cancelPendingImage(path);
      storage.invalidate(path);
      _deleteRemoteImage(path);
    }
    cards.removeWhere((c) => c.id == card.id);
    archivedCards.removeWhere((c) => c.id == card.id);
    _snapshot.dirtyCards.remove(card.id);
    _snapshot.deletedCards.add(card.id);
    notifyListeners();
    _persist();
    unawaited(_flushPending());
  }

  /// Распорядок дня: начало/конец в минутах от полуночи, null — убрать.
  Future<void> setCardSchedule(TaskCard card, int? start, int? end) =>
      saveCard(card.copyWith(
        scheduleStart: start,
        scheduleEnd: end,
        clearScheduleStart: start == null,
        clearScheduleEnd: end == null,
      ));

  Future<List<TaskCard>> search(String query) async {
    try {
      final results = await _data.searchCards(query);
      _setOnline(true);
      return results;
    } catch (e) {
      if (!_isNetworkError(e)) rethrow;
      _setOnline(false);
      final q = query.toLowerCase();
      return ([...cards, ...archivedCards]
              .where((c) =>
                  c.title.toLowerCase().contains(q) ||
                  c.description.toLowerCase().contains(q))
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
          .take(100)
          .toList();
    }
  }

  static String _newUuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}'
        '-${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
  }

  @override
  void dispose() {
    _disposed = true;
    _refreshDebounce?.cancel();
    _realtimeRetry?.cancel();
    _pingTimer?.cancel();
    _highlightTimer?.cancel();
    _channel?.unsubscribe();
    super.dispose();
  }
}
