import 'package:material_ui/material_ui.dart';

/// Три базовые цветовые темы приложения.
enum AppThemeKind { light, dark, ocean }

extension AppThemeKindX on AppThemeKind {
  String get title => switch (this) {
        AppThemeKind.light => 'Светлая',
        AppThemeKind.dark => 'Тёмная',
        AppThemeKind.ocean => 'Океан',
      };

  ThemeData build() {
    final seed = switch (this) {
      AppThemeKind.light => const Color(0xFF4F6DF5),
      AppThemeKind.dark => const Color(0xFF8AB4F8),
      AppThemeKind.ocean => const Color(0xFF00897B),
    };
    final brightness = switch (this) {
      AppThemeKind.light => Brightness.light,
      AppThemeKind.dark => Brightness.dark,
      AppThemeKind.ocean => Brightness.light,
    };
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: switch (this) {
        AppThemeKind.light => const Color(0xFFF6F7FB),
        AppThemeKind.dark => const Color(0xFF121417),
        AppThemeKind.ocean => const Color(0xFFEFF7F6),
      },
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        color: scheme.surfaceContainerLow,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// 10 базовых цветов карточки. Серый — по умолчанию.
class AppCardColors {
  static const Map<String, Color> values = {
    'grey': Color(0xFF9E9E9E),
    'red': Color(0xFFE57373),
    'orange': Color(0xFFFFB74D),
    'yellow': Color(0xFFFFD54F),
    'green': Color(0xFF81C784),
    'teal': Color(0xFF4DB6AC),
    'blue': Color(0xFF64B5F6),
    'indigo': Color(0xFF7986CB),
    'purple': Color(0xFFBA68C8),
    'pink': Color(0xFFF06292),
  };

  static const Map<String, String> names = {
    'grey': 'Серый',
    'red': 'Красный',
    'orange': 'Оранжевый',
    'yellow': 'Жёлтый',
    'green': 'Зелёный',
    'teal': 'Бирюзовый',
    'blue': 'Синий',
    'indigo': 'Индиго',
    'purple': 'Фиолетовый',
    'pink': 'Розовый',
  };

  static Color of(String name) => values[name] ?? values['grey']!;
}
