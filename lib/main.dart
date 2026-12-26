import 'dart:async';
import 'dart:io';

import 'package:http/io_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'services/auth_service.dart';
import 'services/data_service.dart';
import 'services/notification_service.dart';
import 'services/storage_service.dart';
import 'state/app_state.dart';
import 'state/theme_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppConfig.isSupabaseConfigured) {
    // Таймауты на уровне HTTP-клиента: подключение и простаивающие
    // соединения не должны висеть бесконечно (актуально для Android).
    final httpClient = IOClient(
      HttpClient()
        ..connectionTimeout = const Duration(seconds: 15)
        ..idleTimeout = const Duration(seconds: 15),
    );
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
      httpClient: httpClient,
    );
    // «Запомнить меня» снят — сессия не переживает перезапуск приложения.
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('remember_me') == false) {
      await Supabase.instance.client.auth.signOut();
    }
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
            create: (_) => StorageService(Supabase.instance.client),
            dispose: (_, storage) => storage.dispose(),
          ),
          ChangeNotifierProxyProvider<DataService, AppState>(
            create: (context) => AppState(
              context.read<DataService>(),
              context.read<StorageService>(),
            ),
            update: (_, data, state) => state!,
          ),
          Provider<NotificationService>(
            create: (context) => NotificationService(context.read<AppState>()),
            dispose: (_, service) => service.dispose(),
          ),
        ],
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themes, _) => MaterialApp(
          title: 'My Track Evo',
          debugShowCheckedModeBanner: false,
          theme: themes.theme,
          home: const _SplashGate(),
        ),
      ),
    );
  }
}

/// Сплэш при запуске: логотип проекта на 2 секунды (Windows и Android).
class _SplashGate extends StatefulWidget {
  const _SplashGate();

  @override
  State<_SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<_SplashGate> {
  bool _done = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return const _Root();
    return Scaffold(
      backgroundColor: const Color(0xFFF1F1F1),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: Image.asset(
                'assets/logo.jpeg',
                width: 220,
                height: 220,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'My Track Evo',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: const Color(0xFF333333),
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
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
