import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:my_track_evo/services/storage_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Uint8List samplePng() => Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 4)));
  Uint8List sampleJpg() => Uint8List.fromList(img.encodeJpg(img.Image(width: 4, height: 4)));

  group('StorageService.isValidCardImageBytes', () {
    test('целые PNG и JPEG принимаются', () {
      expect(StorageService.isValidCardImageBytes(samplePng()), true);
      expect(StorageService.isValidCardImageBytes(sampleJpg()), true);
    });

    test('обрезанные PNG и JPEG отклоняются', () {
      final png = samplePng();
      final jpg = sampleJpg();
      expect(
        StorageService.isValidCardImageBytes(
            Uint8List.sublistView(png, 0, png.length - 8)),
        false,
      );
      expect(
        StorageService.isValidCardImageBytes(
            Uint8List.sublistView(jpg, 0, jpg.length - 8)),
        false,
      );
    });

    test('мусор и HTML-ответ ошибки отклоняются', () {
      expect(
        StorageService.isValidCardImageBytes(Uint8List.fromList([1, 2, 3])),
        false,
      );
      expect(
        StorageService.isValidCardImageBytes(Uint8List.fromList(
            '<html><body>403 Forbidden</body></html>'.codeUnits)),
        false,
      );
    });
  });

  group('StorageFailure.classify', () {
    test('коды StorageException различаются по типу', () {
      final forbidden = StorageFailure.classify(
        const StorageException('new row violates row-level security policy',
            statusCode: '403'),
        operation: 'download',
        path: 'u1/c1.png',
      );
      expect(forbidden.kind, StorageErrorKind.forbidden);
      expect(forbidden.statusCode, 403);
      expect(forbidden.isRetryable, false);
      expect(forbidden.toString(), contains('403'));

      final notFound = StorageFailure.classify(
        const StorageException('Object not found', statusCode: '404'),
        operation: 'download',
        path: 'u1/c1.png',
      );
      expect(notFound.kind, StorageErrorKind.notFound);
      expect(notFound.isRetryable, false);

      final server = StorageFailure.classify(
        const StorageException('Internal error', statusCode: '500'),
        operation: 'upload',
        path: 'u1/c1.png',
      );
      expect(server.kind, StorageErrorKind.server);
      expect(server.isRetryable, true);
    });

    test('таймаут считается сетевой ошибкой и повторяется', () {
      final failure = StorageFailure.classify(
        TimeoutException('timed out'),
        operation: 'download',
        path: 'u1/c1.png',
      );
      expect(failure.kind, StorageErrorKind.network);
      expect(failure.isNetwork, true);
      expect(failure.isRetryable, true);
    });
  });

  group('StorageService кэш и состояние', () {
    late StorageService storage;

    setUp(() {
      final client = SupabaseClient('https://example.supabase.co', 'test-key');
      storage = StorageService(client);
    });

    tearDown(() => storage.dispose());

    test('целая картинка кэшируется и уведомляет слушателей', () {
      var notified = 0;
      storage.addListener(() => notified++);
      final png = samplePng();
      storage.storeInCache('u1/c1.png', png);
      expect(storage.cachedBytes('u1/c1.png'), same(png));
      expect(storage.errorOf('u1/c1.png'), null);
      expect(notified, 1);
    });

    test('битые байты не попадают в кэш', () {
      storage.storeInCache('u1/bad.png', Uint8List.fromList([1, 2, 3]));
      expect(storage.cachedBytes('u1/bad.png'), null);
    });

    test('invalidate очищает кэш', () {
      final png = samplePng();
      storage.storeInCache('u1/c1.png', png);
      storage.invalidate('u1/c1.png');
      expect(storage.cachedBytes('u1/c1.png'), null);
    });
  });

  group('StorageService.readStreamWithStallTimeout', () {
    test('медленный, но живой поток собирается целиком', () async {
      final controller = StreamController<Uint8List>();
      final future = StorageService.readStreamWithStallTimeout(
        controller.stream,
        const Duration(milliseconds: 100),
      );
      controller.add(Uint8List.fromList([1, 2]));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      controller.add(Uint8List.fromList([3]));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await controller.close();
      // Общая длительность больше таймаута простоя — спасает сброс на чанк.
      expect(await future, Uint8List.fromList([1, 2, 3]));
    });

    test('простой после первых байтов обрывает загрузку', () async {
      final controller = StreamController<Uint8List>();
      final future = StorageService.readStreamWithStallTimeout(
        controller.stream,
        const Duration(milliseconds: 50),
      );
      controller.add(Uint8List.fromList([1]));
      await expectLater(future, throwsA(isA<TimeoutException>()));
      expect(controller.hasListener, false);
    });

    test('зависшее подключение без первых байтов обрывается', () async {
      final controller = StreamController<Uint8List>();
      final future = StorageService.readStreamWithStallTimeout(
        controller.stream,
        const Duration(milliseconds: 50),
      );
      await expectLater(future, throwsA(isA<TimeoutException>()));
      expect(controller.hasListener, false);
    });

    test('ошибка потока проходит без подмены и классифицируется', () async {
      final controller = StreamController<Uint8List>();
      final future = StorageService.readStreamWithStallTimeout(
        controller.stream,
        const Duration(milliseconds: 100),
      );
      controller.addError(
        const StorageException('Object not found', statusCode: '404'),
      );
      await expectLater(future, throwsA(isA<StorageException>()));
      Object? caught;
      try {
        await future;
      } catch (e) {
        caught = e;
      }
      final failure = StorageFailure.classify(
        caught!,
        operation: 'download',
        path: 'u1/c1.png',
      );
      expect(failure.kind, StorageErrorKind.notFound);
    });
  });
}
