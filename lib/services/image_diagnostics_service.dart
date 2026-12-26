import 'dart:typed_data';

import '../models/task_card.dart';
import 'image_compress_service.dart';
import 'storage_service.dart';

/// Результат проверки одной картинки карточки.
class ImageDiagnostic {
  const ImageDiagnostic({required this.card, this.bytes, this.failure});

  final TaskCard card;

  /// Скачанные байты (null, если скачивание не удалось).
  final Uint8List? bytes;

  /// Ошибка скачивания (сеть, 404, доступ).
  final StorageFailure? failure;

  /// Реальный формат байтов по сигнатуре: png/jpg/bmp, null — неизвестен.
  String? get format =>
      bytes == null ? null : detectImageExtension(bytes!);

  bool get isOk =>
      failure == null &&
      bytes != null &&
      StorageService.isValidCardImageBytes(bytes!);

  /// Причина проблемы для отчёта (null, если картинка в порядке).
  String? get problem {
    if (failure != null) return failure!.userMessage;
    final b = bytes;
    if (b == null) return 'Файл не скачан';
    if (StorageService.isValidCardImageBytes(b)) return null;
    return ImageDiagnosticsService.problemOf(
        path: card.imagePath ?? '', bytes: b);
  }
}

/// Проверка картинок карточек: скачивает файлы и определяет, почему
/// часть из них не показывается (BMP под чужим расширением, обрезанный
/// файл, отсутствие файла в хранилище).
class ImageDiagnosticsService {
  ImageDiagnosticsService(this._storage);

  final StorageService _storage;

  /// Классификация уже скачанных байтов (без сети) — вынесена отдельно
  /// для тестов.
  static String? problemOf({required String path, required Uint8List bytes}) {
    if (StorageService.isValidCardImageBytes(bytes)) return null;
    final format = detectImageExtension(bytes);
    if (format == 'bmp') {
      final ext = path.contains('.') ? path.split('.').last : '?';
      return 'BMP-скриншот сохранён как .$ext — формат не поддерживается, '
          'переприкрепите картинку';
    }
    return 'Файл повреждён или обрезан '
        '(${bytes.length} байт, формат: ${format ?? 'неизвестен'})';
  }

  /// Проверяет картинки всех переданных карточек (доска и архив).
  /// Уже скачанные картинки берутся из кэша памяти, остальные качаются
  /// в 4 потока. [onProgress] вызывается после каждой картинки.
  Future<List<ImageDiagnostic>> check(
    Iterable<TaskCard> cards, {
    void Function(int done, int total)? onProgress,
  }) async {
    final withImages =
        cards.where((c) => c.imagePath != null).toList();
    final results = List<ImageDiagnostic?>.filled(withImages.length, null);
    var done = 0;
    var i = 0;
    Future<void> worker() async {
      while (i < withImages.length) {
        final index = i++;
        final card = withImages[index];
        final path = card.imagePath!;
        try {
          final bytes = _storage.cachedBytes(path) ??
              await _storage.downloadRaw(path);
          results[index] = ImageDiagnostic(card: card, bytes: bytes);
        } catch (e) {
          results[index] = ImageDiagnostic(
            card: card,
            failure:
                StorageFailure.classify(e, operation: 'download', path: path),
          );
        }
        done++;
        onProgress?.call(done, withImages.length);
      }
    }

    const workers = 4;
    await Future.wait(List.generate(
        workers > withImages.length ? withImages.length : workers,
        (_) => worker()));
    return results.whereType<ImageDiagnostic>().toList();
  }
}
