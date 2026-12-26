import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/task_card.dart';
import '../services/storage_service.dart';
import '../theme/app_themes.dart';

/// Картинка карточки из Supabase Storage либо цветная заглушка.
///
/// Состояние загрузки общее для всех виджетов одной карточки и хранится в
/// [StorageService]: спиннер показывается только пока идёт первая загрузка
/// (с общим таймаутом), при ошибке — заглушка с кнопкой «Повторить», а при
/// восстановлении связи картинка догружается сама.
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
  static const _maxDecodeRetries = 2;

  /// Байты, декодирование которых уже завершилось ошибкой (чтобы не
  /// запускать повторное скачивание бесконечно).
  Uint8List? _badDecodeBytes;
  String? _decodeFailedPath;
  int _decodeFailures = 0;

  @override
  void didUpdateWidget(covariant CardImage old) {
    super.didUpdateWidget(old);
    if (old.card.imagePath != widget.card.imagePath) {
      _badDecodeBytes = null;
      _decodeFailedPath = null;
      _decodeFailures = 0;
    }
  }

  void _startLoad() {
    final path = widget.card.imagePath;
    if (path == null) return;
    // Состояние загрузки хранится в StorageService и обновляет все
    // CardImage этого пути; здесь достаточно инициировать запрос.
    final storage = context.read<StorageService>();
    storage.ensureLoaded(path);
  }

  void _onDecodeError(Uint8List bytes) {
    final path = widget.card.imagePath;
    if (path == null || identical(_badDecodeBytes, bytes)) return;
    _badDecodeBytes = bytes;
    if (_decodeFailedPath != path) {
      _decodeFailedPath = path;
      _decodeFailures = 0;
    }
    if (_decodeFailures >= _maxDecodeRetries) {
      debugPrint('CardImage: повторные ошибки декодирования $path');
      return;
    }
    _decodeFailures++;
    final storage = context.read<StorageService>();
    // Декодирование происходит во время build — кэш чистим после кадра.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      debugPrint('CardImage: ошибка декодирования $path — сбрасываю кэш');
      storage.retryAfterDecodeError(path, bytes);
    });
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final path = card.imagePath;
    if (path == null) return _placeholder(context);
    final storage = context.read<StorageService>();
    return ListenableBuilder(
      listenable: storage,
      builder: (context, _) {
        final bytes = storage.cachedBytes(path);
        if (bytes != null) {
          if (!identical(bytes, _badDecodeBytes)) {
            _decodeFailures = 0;
            _decodeFailedPath = null;
          }
          return _image(context, bytes);
        }
        final error = storage.errorOf(path);
        if (error != null) return _errorPlaceholder(context, path, error);
        if (storage.isLoading(path)) return _loading(context);
        // Ещё не начинали загрузку (например, виджет пересоздан).
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _startLoad();
        });
        return _loading(context);
      },
    );
  }

  Widget _loading(BuildContext context) {
    return Container(
      color: AppCardColors.of(widget.card.color).withValues(alpha: 0.25),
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
          errorBuilder: (_, __, ___) {
            _onDecodeError(bytes);
            return _placeholder(context);
          },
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

  /// Заглушка ошибки: понятная причина и кнопка повтора. На маленьких
  /// превью (список, плитка, редактор) — компактная иконка обновления.
  Widget _errorPlaceholder(
    BuildContext context,
    String path,
    StorageFailure error,
  ) {
    final card = widget.card;
    final color = AppCardColors.of(card.color);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: color.withValues(alpha: 0.28),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < 160 || constraints.maxHeight < 140;
          final retry = IconButton(
            tooltip: 'Повторить загрузку',
            onPressed: () {
              context.read<StorageService>().retryImage(path);
            },
            icon: Icon(Icons.refresh, size: compact ? 18 : 20),
            color: scheme.onSurface,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            visualDensity: VisualDensity.compact,
          );
          if (compact) return retry;
          return Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.image_not_supported_outlined,
                  size: 28, color: color),
              const SizedBox(height: 4),
              Text(
                card.title.isEmpty ? 'Не удалось загрузить' : card.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 2),
              Text(
                error.userMessage,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: scheme.error),
              ),
              retry,
            ],
          );
        },
      ),
    );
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
