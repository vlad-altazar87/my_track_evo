import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Результат сжатия картинки: байты и расширение файла (jpg или png).
class CompressedImage {
  const CompressedImage({required this.bytes, required this.extension});

  final Uint8List bytes;
  final String extension;
}

/// Максимальная длинная сторона картинки карточки (px).
const int maxCardImageSide = 1920;

/// Качество JPEG при сохранении картинки карточки.
const int cardJpegQuality = 82;

/// Определяет реальный формат картинки по сигнатуре байтов (png/jpg/bmp).
/// Нужен, чтобы не сохранять неподдерживаемые или устаревшие данные под
/// чужим расширением (например, BMP из буфера обмена Windows как `.png`).
String? detectImageExtension(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpg';
  }
  if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
    return 'bmp';
  }
  return null;
}

/// Является ли картинка BMP (устаревший формат из буфера обмена Windows).
bool isBmpImageBytes(Uint8List bytes) =>
    bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D;

/// Сжимает картинку карточки перед сохранением: уменьшает до
/// [maxCardImageSide] по длинной стороне и пережимает в JPEG (PNG — в PNG,
/// чтобы сохранить прозрачность). Выполняется в отдельном изоляте, чтобы не
/// подвешивать интерфейс. При ошибке или отсутствии выигрыша возвращает
/// исходные байты с реально определённым расширением.
Future<CompressedImage> compressCardImage(
  Uint8List bytes, {
  String? extension,
}) async {
  final ext = (extension ?? '').toLowerCase();
  final isPng = ext == 'png';
  final fallbackExt = isPng ? 'png' : 'jpg';
  try {
    final result = await compute(
      _compressSync,
      _CompressArgs(bytes: bytes, isPng: isPng),
    );
    if (result != null) return result;
  } catch (_) {
    // Не смогли декодировать/сжать — сохраняем как есть.
  }
  if (isBmpImageBytes(bytes)) {
    // BMP (буфер обмена Windows) Flutter не показывает: сохранить его
    // нельзя даже под правильным расширением — сообщаем об ошибке.
    throw const FormatException(
        'не удалось обработать BMP-картинку из буфера обмена');
  }
  return CompressedImage(
    bytes: bytes,
    extension: detectImageExtension(bytes) ?? fallbackExt,
  );
}

class _CompressArgs {
  const _CompressArgs({required this.bytes, required this.isPng});

  final Uint8List bytes;
  final bool isPng;
}

CompressedImage? _compressSync(_CompressArgs args) {
  final decoded = img.decodeImage(args.bytes);
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  final originalMaxSide =
      image.width >= image.height ? image.width : image.height;
  final needsResize = originalMaxSide > maxCardImageSide;
  if (needsResize) {
    image = image.width >= image.height
        ? img.copyResize(
            image,
            width: maxCardImageSide,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            image,
            height: maxCardImageSide,
            interpolation: img.Interpolation.average,
          );
  }

  final Uint8List encoded;
  final String outExt;
  if (args.isPng) {
    encoded = img.encodePng(image, level: 6);
    outExt = 'png';
  } else {
    encoded = img.encodeJpg(image, quality: cardJpegQuality);
    outExt = 'jpg';
  }

  // Если картинка уже небольшая и перекодирование только увеличило размер —
  // оставляем исходные байты. Для BMP (из буфера обмена) всегда пережимаем:
  // несжатый BMP нельзя оставлять в облаке под расширением .png/.jpg.
  final isBmpInput = isBmpImageBytes(args.bytes);
  if (!needsResize && !isBmpInput && encoded.length >= args.bytes.length) {
    return null;
  }
  return CompressedImage(bytes: encoded, extension: outExt);
}
