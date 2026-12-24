import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class StorageService {
  StorageService(this._client);

  final SupabaseClient _client;
  static const bucket = 'card-images';

  final Map<String, Uint8List> _cache = {};

  /// Загружает картинку карточки. Путь: `<uid>/<cardId>.<ext>`.
  Future<String> uploadImage({
    required String cardId,
    required Uint8List bytes,
    required String extension,
  }) async {
    final uid = _client.auth.currentUser!.id;
    final path = '$uid/$cardId.$extension';
    await _client.storage.from(bucket).uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(upsert: true),
        );
    _cache.remove(path);
    return path;
  }

  Future<void> deleteImage(String path) async {
    await _client.storage.from(bucket).remove([path]);
    _cache.remove(path);
  }

  Future<void> deleteImages(List<String> paths) async {
    if (paths.isEmpty) return;
    await _client.storage.from(bucket).remove(paths);
    for (final p in paths) {
      _cache.remove(p);
    }
  }

  Future<Uint8List> downloadImage(String path) async {
    final cached = _cache[path];
    if (cached != null) return cached;
    final bytes = await _client.storage.from(bucket).download(path);
    _cache[path] = bytes;
    return bytes;
  }

  void invalidate(String path) => _cache.remove(path);
}
