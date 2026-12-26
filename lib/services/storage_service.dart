import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Картинки карточек в Supabase Storage с кэшем в памяти и на диске.
///
/// У всех сетевых операций есть таймаут: без него зависшее соединение
/// (частая ситуация на Android при смене Wi-Fi/мобильной сети) оставляло
/// виджет картинки со спиннером навсегда.
class StorageService {
  StorageService(this._client);

  final SupabaseClient _client;
  static const bucket = 'card-images';

  /// Таймаут одного скачивания/удаления.
  static const downloadTimeout = Duration(seconds: 15);

  /// Таймаут загрузки картинки в Storage.
  static const uploadTimeout = Duration(seconds: 30);

  /// Сколько раз пробуем скачать картинку до передачи ошибки в UI.
  static const maxDownloadAttempts = 2;

  final Map<String, Uint8List> _cache = {};
  final Map<String, Future<Uint8List>> _pending = {};
  Directory? _cacheDir;

  /// Байты картинки, если они уже в памяти (для мгновенного рендера).
  Uint8List? cachedBytes(String path) => _cache[path];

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
    await _client.storage.from(bucket).uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(upsert: true),
        ).timeout(uploadTimeout);
    storeInCache(path, bytes);
  }

  /// Кладёт байты в кэш памяти и диска — картинка видна без сети
  /// (например, добавленная офлайн и ещё не загруженная в Storage).
  void storeInCache(String path, Uint8List bytes) {
    _cache[path] = bytes;
    _writeDiskCache(path, bytes);
  }

  Future<void> deleteImage(String path) async {
    await _client.storage.from(bucket).remove([path]).timeout(downloadTimeout);
    invalidate(path);
  }

  Future<void> deleteImages(List<String> paths) async {
    if (paths.isEmpty) return;
    await _client.storage.from(bucket).remove(paths).timeout(downloadTimeout);
    for (final p in paths) {
      invalidate(p);
    }
  }

  /// Скачивание с кэшем в памяти и на диске; параллельные запросы
  /// одного пути объединяются в один сетевой вызов. Запрос ограничен
  /// таймаутом (с повтором) — иначе зависший сокет навсегда оставлял
  /// `_pending[path]` и спиннер в `CardImage`.
  Future<Uint8List> downloadImage(String path) {
    final cached = _cache[path];
    if (cached != null) return Future.value(cached);
    return _pending.putIfAbsent(
      path,
      () => _loadWithRetry(path).whenComplete(() => _pending.remove(path)),
    );
  }

  Future<Uint8List> _loadWithRetry(String path) async {
    Object? lastError;
    StackTrace? lastStack;
    for (var attempt = 1; attempt <= maxDownloadAttempts; attempt++) {
      try {
        return await _load(path);
      } catch (e, st) {
        lastError = e;
        lastStack = st;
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
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) {
            _cache[path] = bytes;
            return bytes;
          }
          // Пустой файл кэша — удаляем и качаем заново.
          await file.delete();
        }
      } catch (_) {
        // Повреждённый кэш — скачаем заново.
      }
    }
    final bytes = await _client.storage
        .from(bucket)
        .download(path)
        .timeout(downloadTimeout);
    if (bytes.isEmpty) {
      throw const FormatException('Storage вернул пустую картинку');
    }
    _cache[path] = bytes;
    _writeDiskCache(path, bytes);
    return bytes;
  }

  /// Фоновая загрузка картинок в кэш (после старта/синхронизации),
  /// чтобы виджеты показывали их мгновенно. Ошибки игнорируются —
  /// виджет повторит запрос сам.
  Future<void> precacheImages(Iterable<String> paths) async {
    final queue = paths.where((p) => !_cache.containsKey(p)).toList();
    const workers = 4;
    var i = 0;
    Future<void> worker() async {
      while (i < queue.length) {
        final path = queue[i++];
        try {
          await downloadImage(path);
        } catch (_) {}
      }
    }
    await Future.wait(List.generate(workers, (_) => worker()));
  }

  void invalidate(String path) {
    _cache.remove(path);
    _cacheFile(path).then((file) async {
      try {
        if (file != null && await file.exists()) await file.delete();
      } catch (_) {
        // Не удалось удалить файл кэша — не критично.
      }
    });
  }

  Future<File?> _cacheFile(String path) async {
    try {
      final dir = _cacheDir ??= await () async {
        final base = await getApplicationSupportDirectory();
        final dir = Directory('${base.path}/image_cache');
        await dir.create(recursive: true);
        return dir;
      }();
      final name = path.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      return File('${dir.path}/$name');
    } catch (_) {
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
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(file.path);
      } catch (_) {
        // Кэш на диске — необязательный.
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    });
  }
}
