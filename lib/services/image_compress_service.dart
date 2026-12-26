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

/// Сжимает картинку карточки перед сохранением: уменьшает до
/// [maxCardImageSide] по длинной стороне и пережимает в JPEG (PNG — в PNG,
/// чтобы сохранить прозрачность). Выполняется в отдельном изоляте, чтобы не
/// подвешивать интерфейс. При ошибке или отсутствии выигрыша возвращает
/// исходные байты.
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
  return CompressedImage(bytes: bytes, extension: fallbackExt);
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
  // оставляем исходные байты.
  if (!needsResize && encoded.length >= args.bytes.length) {
    return null;
  }
  return CompressedImage(bytes: encoded, extension: outExt);
}
