import 'package:material_ui/material_ui.dart';

/// Показывается, если не заданы SUPABASE_URL / SUPABASE_ANON_KEY.
class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.cloud_off_outlined, size: 40, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text('Подключите Supabase',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  const Text(
                    'Приложению нужны параметры проекта Supabase.\n\n'
                    '1. Создайте бесплатный проект на supabase.com.\n'
                    '2. Выполните supabase/schema.sql в SQL Editor.\n'
                    '3. Скопируйте Project URL и anon public key '
                    '(Settings -> API).\n'
                    '4. Задайте их в lib/config.dart (defaultValue) или через '
                    '--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=... '
                    'и перезапустите приложение.',
                    style: TextStyle(height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
