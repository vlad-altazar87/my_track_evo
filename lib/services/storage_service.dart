import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Тип сбоя Storage: от него зависит, повторять ли запрос и что показать.
enum StorageErrorKind {
  network,
  unauthorized,
  forbidden,
  notFound,
  badRequest,
  server,
  invalidImage,
  unknown,
}

/// Ошибка работы с картинками в Storage с понятной причиной и кодом ответа.
class StorageFailure implements Exception {
  const StorageFailure({
    required this.kind,
    required this.operation,
    required this.path,
    required this.message,
    this.statusCode,
    this.cause,
  });

  final StorageErrorKind kind;
  final String operation;
  final String path;
  final String message;
  final int? statusCode;
  final Object? cause;

  bool get isNetwork => kind == StorageErrorKind.network;

  /// Имеет смысл повторять автоматически (сеть/временная ошибка сервера).
  bool get isRetryable =>
      kind == StorageErrorKind.network || kind == StorageErrorKind.server;

  String get userMessage => switch (kind) {
        StorageErrorKind.network => 'Нет соединения с хранилищем картинок',
        StorageErrorKind.unauthorized ||
        StorageErrorKind.forbidden =>
          'Нет доступа к хранилищу картинок',
        StorageErrorKind.notFound => 'Файл картинки не найден в хранилище',
        StorageErrorKind.badRequest => 'Хранилище отклонило запрос',
        StorageErrorKind.server => 'Ошибка сервера хранилища',
        StorageErrorKind.invalidImage => 'Файл картинки повреждён',
        StorageErrorKind.unknown => 'Не удалось загрузить картинку',
      };

  static StorageFailure classify(
    Object error, {
    required String operation,
    required String path,
  }) {
    if (error is StorageFailure) return error;
    if (error is TimeoutException) {
      return StorageFailure(
        kind: StorageErrorKind.network,
        operation: operation,
        path: path,
        message: 'Таймаут операции',
        cause: error,
      );
    }
    if (error is SocketException ||
        error is HttpException ||
        error is HandshakeException ||
        error is http.ClientException) {
      return StorageFailure(
        kind: StorageErrorKind.network,
        operation: operation,
        path: path,
        message: error.toString(),
        cause: error,
      );
    }
    if (error is StorageException) {
      final status = int.tryParse(error.statusCode ?? '');
      final message = [
        error.message,
        if (error.error != null && error.error!.isNotEmpty) error.error,
      ].join(': ');
      return StorageFailure(
        kind: _kindForStorage(status, message),
        operation: operation,
        path: path,
        message: message,
        statusCode: status,
        cause: error,
      );
    }
    final message = error.toString();
    return StorageFailure(
      kind: _looksLikeNetwork(message.toLowerCase())
          ? StorageErrorKind.network
          : StorageErrorKind.unknown,
      operation: operation,
      path: path,
      message: message,
      cause: error,
    );
  }

  static StorageErrorKind _kindForStorage(int? status, String message) {
    if (status != null) {
      if (status == 401) return StorageErrorKind.unauthorized;
      if (status == 403) return StorageErrorKind.forbidden;
      if (status == 404) return StorageErrorKind.notFound;
      if (status == 400 || status == 422) return StorageErrorKind.badRequest;
      if (status == 408) return StorageErrorKind.network;
      if (status == 429 || status >= 500) return StorageErrorKind.server;
    }
    final lower = message.toLowerCase();
    if (lower.contains('bucket not found') ||
        lower.contains('not found')) {
      return StorageErrorKind.notFound;
    }
    if (lower.contains('row-level security') ||
        lower.contains('forbidden') ||
        lower.contains('not allowed')) {
      return StorageErrorKind.forbidden;
    }
    if (lower.contains('jwt') || lower.contains('unauthorized')) {
      return StorageErrorKind.unauthorized;
    }
    if (_looksLikeNetwork(lower)) return StorageErrorKind.network;
    return StorageErrorKind.unknown;
  }

