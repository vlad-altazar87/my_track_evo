import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:my_track_evo/models/task_card.dart';
import 'package:my_track_evo/services/image_diagnostics_service.dart';
import 'package:my_track_evo/services/storage_service.dart';

void main() {
  Uint8List samplePng() =>
      Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 4)));
  Uint8List sampleBmp() =>
      Uint8List.fromList(img.encodeBmp(img.Image(width: 4, height: 4)));

  TaskCard card(String path) => TaskCard(
        id: 'c1',
        sectionId: 's1',
        userId: 'u1',
        title: 'Карточка',
        description: '',
        status: CardStatus.todo,
        color: 'grey',
        imagePath: path,
        createdAt: DateTime.utc(2026, 1, 1),
        startedAt: null,
        doneAt: null,
        archivedAt: null,
        position: 0,
      );

  group('ImageDiagnosticsService.problemOf', () {
    test('целые PNG и JPEG — без проблем', () {
      expect(
        ImageDiagnosticsService.problemOf(
            path: 'u1/c1.png', bytes: samplePng()),
        null,
      );
    });

    test('BMP под чужим расширением распознаётся', () {
      final problem = ImageDiagnosticsService.problemOf(
          path: 'u1/c1.png', bytes: sampleBmp());
      expect(problem, contains('BMP'));
      expect(problem, contains('.png'));
    });

    test('обрезанный PNG считается повреждённым', () {
      final png = samplePng();
      final problem = ImageDiagnosticsService.problemOf(
        path: 'u1/c1.png',
        bytes: Uint8List.sublistView(png, 0, png.length - 8),
      );
      expect(problem, contains('повреждён'));
    });
  });

  group('ImageDiagnostic', () {
    test('isOk и problem для целой картинки', () {
      final d = ImageDiagnostic(card: card('u1/c1.png'), bytes: samplePng());
      expect(d.isOk, true);
      expect(d.problem, null);
      expect(d.format, 'png');
    });

    test('problem для BMP под .png', () {
      final d = ImageDiagnostic(card: card('u1/c1.png'), bytes: sampleBmp());
      expect(d.isOk, false);
      expect(d.format, 'bmp');
      expect(d.problem, contains('BMP'));
    });

    test('ошибка скачивания показывается как причина', () {
      const failure = StorageFailure(
        kind: StorageErrorKind.notFound,
        operation: 'download',
        path: 'u1/c1.png',
        message: 'Object not found',
        statusCode: 404,
      );
      final d = ImageDiagnostic(card: card('u1/c1.png'), failure: failure);
      expect(d.isOk, false);
      expect(d.problem, failure.userMessage);
    });
  });
}
