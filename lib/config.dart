/// Конфигурация приложения.
///
/// Значения можно задать двумя способами:
/// 1. через --dart-define при запуске/сборке (см. .vscode/launch.json);
/// 2. вписав значения прямо в defaultValue ниже.
library;

class AppConfig {
  /// URL проекта Supabase: Dashboard -> Settings -> API -> Project URL.
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://uewystgvlbwarqpswcwx.supabase.co',
  );

  /// Публичный anon-ключ: Dashboard -> Settings -> API -> anon public.
  static const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_vOdXaFJiFZU22Hst2sucew_ukaXL66b',
  );

  /// Репозиторий GitHub для проверки обновлений (формат "owner/repo").
  static const githubRepo = String.fromEnvironment(
    'GITHUB_REPO',
    defaultValue: 'vlad-altazar87/my_track_evo',
  );

  static bool get isSupabaseConfigured =>
      isValidProjectUrl(supabaseUrl) && supabaseAnonKey.isNotEmpty;

  /// URL обязан быть абсолютным https-адресом: иначе Supabase строит запросы
  /// вида «<ключ>/auth/v1/token» и вход падает с «No host specified in URI».
  static bool isValidProjectUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }
}
