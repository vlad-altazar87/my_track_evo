import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/auth_service.dart';
import '../services/update_service.dart';
import '../state/app_state.dart';
import '../state/theme_provider.dart';
import '../theme/app_themes.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _updates = UpdateService();
  bool _checkingUpdate = false;
  String _version = '';

  @override
  void initState() {
    super.initState();
    _updates.currentVersion().then((v) {
      if (mounted) setState(() => _version = v);
    });
  }

  Future<void> _checkUpdate() async {
    setState(() => _checkingUpdate = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final info = await _updates.check();
      if (!mounted) return;
      if (info == null) {
        messenger.showSnackBar(const SnackBar(
            content: Text('Обновлений нет — установлена последняя версия')));
        return;
      }
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Доступна версия ${info.version}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(info.notes.isEmpty
                    ? 'Скачать и установить обновление?'
                    : info.notes),
                if (Platform.isWindows) ...[
                  const SizedBox(height: 12),
                  Text(
                    'При запуске обновления Windows может показать окно '
                    'SmartScreen «Windows защитила ваш компьютер» — сборка '
                    'не подписана сертификатом издателя. Нажмите '
                    '«Подробнее» → «Выполнить в любом случае».',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Позже')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Обновить')),
          ],
        ),
      );
      if (accepted == true) {
        if (info.assetUrl == null) {
          await launchUrl(Uri.parse(info.pageUrl));
        } else {
          messenger.showSnackBar(const SnackBar(
              content: Text('Скачивание обновления…'),
              duration: Duration(seconds: 30)));
          await _updates.downloadAndOpen(info);
        }
      }
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Не удалось проверить обновления: $e')));
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _logout() async {
    final auth = context.read<AuthService>();
    final state = context.read<AppState>();
    state.reset();
    await auth.signOut();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _deleteAccount() async {
    final first = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить профиль?'),
        content: const Text(
            'Будут безвозвратно удалены: профиль, все разделы, карточки, '
            'архив и картинки. Это действие нельзя отменить.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Продолжить')),
        ],
      ),
    );
    if (first != true || !mounted) return;
    final second = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Вы уверены?'),
        content: const Text('Последнее предупреждение: данные не восстановить.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Удалить навсегда')),
        ],
      ),
    );
    if (second != true || !mounted) return;
    final auth = context.read<AuthService>();
    final state = context.read<AppState>();
    try {
      final imagePaths = [
        ...state.cards,
        ...state.archivedCards,
      ].map((c) => c.imagePath).whereType<String>().toList();
      await state.storage.deleteImages(imagePaths);
      state.reset();
      await auth.deleteAccount();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка удаления: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthService>();
    final themes = context.watch<ThemeProvider>();
    final scheme = Theme.of(context).colorScheme;
    final user = auth.currentUser;

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FutureBuilder<String>(
                future: auth.displayName(),
                builder: (context, snap) => Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(Icons.person_outline,
                          color: scheme.onPrimaryContainer),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(snap.data ?? 'Профиль',
                              style:
                                  Theme.of(context).textTheme.titleMedium),
                          Text(user?.email ?? '',
                              style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Цветовая тема', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: RadioGroup<AppThemeKind>(
              groupValue: themes.kind,
              onChanged: (k) {
                if (k != null) themes.setKind(k);
              },
              child: Column(
                children: AppThemeKind.values
                    .map((kind) => RadioListTile<AppThemeKind>(
                          title: Text(kind.title),
                          value: kind,
                        ))
                    .toList(),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Приложение', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.system_update_outlined),
                  title: const Text('Проверить обновления'),
                  subtitle: Text(_version.isEmpty
                      ? 'Версия…'
                      : 'Текущая версия: $_version'),
                  trailing: _checkingUpdate
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : null,
                  onTap: _checkingUpdate ? null : _checkUpdate,
                ),
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('My Track Evo'),
                  subtitle: Text(
                      'Трекер задач · Flutter + Supabase · Windows / Android'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Выйти из профиля'),
                  onTap: _logout,
                ),
                ListTile(
                  leading: Icon(Icons.delete_forever_outlined,
                      color: scheme.error),
                  title: Text('Удалить профиль',
                      style: TextStyle(color: scheme.error)),
                  subtitle: const Text('Удалит аккаунт и все данные навсегда'),
                  onTap: _deleteAccount,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
