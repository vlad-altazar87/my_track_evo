import 'dart:typed_data';

import 'package:pasteboard/pasteboard.dart';

/// Чтение картинки из системного буфера обмена (Windows и Android).
class ClipboardService {
  Future<Uint8List?> readImage() async {
    try {
      return await Pasteboard.image;
    } catch (_) {
      return null;
    }
  }
}
