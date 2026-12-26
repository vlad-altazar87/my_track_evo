import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/task_card.dart';
import '../services/storage_service.dart';
import '../theme/app_themes.dart';

/// Картинка карточки из Supabase Storage либо цветная заглушка.
///
/// Загрузка привязана к пути и не перезапускается при перестроении
/// виджета; при ошибке (например, сеть ещё не готова при старте
/// приложения) повторяется автоматически — иначе картинка не появлялась
/// до переключения режима отображения. Кэш в памяти отдаётся мгновенно,
/// декодирование ограничивается размером виджета — важно для Android.
class CardImage extends StatefulWidget {
  const CardImage({
    super.key,
    required this.card,
    this.fit = BoxFit.cover,
    this.showTitle = true,
  });

  final TaskCard card;
  final BoxFit fit;
  final bool showTitle;

  @override
  State<CardImage> createState() => _CardImageState();
}

class _CardImageState extends State<CardImage> {
  static const _maxAttempts = 4;

  Uint8List? _bytes;
  bool _failed = false;
  int _attempt = 0;
  Timer? _retry;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CardImage old) {
    super.didUpdateWidget(old);
    if (old.card.imagePath != widget.card.imagePath) {
      _retry?.cancel();
      _attempt = 0;
      _bytes = null;
      _failed = false;
      _load();
      return;
    }
    // Кэш мог наполниться фоновой загрузкой после нашей неудачи.
    if (_bytes == null) {
      final path = widget.card.imagePath;
      if (path != null) {
        final cached = context.read<StorageService>().cachedBytes(path);
        if (cached != null) {
          setState(() {
            _bytes = cached;
            _failed = false;
          });
        }
      }
    }
  }

  void _load() {
    final path = widget.card.imagePath;
    if (path == null) return;
    final storage = context.read<StorageService>();
    final cached = storage.cachedBytes(path);
    if (cached != null) {
      _bytes = cached;
      _failed = false;
      return;
    }
    storage.downloadImage(path).then((bytes) {
      if (_disposed || widget.card.imagePath != path) return;
      setState(() {
        _bytes = bytes;
        _failed = false;
      });
    }).catchError((Object e, StackTrace st) {
      if (_disposed || widget.card.imagePath != path) return;
      debugPrint('CardImage: не удалось загрузить $path: $e');
      setState(() => _failed = true);
      if (_attempt < _maxAttempts) {
        _attempt++;
        _retry?.cancel();
        _retry = Timer(Duration(seconds: _attempt), () {
          if (!_disposed) _load();
        });
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    if (card.imagePath == null) return _placeholder(context);
    final bytes = _bytes;
    if (bytes != null) return _image(context, bytes);
    if (_failed) return _placeholder(context);
    return Container(
      color: AppCardColors.of(card.color).withValues(alpha: 0.25),
      child: const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }

  Widget _image(BuildContext context, Uint8List bytes) {
    final fit = widget.fit;
    final image = LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final width = constraints.maxWidth;
        final cacheWidth = width.isFinite && width > 0
            ? (width * dpr).ceil()
            : null;
        return Image.memory(
          bytes,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: cacheWidth,
          errorBuilder: (_, __, ___) => _placeholder(context),
        );
      },
    );
    if (fit == BoxFit.contain) {
      // При BoxFit.contain остаются пустые поля — заливаем цветом карточки.
      return ColoredBox(
        color: AppCardColors.of(widget.card.color).withValues(alpha: 0.12),
        child: image,
      );
    }
    return image;
  }

  Widget _placeholder(BuildContext context) {
    final card = widget.card;
    final color = AppCardColors.of(card.color);
    return Container(
      color: color.withValues(alpha: 0.28),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      child: widget.showTitle
          ? Text(
              card.title.isEmpty ? 'Без названия' : card.title,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            )
          : Icon(Icons.image_outlined, color: color, size: 32),
    );
  }
}
