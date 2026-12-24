import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'services/auth_service.dart';
import 'services/data_service.dart';
import 'services/storage_service.dart';
import 'state/app_state.dart';
import 'state/theme_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppConfig.isSupabaseConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }
  runApp(const MyTrackEvoApp());
}

class MyTrackEvoApp extends StatelessWidget {
  const MyTrackEvoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        if (AppConfig.isSupabaseConfigured) ...[
          Provider<AuthService>(
              create: (_) => AuthService(Supabase.instance.client)),
          Provider<DataService>(
              create: (_) => DataService(Supabase.instance.client)),
          Provider<StorageService>(
              create: (_) => StorageService(Supabase.instance.client)),
          ChangeNotifierProxyProvider<DataService, AppState>(
            create: (context) => AppState(
              context.read<DataService>(),
              context.read<StorageService>(),
            ),
            update: (_, data, state) => state!,
          ),
        ],
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themes, _) => MaterialApp(
          title: 'My Track Evo',
          debugShowCheckedModeBanner: false,
          theme: themes.theme,
          home: const _Root(),
        ),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.isSupabaseConfigured) return const SetupScreen();
    final auth = context.read<AuthService>();
    return StreamBuilder<AuthState>(
      stream: auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = snapshot.data?.session ??
            Supabase.instance.client.auth.currentSession;
        if (session == null) return const AuthScreen();
        return const HomeScreen();
      },
    );
  }
}