  static bool _looksLikeNetwork(String lower) =>
      lower.contains('failed host lookup') ||
      lower.contains('connection') ||
      lower.contains('network') ||
      lower.contains('socket') ||
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('clientexception') ||
      lower.contains('handshake');

  @override
  String toString() {
    final code = statusCode != null ? ' (код $statusCode)' : '';
    return '$userMessage$code [$operation $path]: $message';
  }
}

class _InFlight {
  _InFlight(this.startedAt);

  final DateTime startedAt;
  late Future<Uint8List> future;
}

/// Картинки карточек в Supabase Storage с кэшем в памяти и на диске.
///
/// Все сетевые операции ограничены таймаутами, а вся загрузка картинки —
/// общим таймаутом: зависший сокет или диск не оставляет виджет картинки
/// со спиннером навсегда. Состояние загрузки (идёт / готова / ошибка)
/// общее для всех виджетов пути: [CardImage] слушает уведомления сервиса.
class StorageService extends ChangeNotifier {
  StorageService(this._client);

  final SupabaseClient _client;
  static const bucket = 'card-images';

  /// Таймаут простоя скачивания: столько ждём очередную порцию байтов.
  /// Сбрасывается на каждый полученный чанк, поэтому медленная, но живая
  /// сеть не обрывает загрузку большой картинки; зависший сокет — обрывает.
  /// Также используется как таймаут удаления.
  static const downloadTimeout = Duration(seconds: 15);

  /// Таймаут загрузки картинки в Storage.
  static const uploadTimeout = Duration(seconds: 30);

  /// Общий предел одной загрузки картинки (включая чтение кэша и повторы).
  /// Большой файл на медленной сети может качаться дольше таймаута простоя
  /// чанка — предел защищает только от бесконечных попыток.
  static const totalLoadTimeout = Duration(seconds: 120);

  /// Таймаут операций с дисковым кэшем.
  static const diskTimeout = Duration(seconds: 5);

  /// Сколько раз пробуем скачать картинку до передачи ошибки в UI.
  static const maxDownloadAttempts = 2;

  /// Сколько автоматических повторов после ошибки сети/сервера.
  static const _maxAutoRetries = 3;

  final Map<String, Uint8List> _cache = {};
  final Map<String, _InFlight> _pending = {};
  final Map<String, StorageFailure> _errors = {};
  final Map<String, Timer> _retryTimers = {};
  final Map<String, int> _autoRetries = {};
  final Map<String, int> _generation = {};
  Directory? _cacheDir;
  bool _disposed = false;

  /// Байты картинки, если они уже в памяти (для мгновенного рендера).
  Uint8List? cachedBytes(String path) => _cache[path];

  /// Последняя ошибка загрузки пути (показывается заглушкой с повтором).
  StorageFailure? errorOf(String path) => _errors[path];

  /// Идёт ли сейчас первичная загрузка (без уже показанной ошибки).
  bool isLoading(String path) =>
      _pending.containsKey(path) && !_errors.containsKey(path);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Проверяет, что байты похожи на целую картинку JPEG/PNG: сигнатура
  /// и завершающий маркер (EOI у JPEG, чанк IEND у PNG). Битый или
  /// обрезанный файл не попадает в кэш и не занимает спиннер навсегда.
  static bool isValidCardImageBytes(Uint8List b) {
    if (b.length < 12) return false;
    const pngSig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    var isPng = true;
    for (var i = 0; i < pngSig.length; i++) {
      if (b[i] != pngSig[i]) {
        isPng = false;
        break;
      }
    }
    if (isPng) {
      if (b.length < 20) return false;
      final t = b.length - 12;
      // Длина чанка 0 и тип IEND в последних 12 байтах (далее CRC).
      return b[t] == 0 &&
          b[t + 1] == 0 &&
          b[t + 2] == 0 &&
          b[t + 3] == 0 &&
          b[t + 4] == 0x49 &&
          b[t + 5] == 0x45 &&
          b[t + 6] == 0x4E &&
          b[t + 7] == 0x44;
    }
    // JPEG: SOI в начале и EOI в одном из последних 64 байт.
    if (b[0] == 0xFF && b[1] == 0xD8) {
      final from = math.max(2, b.length - 64);
      for (var i = b.length - 2; i >= from; i--) {
        if (b[i] == 0xFF && b[i + 1] == 0xD9) return true;
      }
      return false;
    }
    return false;
  }

