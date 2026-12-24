import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../config.dart';

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.notes,
    required this.assetUrl,
    required this.assetName,
    required this.pageUrl,
  });

  final String version;
  final String notes;
  final String? assetUrl;
  final String? assetName;
  final String pageUrl;
}

/// Обновления через GitHub Releases:
/// Windows — скачивание и запуск установщика/архива,
/// Android — скачивание APK и запуск системного установщика.
class UpdateService {
  Future<String> currentVersion() async =>
      (await PackageInfo.fromPlatform()).version;

  /// Возвращает UpdateInfo, если на GitHub есть версия новее текущей.
  Future<UpdateInfo?> check() async {
    if (AppConfig.githubRepo.isEmpty) return null;
    final current = await currentVersion();
    final res = await http.get(
      Uri.parse(
          'https://api.github.com/repos/${AppConfig.githubRepo}/releases/latest'),
      headers: {'Accept': 'application/vnd.github+json'},
    );
    if (res.statusCode != 200) return null;
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = (data['tag_name'] as String? ?? '').replaceFirst(RegExp(r'^v'), '');
    if (tag.isEmpty || !_isNewer(tag, current)) return null;

    final assets = (data['assets'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    final wanted = Platform.isAndroid
        ? assets.where((a) => (a['name'] as String).endsWith('.apk'))
        : assets.where((a) =>
            (a['name'] as String).endsWith('.exe') ||
            (a['name'] as String).endsWith('.zip'));
    final asset = wanted.isEmpty ? null : wanted.first;

    return UpdateInfo(
      version: tag,
      notes: data['body'] as String? ?? '',
      assetUrl: asset?['browser_download_url'] as String?,
      assetName: asset?['name'] as String?,
      pageUrl: data['html_url'] as String? ??
          'https://github.com/${AppConfig.githubRepo}/releases',
    );
  }

  /// Скачивает артефакт обновления и открывает его (установщик/APK).
  Future<String> downloadAndOpen(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final url = info.assetUrl;
    if (url == null) return info.pageUrl;

    final dir = Platform.isAndroid
        ? await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory()
        : await getDownloadsDirectory() ?? await getTemporaryDirectory();
    final file = File('${dir.path}/${info.assetName ?? 'my_track_evo_update'}');

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request);
      final total = response.contentLength ?? 0;
      var received = 0;
      final sink = file.openWrite();
      await response.stream.forEach((chunk) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call(received / total);
      });
      await sink.close();
    } finally {
      client.close();
    }

    if (Platform.isAndroid) {
      await OpenFilex.open(file.path,
          type: 'application/vnd.android.package-archive');
    } else {
      await OpenFilex.open(file.path);
    }
    return file.path;
  }

  static bool _isNewer(String remote, String local) {
    List<int> parse(String v) => v
        .split('+')
        .first
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList();
    final r = parse(remote);
    final l = parse(local);
    for (var i = 0; i < 3; i++) {
      final a = i < r.length ? r[i] : 0;
      final b = i < l.length ? l[i] : 0;
      if (a != b) return a > b;
    }
    return false;
  }
}
