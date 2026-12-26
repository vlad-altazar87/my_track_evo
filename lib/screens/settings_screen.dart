import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/image_diagnostics_service.dart';
import '../services/storage_service.dart';
import '../models/notification_settings.dart';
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
  bool _backupBusy = false;
  bool _imagesBusy = false;
  String _imagesProgress = '';
  String _version = '';

  static const _remindOptions = [5, 10, 15, 30, 60, 120, 180, 1440];

  /// Настройки применяются локально сразу; при ошибке записи в базу
  /// (например, миграция ещё не выполнена) показываем сообщение.
  Future<void> _saveNotif(NotificationSettings settings) async {
    try {
      await context.read<AppState>().updateNotificationSettings(settings);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Настройка сохранена локально, но не записана в базу: $e')));
      }
    }
  }

  static String _remindLabel(int minutes) => switch (minutes) {
        < 60 => '$minutes мин',
        60 => '1 час',
        120 => '2 часа',
        180 => '3 часа',
        1440 => '1 день',
        _ => '${minutes ~/ 60} ч',
      };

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

  // ---------- Резервная копия (Windows) ----------

  Future<void> _exportBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    final state = context.read<AppState>();
    final storage = context.read<StorageService>();
    setState(() => _backupBusy = true);
    try {
      final json = await BackupService(state, storage).exportJson();
      if (!mounted) return;
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Сохранить резервную копию',
        fileName:
            'my-track-evo-backup-${now.year}${two(now.month)}${two(now.day)}.json',
        bytes: Uint8List.fromList(utf8.encode(json)),
        mimeType: 'application/json',
        windowsOptions: const WindowsOptions(saveExtensions: ['json']),
      );
      if (uri == null) return;
      messenger.showSnackBar(SnackBar(
          content: Text('Резервная копия сохранена: ${uri.toFilePath()}')));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Не удалось экспортировать: $e')));
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    final state = context.read<AppState>();
    final uid = context.read<AuthService>().currentUser?.id;
    if (uid == null) return;
    setState(() => _backupBusy = true);
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Открыть резервную копию',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (files.isEmpty) return;
      final bytes = await files.first.readAsBytes();
      final data = BackupService.parse(utf8.decode(bytes), uid);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Импортировать резервную копию?'),
          content: Text(
              'Разделов: ${data.sections.length}, карточек (включая архив): '
              '${data.cards.length}, картинок: ${data.images.length}.\n\n'
              'Существующие записи с теми же id будут обновлены, новые '
              'добавятся. Текущие данные не удаляются.'
              '${data.skippedImages > 0 ? '\n\nВнимание: ${data.skippedImages} картинок не было в копии (экспорт без сети).' : ''}'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Импортировать')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await state.importBackup(
        importSections: data.sections,
        importCards: data.cards,
        images: data.images,
      );
      messenger.showSnackBar(
          const SnackBar(content: Text('Импорт завершён')));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Не удалось импортировать: $e')));
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  // ---------- Проверка картинок ----------

  Future<void> _checkImages() async {
    final state = context.read<AppState>();
    final storage = context.read<StorageService>();
    setState(() {
      _imagesBusy = true;
      _imagesProgress = '';
    });
    try {
      final report = await ImageDiagnosticsService(storage).check(
        [...state.cards, ...state.archivedCards],
        onProgress: (done, total) {
          if (mounted) setState(() => _imagesProgress = '$done / $total');
        },
      );
      if (!mounted) return;
      final problems = report.where((r) => !r.isOk).toList();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Проверка картинок'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Картинок проверено: ${report.length}. '
                      'Без проблем: ${report.length - problems.length}. '
                      'С проблемами: ${problems.length}.'),
                  if (problems.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (final r in problems)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.card.title.isEmpty
                                  ? 'Без названия'
                                  : r.card.title,
                              style: Theme.of(ctx).textTheme.titleSmall,
                            ),
                            Text(
                              r.problem ?? 'Неизвестная проблема',
                              style: Theme.of(ctx)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                      color:
                                          Theme.of(ctx).colorScheme.error),
                            ),
                            Text(
                              r.card.imagePath ?? '',
                              style: Theme.of(ctx).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      'Чтобы починить картинку, откройте карточку и '
                      'добавьте картинку заново (из файла или буфера обмена).',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Закрыть')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Не удалось проверить картинки: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _imagesBusy = false;
          _imagesProgress = '';
        });
      }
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
    final state = context.watch<AppState>();
    final notif = state.notificationSettings;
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
          Text('Оповещения о дедлайнах',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Пуш на устройстве'),
                  subtitle: Text(Platform.isAndroid
                      ? 'Приходит в назначенное время, даже если приложение закрыто'
                      : 'Показывается, пока приложение запущено'),
                  value: notif.deadlinePush,
                  onChanged: (v) =>
                      _saveNotif(notif.copyWith(deadlinePush: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.mail_outline),
                  title: const Text('Письмо на почту'),
                  subtitle: Text(user?.email ?? ''),
                  value: notif.deadlineEmail,
                  onChanged: (v) =>
                      _saveNotif(notif.copyWith(deadlineEmail: v)),
                ),
                ListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Напоминать за'),
                  trailing: DropdownButton<int>(
                    value: notif.deadlineRemindMinutes,
                    items: [
                      for (final m in _remindOptions)
                        DropdownMenuItem(value: m, child: Text(_remindLabel(m))),
                    ],
                    onChanged: (m) {
                      if (m != null) {
                        _saveNotif(notif.copyWith(deadlineRemindMinutes: m));
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text('Оповещения о распорядке дня',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Пуш на устройстве'),
                  subtitle: Text(Platform.isAndroid
                      ? 'Ежедневно перед началом карточки; работает и при закрытом приложении'
                      : 'Показывается, пока приложение запущено'),
                  value: notif.schedulePush,
                  onChanged: (v) =>
                      _saveNotif(notif.copyWith(schedulePush: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.mail_outline),
                  title: const Text('Письмо на почту'),
                  subtitle: Text(user?.email ?? ''),
                  value: notif.scheduleEmail,
                  onChanged: (v) =>
                      _saveNotif(notif.copyWith(scheduleEmail: v)),
                ),
                ListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Напоминать за'),
                  trailing: DropdownButton<int>(
                    value: notif.scheduleRemindMinutes,
                    items: [
                      for (final m in _remindOptions)
                        DropdownMenuItem(value: m, child: Text(_remindLabel(m))),
                    ],
                    onChanged: (m) {
                      if (m != null) {
                        _saveNotif(notif.copyWith(scheduleRemindMinutes: m));
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Почтовые оповещения отправляет сервер Supabase (Edge Function '
            'notify + pg_cron). Если письма не приходят — выполните настройку '
            'по инструкции в README («Оповещения на почту»).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (Platform.isWindows) ...[
            const SizedBox(height: 16),
            Text('Резервная копия',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.download_outlined),
                    title: const Text('Экспорт базы в файл'),
                    subtitle: const Text(
                        'Разделы, карточки, архив и картинки — один JSON-файл'),
                    trailing: _backupBusy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : null,
                    onTap: _backupBusy ? null : _exportBackup,
                  ),
                  ListTile(
                    leading: const Icon(Icons.upload_outlined),
                    title: const Text('Импорт базы из файла'),
                    subtitle: const Text(
                        'Существующие записи обновятся, новые добавятся'),
                    onTap: _backupBusy ? null : _importBackup,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text('Картинки', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.image_search_outlined),
              title: const Text('Проверить картинки'),
              subtitle: Text(_imagesBusy
                  ? 'Проверка… $_imagesProgress'
                  : 'Найдёт битые файлы в хранилище и покажет причину '
                      'по каждой карточке'),
              trailing: _imagesBusy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : null,
              onTap: _imagesBusy ? null : _checkImages,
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
