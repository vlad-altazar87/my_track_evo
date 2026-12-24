import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_track_evo/theme/app_themes.dart';

void main() {
  test('три темы строятся без ошибок', () {
    for (final kind in AppThemeKind.values) {
      final theme = kind.build();
      expect(theme.useMaterial3, true);
      expect(theme.colorScheme, isNotNull);
    }
    expect(AppThemeKind.values.length, 3);
  });

  test('10 базовых цветов, серый по умолчанию', () {
    expect(AppCardColors.values.length, 10);
    expect(AppCardColors.of('grey'), AppCardColors.values['grey']);
    expect(AppCardColors.of('несуществующий'), AppCardColors.values['grey']);
  });

  test('тёмная тема имеет тёмную яркость', () {
    expect(AppThemeKind.dark.build().brightness, Brightness.dark);
  });
}
