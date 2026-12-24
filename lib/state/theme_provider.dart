import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_themes.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeProvider() {
    _load();
  }

  static const _key = 'app_theme';
  AppThemeKind _kind = AppThemeKind.light;

  AppThemeKind get kind => _kind;
  ThemeData get theme => _kind.build();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_key);
    if (name != null) {
      _kind = AppThemeKind.values.firstWhere(
        (k) => k.name == name,
        orElse: () => AppThemeKind.light,
      );
      notifyListeners();
    }
  }

  Future<void> setKind(AppThemeKind kind) async {
    _kind = kind;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, kind.name);
  }
}
