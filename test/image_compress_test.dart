import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:my_track_evo/services/image_compress_service.dart';
import 'package:my_track_evo/services/storage_service.dart';

void main() {
  test('compressCardImage уменьшает большое JPEG и пережимает в JPEG', () async {
    final source = img.Image(width: 2400, height: 1200);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgb(x, y, x % 256, y % 256, (x + y) % 256);
      }
    }
    final original = img.encodeJpg(source, quality: 95);
    expect(img.decodeImage(original)!.width, 2400);

    final result = await compressCardImage(original, extension: 'jpg');

    expect(result.extension, 'jpg');
    final decoded = img.decodeImage(result.bytes)!;
    expect(decoded.width, maxCardImageSide);
    expect(decoded.height, 960);
    expect(result.bytes.length, lessThan(original.length));
  });

  test('compressCardImage сохраняет PNG как PNG', () async {
    final source = img.Image(width: 300, height: 200);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgba(x, y, x % 256, y % 256, (x * y) % 256, 128);
      }
    }
    final original = img.encodePng(source);

    final result = await compressCardImage(original, extension: 'png');

    expect(result.extension, 'png');
    expect(img.decodeImage(result.bytes)!.width, 300);
  });

  test('compressCardImage на мусорных данных возвращает исходные байты',
      () async {
    final garbage = Uint8List.fromList(List<int>.generate(64, (i) => i));
    final result = await compressCardImage(garbage, extension: 'jpg');
    expect(result.extension, 'jpg');
    expect(result.bytes, garbage);
  });

  test('compressCardImage всегда пережимает BMP в PNG, даже без выигрыша',
      () async {
    // 1x1 BMP меньше PNG — старый код оставил бы BMP под видом .png.
    final source = img.Image(width: 1, height: 1);
    source.setPixelRgb(0, 0, 10, 20, 30);
    final bmp = img.encodeBmp(source);
    expect(bmp[0], 0x42);
    expect(bmp[1], 0x4D);

    final result = await compressCardImage(bmp, extension: 'png');

    expect(result.extension, 'png');
    expect(StorageService.isValidCardImageBytes(result.bytes), true);
    expect(img.decodeImage(result.bytes)!.width, 1);
  });

  test('compressCardImage на нечитаемом BMP бросает ошибку, а не сохраняет его',
      () async {
    final brokenBmp = Uint8List.fromList(
        [0x42, 0x4D, ...List<int>.generate(64, (i) => i)]);
    await expectLater(
      compressCardImage(brokenBmp, extension: 'png'),
      throwsFormatException,
    );
  });

  test('detectImageExtension определяет формат по сигнатуре', () {
    final png = Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 2)));
    final jpg = Uint8List.fromList(img.encodeJpg(img.Image(width: 2, height: 2)));
    final bmp = Uint8List.fromList(img.encodeBmp(img.Image(width: 2, height: 2)));
    expect(detectImageExtension(png), 'png');
    expect(detectImageExtension(jpg), 'jpg');
    expect(detectImageExtension(bmp), 'bmp');
    expect(detectImageExtension(Uint8List.fromList([1, 2, 3])), null);
  });
}