  /// Загружает картинку карточки. Путь: `<uid>/<cardId>.<ext>`.
  Future<String> uploadImage({
    required String cardId,
    required Uint8List bytes,
    required String extension,
  }) async {
    final uid = _client.auth.currentUser!.id;
    final path = '$uid/$cardId.$extension';
    await uploadImageToPath(path, bytes);
    return path;
  }

  /// Загрузка по готовому пути (используется при досылке офлайн-картинок).
  Future<void> uploadImageToPath(String path, Uint8List bytes) async {
    final sw = Stopwatch()..start();
    try {
      await _client.storage.from(bucket).uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(upsert: true),
          ).timeout(uploadTimeout);
      debugPrint('Storage: $path загружено в облако '
          '(${bytes.length} байт, ${sw.elapsedMilliseconds} мс)');
      storeInCache(path, bytes);
    } catch (e, st) {
      final failure =
          StorageFailure.classify(e, operation: 'upload', path: path);
      debugPrint('Storage: ошибка загрузки $path: $failure');
      Error.throwWithStackTrace(failure, st);
    }
  }

  /// Кладёт байты в кэш памяти и диска — картинка видна без сети
  /// (например, добавленная офлайн и ещё не загруженная в Storage).
  void storeInCache(String path, Uint8List bytes) {
    if (!isValidCardImageBytes(bytes)) {
      debugPrint('Storage: отклонены некорректные байты для $path '
          '(${bytes.length} байт)');
      return;
    }
    final previous = _cache[path];
    final hadError = _errors.remove(path) != null;
    _cancelAutoRetry(path);
    _autoRetries.remove(path);
    _cache[path] = bytes;
    _writeDiskCache(path, bytes);
    if (hadError || !identical(previous, bytes)) _notify();
  }

  Future<void> deleteImage(String path) async {
    try {
      await _client.storage.from(bucket).remove([path]).timeout(downloadTimeout);
      debugPrint('Storage: $path удалено из облака');
      invalidate(path);
    } catch (e, st) {
      final failure =
          StorageFailure.classify(e, operation: 'delete', path: path);
      debugPrint('Storage: не удалось удалить $path: $failure');
      Error.throwWithStackTrace(failure, st);
    }
  }

  Future<void> deleteImages(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _client.storage.from(bucket).remove(paths).timeout(downloadTimeout);
      debugPrint('Storage: удалено из облака файлов: ${paths.length}');
      for (final p in paths) {
        invalidate(p);
      }
    } catch (e, st) {
      final label = paths.length == 1
          ? paths.first
          : '${paths.first} (+${paths.length - 1})';
      final failure =
          StorageFailure.classify(e, operation: 'delete', path: label);
      debugPrint('Storage: не удалось удалить файлы (${paths.length}): $failure');
      Error.throwWithStackTrace(failure, st);
    }
  }

  /// Запускает загрузку, если картинки ещё нет и ошибка не показана.
  void ensureLoaded(String path) {
    if (_disposed) return;
    if (_cache.containsKey(path) ||
        _pending.containsKey(path) ||
        _errors.containsKey(path)) {
      return;
    }
    unawaited(downloadImage(path)
        .then<void>((_) {})
        .catchError((Object _) {}));
  }

  /// Скачивание с кэшем в памяти и на диске; параллельные запросы
  /// одного пути объединяются в один сетевой вызов. Запрос ограничен
  /// общим таймаутом; «зависший» pending старше таймаута заменяется.
  Future<Uint8List> downloadImage(
    String path, {
    bool force = false,
    bool silentRetry = false,
  }) {
    if (!force) {
      final cached = _cache[path];
      if (cached != null) return Future.value(cached);
    }
    final now = DateTime.now();
    final existing = _pending[path];
    if (existing != null) {
      if (now.difference(existing.startedAt) < totalLoadTimeout) {
        return existing.future;
      }
      _pending.remove(path);
      debugPrint('Storage: запрос $path завис дольше '
          '${totalLoadTimeout.inSeconds} с — запускаю новый');
    }
    final flight = _InFlight(now);
    _pending[path] = flight;
    if (!silentRetry) {
      _errors.remove(path);
    }
    _notify();
    final future = _runDownload(path, flight, force: force || silentRetry);
    flight.future = future;
    return future;
  }

  Future<Uint8List> _runDownload(
    String path,
    _InFlight flight, {
    required bool force,
  }) async {
    final generation = _generation[path] ?? 0;
    final sw = Stopwatch()..start();
    try {
      final bytes =
          await _loadWithRetry(path).timeout(totalLoadTimeout);
      if ((_generation[path] ?? 0) == generation) {
        _cache[path] = bytes;
        _errors.remove(path);
        _autoRetries.remove(path);
        _cancelAutoRetry(path);
        _writeDiskCache(path, bytes);
        debugPrint('Storage: $path готово '
            '(${bytes.length} байт, ${sw.elapsedMilliseconds} мс)');
      }
      return bytes;
    } catch (e, st) {
      final failure = StorageFailure.classify(
        e,
        operation: 'download',
        path: path,
      );
      debugPrint('Storage: не удалось загрузить $path '
          'за ${sw.elapsedMilliseconds} мс: $failure');
      if ((_generation[path] ?? 0) == generation) {
        _errors[path] = failure;
        _scheduleAutoRetry(path, failure);
      }
      Error.throwWithStackTrace(failure, st);
    } finally {
      if (identical(_pending[path], flight)) {
        _pending.remove(path);
      }
      _notify();
    }
  }

  void _scheduleAutoRetry(String path, StorageFailure failure) {
    if (_disposed || !failure.isRetryable) return;
    final attempt = (_autoRetries[path] ?? 0) + 1;
    if (attempt > _maxAutoRetries) {
      debugPrint('Storage: автоповторы $path исчерпаны');
      return;
    }
    _autoRetries[path] = attempt;
    _retryTimers.remove(path)?.cancel();
    // 1, 2, 4 секунды.
    final delay = Duration(seconds: math.pow(2, attempt - 1).toInt());
    debugPrint('Storage: повтор $path через ${delay.inSeconds} с '
        '($attempt/$_maxAutoRetries)');
    _retryTimers[path] = Timer(delay, () {
      _retryTimers.remove(path);
      if (_disposed) return;
      if (_cache.containsKey(path) || !_errors.containsKey(path)) return;
      // Тихий повтор: ошибка остаётся в UI, пока загрузка не удастся.
      unawaited(downloadImage(path, force: true, silentRetry: true)
          .then<void>((_) {})
          .catchError((Object _) {}));
    });
  }

  void _cancelAutoRetry(String path) {
    _retryTimers.remove(path)?.cancel();
  }

  /// Повторяет загрузку картинок, не дошедших из-за сети/сервера
  /// (вызывается при восстановлении связи и возврате приложения).
  void retryFailedNetworks() {
    if (_disposed) return;
    final paths = _errors.entries
        .where((e) => e.value.isRetryable)
        .map((e) => e.key)
        .toList();
    if (paths.isEmpty) return;
    debugPrint('Storage: повторная загрузка после восстановления связи: '
        '${paths.length}');
    for (final path in paths) {
      _cancelAutoRetry(path);
      _autoRetries.remove(path);
    }
    // По очереди: каждый повтор получает весь канал, а не долю от
    // параллельной пачки (на мобильной сети это решает исход загрузки).
    unawaited(() async {
      for (final path in paths) {
        if (_disposed) return;
        if (_cache.containsKey(path) || !_errors.containsKey(path)) continue;
        // Ошибку не убираем: интерфейс не мигает спиннером до ответа.
        try {
          await downloadImage(path, force: true, silentRetry: true);
        } catch (_) {
          // Ошибка уже сохранена в _errors и показана в CardImage.
        }
      }
    }());
  }

  /// Ручной повтор по кнопке «Повторить»: сбрасывает кэш и ошибку,
  /// запускает загрузку заново (спиннер на время новой попытки).
  Future<void> retryImage(String path) async {
    _cancelAutoRetry(path);
    _autoRetries.remove(path);
    _errors.remove(path);
    _pending.remove(path);
    _generation[path] = (_generation[path] ?? 0) + 1;
    _cache.remove(path);
    _deleteDiskCache(path);
    try {
      await downloadImage(path, force: true);
    } catch (_) {
      // Ошибка уже сохранена в _errors и показана в CardImage.
    }
  }

  /// Сброс после ошибки декодирования уже полученных байтов.
  Future<void> retryAfterDecodeError(String path, Uint8List bytes) async {
    if (!identical(_cache[path], bytes)) return;
    await retryImage(path);
  }

  Future<Uint8List> _loadWithRetry(String path) async {
    Object? lastError;
    StackTrace? lastStack;
    for (var attempt = 1; attempt <= maxDownloadAttempts; attempt++) {
      try {
        return await _load(path);
      } catch (e, st) {
        final failure = StorageFailure.classify(
          e,
          operation: 'download',
          path: path,
        );
        lastError = failure;
        lastStack = st;
        debugPrint('Storage: попытка $attempt/$maxDownloadAttempts '
            'для $path не удалась: $failure');
        if (!failure.isRetryable) break;
        if (attempt < maxDownloadAttempts) {
          await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
        }
      }
    }
    Error.throwWithStackTrace(lastError!, lastStack!);
  }

  Future<Uint8List> _load(String path) async {
    final file = await _cacheFile(path);
    if (file != null) {
      try {
        if (await file.exists().timeout(diskTimeout)) {
          final bytes = await file.readAsBytes().timeout(diskTimeout);
          if (bytes.isNotEmpty && isValidCardImageBytes(bytes)) {
            debugPrint('Storage: $path из дискового кэша '
                '(${bytes.length} байт)');
            return bytes;
          }
          debugPrint('Storage: повреждённый дисковый кэш $path '
              '(${bytes.length} байт) — удаляем');
          await file.delete().timeout(diskTimeout);
        }
      } on TimeoutException {
        debugPrint('Storage: таймаут чтения дискового кэша $path');
      } catch (e) {
        debugPrint('Storage: ошибка чтения дискового кэша $path: $e');
      }
    }
    final sw = Stopwatch()..start();
    final bytes = await readStreamWithStallTimeout(
      _client.storage.from(bucket).downloadStream(path),
      downloadTimeout,
    );
    if (bytes.isEmpty) {
      throw StorageFailure(
        kind: StorageErrorKind.invalidImage,
        operation: 'download',
        path: path,
        message: 'Storage вернул пустую картинку',
      );
    }
    if (!isValidCardImageBytes(bytes)) {
      throw StorageFailure(
        kind: StorageErrorKind.invalidImage,
        operation: 'download',
        path: path,
        message: 'Получены повреждённые данные картинки '
            '(${bytes.length} байт)',
      );
    }
    debugPrint('Storage: $path скачано из облака '
        '(${bytes.length} байт, ${sw.elapsedMilliseconds} мс)');
    return bytes;
  }

  /// Скачивает байты файла как есть, без проверки целостности и без
  /// записи в кэш — для диагностики битых картинок.
  Future<Uint8List> downloadRaw(String path) => readStreamWithStallTimeout(
        _client.storage.from(bucket).downloadStream(path),
        downloadTimeout,
      );

  /// Собирает поток байтов, сбрасывая таймаут простоя на каждый чанк.
  /// Первый чанк ждём не дольше [stallTimeout] (подключение и заголовки);
  /// если данные перестали идти — обрываем запрос с [TimeoutException].
  /// Ошибки потока (например, StorageException с кодом 403/404) проходят
  /// как есть, чтобы классификация сбоя не менялась.
  static Future<Uint8List> readStreamWithStallTimeout(
    Stream<Uint8List> stream,
    Duration stallTimeout,
  ) {
    final completer = Completer<Uint8List>();
    final builder = BytesBuilder(copy: false);
    Timer? stall;
    late StreamSubscription<Uint8List> sub;
    void arm() {
      stall?.cancel();
      stall = Timer(stallTimeout, () {
        unawaited(sub.cancel());
        if (!completer.isCompleted) {
          completer.completeError(TimeoutException(
            'Нет данных от хранилища ${stallTimeout.inSeconds} с '
            '(получено ${builder.length} байт)',
            stallTimeout,
          ));
        }
      });
    }

    sub = stream.listen(
      (chunk) {
        builder.add(chunk);
        arm();
      },
      onError: (Object e, StackTrace st) {
        stall?.cancel();
        if (!completer.isCompleted) completer.completeError(e, st);
      },
      onDone: () {
        stall?.cancel();
        if (!completer.isCompleted) completer.complete(builder.toBytes());
      },
      cancelOnError: true,
    );
    arm();
    return completer.future.whenComplete(() {
      stall?.cancel();
      unawaited(sub.cancel());
    });
  }

  /// Фоновая загрузка картинок в кэш (после старта/синхронизации),
  /// чтобы виджеты показывали их мгновенно. Ошибки уже сохранены в
  /// сервисе и показываются заглушкой с кнопкой повтора.
  Future<void> precacheImages(Iterable<String> paths) async {
    final queue = paths
        .where((p) =>
            !_cache.containsKey(p) &&
            !_pending.containsKey(p) &&
            !_errors.containsKey(p))
        .toList();
    if (queue.isEmpty) return;
    // На медленной мобильной сети четыре потока делят канал так, что
    // крупные файлы не успевают в общий предел; двух достаточно.
    const workers = 2;
    var i = 0;
    Future<void> worker() async {
      while (i < queue.length) {
        final path = queue[i++];
        try {
          await downloadImage(path);
        } catch (_) {
          // Ошибка записана в _errors и показана в интерфейсе.
        }
      }
    }

    await Future.wait(List.generate(workers, (_) => worker()));
  }

  void invalidate(String path) {
    _generation[path] = (_generation[path] ?? 0) + 1;
    final removedCache = _cache.remove(path) != null;
    final hadError = _errors.remove(path) != null;
    _pending.remove(path);
    _cancelAutoRetry(path);
    _autoRetries.remove(path);
    _deleteDiskCache(path);
    if (removedCache || hadError) _notify();
  }

  void _deleteDiskCache(String path) {
    _cacheFile(path).then((file) async {
      try {
        if (file != null && await file.exists()) {
          await file.delete().timeout(diskTimeout);
        }
      } catch (e) {
        debugPrint('Storage: не удалось удалить файл кэша $path: $e');
      }
    }).catchError((Object _) {});
  }

  Future<File?> _cacheFile(String path) async {
    try {
      var dir = _cacheDir;
      if (dir == null) {
        dir = await () async {
          final base = await getApplicationSupportDirectory();
          final dir = Directory('${base.path}/image_cache');
          await dir.create(recursive: true);
          return dir;
        }()
            .timeout(diskTimeout);
        _cacheDir = dir;
      }
      final name = path.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      return File('${dir.path}/$name');
    } catch (e) {
      debugPrint('Storage: не удалось получить каталог кэша: $e');
      return null;
    }
  }

  /// Атомарная запись: сначала во временный файл, потом переименование,
  /// чтобы при обрыве приложения не остался обрезанный файл кэша.
  void _writeDiskCache(String path, Uint8List bytes) {
    _cacheFile(path).then((file) async {
      if (file == null) return;
      final tmp = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      try {
        await tmp.writeAsBytes(bytes, flush: true).timeout(diskTimeout);
        await tmp.rename(file.path).timeout(diskTimeout);
      } catch (e) {
        debugPrint('Storage: не удалось записать кэш $path: $e');
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    super.dispose();
  }
}
