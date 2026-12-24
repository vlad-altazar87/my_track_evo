import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_track_evo/screens/setup_screen.dart';
import 'package:my_track_evo/theme/app_themes.dart';

void main() {
  testWidgets('SetupScreen показывает инструкцию подключения Supabase',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppThemeKind.light.build(),
      home: const SetupScreen(),
    ));
    expect(find.text('Подключите Supabase'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
  });
}
