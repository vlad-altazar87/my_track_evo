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
    this.zipUrl,
    this.zipName,
  });

  final String version;
  final String notes;
  final String? assetUrl;
  final String? assetName;
  final String pageUrl;

  /// Windows: portable-архив (для самообновления portable-версии).
  final String? zipUrl;
  final String? zipName;
}

/// Обновления через GitHub Releases:
/// Windows — установленная версия обновляется setup-ом, portable —
/// скачивает архив, заменяет свои файлы после выхода и перезапускается;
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
    final tag =
        (data['tag_name'] as String? ?? '').replaceFirst(RegExp(r'^v'), '');
    if (tag.isEmpty || !_isNewer(tag, current)) return null;

    final assets = (data['assets'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    String? nameOf(Map<String, dynamic>? a) => a?['name'] as String?;
    String? urlOf(Map<String, dynamic>? a) =>
        a?['browser_download_url'] as String?;

    Map<String, dynamic>? firstWhere(bool Function(String name) test) {
      for (final a in assets) {
        if (test(a['name'] as String? ?? '')) return a;
      }
      return null;
    }

    final apk = firstWhere((n) => n.endsWith('.apk'));
    final setup = firstWhere((n) => n.endsWith('.exe'));
    final zip = firstWhere((n) => n.endsWith('.zip'));
    final asset = Platform.isAndroid ? apk : (setup ?? zip);

    return UpdateInfo(
      version: tag,
      notes: data['body'] as String? ?? '',
      assetUrl: urlOf(asset),
      assetName: nameOf(asset),
      pageUrl: data['html_url'] as String? ??
          'https://github.com/${AppConfig.githubRepo}/releases',
      zipUrl: urlOf(zip),
      zipName: nameOf(zip),
    );
  }

  /// Скачивает артефакт обновления и запускает установку.
  /// Windows: после запуска установщика/скрипта приложение завершается,
  /// чтобы его файлы не были заблокированы.
  Future<String> downloadAndOpen(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    if (Platform.isAndroid) {
      final url = info.assetUrl;
      if (url == null) return info.pageUrl;
      final dir = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/${info.assetName ?? 'update.apk'}');
      await _download(url, file, onProgress);
      await OpenFilex.open(file.path,
          type: 'application/vnd.android.package-archive');
      return file.path;
    }

    if (Platform.isWindows) {
      final exe = File(Platform.resolvedExecutable);
      final appDir = exe.parent.path;
      final installed = File('$appDir/unins000.exe').existsSync();
      if (installed &&
          info.assetUrl != null &&
          (info.assetName?.endsWith('.exe') ?? false)) {
        // Установленная версия: запускаем setup, он сам закроет приложение.
        final dir = await getDownloadsDirectory() ??
            await getTemporaryDirectory();
        final file = File('${dir.path}/${info.assetName}');
        await _download(info.assetUrl!, file, onProgress);
        await OpenFilex.open(file.path);
        exit(0);
      }
      // Portable: распаковываем архив и заменяем файлы скриптом,
      // который дожидается выхода приложения и перезапускает его.
      final zipUrl = info.zipUrl ?? info.assetUrl;
      if (zipUrl == null) return info.pageUrl;
      final tmp = await getTemporaryDirectory();
      final work = Directory(
          '${tmp.path}/my_track_evo_update_${DateTime.now().millisecondsSinceEpoch}');
      await work.create(recursive: true);
      final zipFile = File('${work.path}/${info.zipName ?? 'update.zip'}');
      await _download(zipUrl, zipFile, onProgress);
      final extract = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        'Expand-Archive',
        '-LiteralPath',
        zipFile.path,
        '-DestinationPath',
        '${work.path}/update',
        '-Force',
      ]);
      if (extract.exitCode != 0) {
        throw Exception(
            'Не удалось распаковать обновление: ${extract.stderr}');
      }
      await zipFile.delete();
      final exeName = exe.uri.pathSegments.last;
      final batLines = [
        '@echo off',
        'set "SRC=%~dp0update"',
        'set "DST=$appDir"',
        ':wait',
        'tasklist /FI "IMAGENAME eq $exeName" 2>nul | find /I "$exeName" >nul',
        'if not errorlevel 1 (',
        '  timeout /t 1 /nobreak >nul',
        '  goto wait',
        ')',
        'robocopy "%SRC%" "%DST%" /E /IS /IT >nul',
        'start "" /D "%DST%" "$exeName"',
        'rmdir /S /Q "%SRC%"',
        'del "%~f0"',
      ];
      final bat = File('${work.path}/update.bat');
      await bat.writeAsString(batLines.join('\r\n'));
      await Process.start('cmd.exe', ['/c', bat.path],
          mode: ProcessStartMode.detached);
      exit(0);
    }

    // Прочие платформы — открываем страницу релиза.
    return info.pageUrl;
  }

  Future<void> _download(
    String url,
    File file,
    void Function(double progress)? onProgress,
  ) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw Exception(
            'Скачивание не удалось (HTTP ${response.statusCode})');
      }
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
