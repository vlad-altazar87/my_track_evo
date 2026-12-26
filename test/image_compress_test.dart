import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:my_track_evo/services/image_compress_service.dart';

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
}
