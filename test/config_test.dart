import 'package:flutter_test/flutter_test.dart';
import 'package:my_track_evo/config.dart';

void main() {
  group('AppConfig', () {
    test('defaultValue проекта валиден', () {
      expect(AppConfig.isSupabaseConfigured, true);
    });

    test('isValidProjectUrl отсекает ключ или мусор вместо URL', () {
      expect(AppConfig.isValidProjectUrl('sb_publishable_abc123'), false);
      expect(AppConfig.isValidProjectUrl(''), false);
      expect(AppConfig.isValidProjectUrl('http://x.supabase.co'), false);
      expect(AppConfig.isValidProjectUrl('https://x.supabase.co'), true);
    });
  });
}
