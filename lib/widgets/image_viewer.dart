import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Полноэкранный просмотр картинки: масштабирование щипком/колесом мыши,
/// перемещение, закрытие крестиком. Работает на Windows и Android.
class ImageViewer extends StatelessWidget {
  const ImageViewer({super.key, required this.bytes, this.title = ''});

  final Uint8List bytes;
  final String title;

  static Future<void> show(
    BuildContext context, {
    required Uint8List bytes,
    String title = '',
  }) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
      builder: (_) => ImageViewer(bytes: bytes, title: title),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 8,
              child: Center(
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 8,
            right: 56,
            child: SafeArea(
              child: title.isEmpty
                  ? const SizedBox.shrink()
                  : Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70),
                    ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: IconButton(
                tooltip: 'Закрыть',
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
