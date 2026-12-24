import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/task_card.dart';
import '../services/storage_service.dart';
import '../theme/app_themes.dart';

/// Картинка карточки из Supabase Storage либо цветная заглушка.
class CardImage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final path = card.imagePath;
    if (path == null) return _placeholder(context);
    return FutureBuilder<Uint8List>(
      future: context.read<StorageService>().downloadImage(path),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return Image.memory(
            snapshot.data!,
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, __, ___) => _placeholder(context),
          );
        }
        if (snapshot.hasError) return _placeholder(context);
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
      },
    );
  }

  Widget _placeholder(BuildContext context) {
    final color = AppCardColors.of(card.color);
    return Container(
      color: color.withValues(alpha: 0.28),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      child: showTitle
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
