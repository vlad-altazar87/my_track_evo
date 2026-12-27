import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../config.dart';
import '../models/task_card.dart';
import '../services/data_service.dart';
import '../state/app_state.dart';
import '../widgets/date_chips.dart';

/// Обработка нажатия кнопки «Старт» в уведомлении распорядка дня, когда
/// приложение закрыто: отдельный isolate поднимает Supabase (сессия
/// восстанавливается из локального хранилища) и переводит карточку
/// в столбец «В процессе» прямо в базе.
@pragma('vm:entry-point')
Future<void> notificationBackgroundHandler(NotificationResponse response) async {
  if (response.actionId != 'start') return;
  final id = response.payload;
  if (id == null || id.isEmpty) return;
  try {
    WidgetsFlutterBinding.ensureInitialized();
    if (!AppConfig.isSupabaseConfigured) return;
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;
    final data = DataService(client);
    final cards = await data.fetchCards();
    TaskCard? card;
    for (final c in cards) {
      if (c.id == id) {
        card = c;
        break;
      }
    }
    if (card == null || card.status == CardStatus.doing) return;
    final doingCount = cards
        .where((c) =>
            c.sectionId == card!.sectionId && c.status == CardStatus.doing)
        .length;
    await data.updateCard(card.copyWith(
      status: CardStatus.doing,
      position: doingCount.toDouble(),
      startedAt: DateTime.now().toUtc(),
      clearDoneAt: true,
    ));
  } catch (e) {
    debugPrint('notificationBackgroundHandler: $e');
  }
}

/// Локальные («пуш») уведомления о дедлайнах и распорядке дня.
///
/// Android: уведомления планируются системным планировщиком и приходят
/// в назначенное время, даже если приложение закрыто; распорядок дня
/// повторяется ежедневно. Windows: тосты показываются, пока приложение
/// запущено. Почтовые оповещения отправляет сервер (Edge Function notify).
class NotificationService {
  NotificationService(this._state) {
    _state.addListener(_onStateChanged);
  }

  final AppState _state;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Timer? _debounce;
  bool _rescheduling = false;
  bool _reschedulePending = false;

  static const _deadlineChannel = AndroidNotificationChannel(
    'deadlines',
    'Дедлайны',
    description: 'Напоминания о дедлайнах карточек',
    importance: Importance.high,
  );
  static const _scheduleChannel = AndroidNotificationChannel(
    'schedule',
    'Распорядок дня',
    description: 'Напоминания о начале карточек в распорядке дня',
    importance: Importance.high,
  );

  Future<void> init() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isWindows)) return;
    tzdata.initializeTimeZones();
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          windows: WindowsInitializationSettings(
            appName: 'My Track Evo',
            appUserModelId: 'ru.deryabov.my_track_evo',
            guid: 'b5e47f6a-3c21-4d8e-9f07-2a6c8d1e4f35',
            groupName: 'my_track_evo',
          ),
        ),
        onDidReceiveNotificationResponse: _onNotificationResponse,
        onDidReceiveBackgroundNotificationResponse:
            notificationBackgroundHandler,
      );
      if (Platform.isAndroid) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        await android?.requestNotificationsPermission();
        await android?.requestExactAlarmsPermission();
        await android?.createNotificationChannel(_deadlineChannel);
        await android?.createNotificationChannel(_scheduleChannel);
      }
      _ready = true;
      await reschedule();
    } catch (e) {
      // Без уведомлений приложение продолжает работать — не блокируем запуск.
      debugPrint('NotificationService.init: $e');
    }
  }

  void _onStateChanged() {
    if (!_ready) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), reschedule);
  }

  /// Нажатие кнопки «Старт» в уведомлении распорядка дня, пока приложение
  /// открыто: переводим карточку в «В процессе» через общее состояние
  /// (local-first, синхронизация уйдёт в базу фоном).
  void _onNotificationResponse(NotificationResponse response) {
    if (response.actionId != 'start') return;
    final id = response.payload;
    if (id == null || id.isEmpty) return;
    for (final c in _state.cards) {
      if (c.id == id) {
        if (c.status != CardStatus.doing) {
          unawaited(_state.moveCard(c, CardStatus.doing));
        }
        break;
      }
    }
  }

  /// Перепланирует все уведомления по текущим карточкам и настройкам.
  Future<void> reschedule() async {
    if (!_ready) return;
    // Перепланирование уже идёт — запоминаем, что после него нужно
    // перепланировать ещё раз по самому свежему состоянию.
    if (_rescheduling) {
      _reschedulePending = true;
      return;
    }
    _rescheduling = true;
    try {
      await _plugin.cancelAll();
      final settings = _state.notificationSettings;
      final now = DateTime.now();
      for (final card in _state.cards) {
        if (card.isArchived) continue;
        if (settings.deadlinePush &&
            card.deadline != null &&
            card.status != CardStatus.done) {
          final deadline = card.deadline!.toLocal();
          if (!deadline.isAfter(now)) continue;
          final remindAt = deadline
              .subtract(Duration(minutes: settings.deadlineRemindMinutes));
          final fire = remindAt.isAfter(now)
              ? remindAt
              : now.add(const Duration(seconds: 5));
          await _schedule(
            id: _notificationId(card.id, 'deadline'),
            title: 'Дедлайн: ${card.title.isEmpty ? 'Без названия' : card.title}',
            body: 'Дедлайн ${formatDate(deadline)}',
            fire: fire,
            channel: _deadlineChannel,
            daily: false,
          );
        }
        if (settings.schedulePush && card.inSchedule) {
          final startToday = DateTime(now.year, now.month, now.day)
              .add(Duration(minutes: card.scheduleStart!));
          var fire = startToday
              .subtract(Duration(minutes: settings.scheduleRemindMinutes));
          final daily = Platform.isAndroid;
          if (!daily && !fire.isAfter(now)) {
            fire = fire.add(const Duration(days: 1));
          }
          await _schedule(
            id: _notificationId(card.id, 'schedule'),
            title:
                'Распорядок: ${card.title.isEmpty ? 'Без названия' : card.title}',
            body: 'Начало в ${_hhmm(card.scheduleStart!)}'
                '${daily ? '' : ' (завтра)'}',
            fire: fire,
            channel: _scheduleChannel,
            daily: daily,
            payload: card.id,
            actions: Platform.isAndroid
                ? [
                    const AndroidNotificationAction(
                      'start',
                      'Старт',
                      cancelNotification: true,
                    ),
                  ]
                : null,
          );
        }
      }
    } catch (e) {
      debugPrint('NotificationService.reschedule: $e');
    } finally {
      _rescheduling = false;
      if (_reschedulePending) {
        _reschedulePending = false;
        unawaited(reschedule());
      }
    }
  }

  Future<void> _schedule({
    required int id,
    required String title,
    required String body,
    required DateTime fire,
    required AndroidNotificationChannel channel,
    required bool daily,
    String? payload,
    List<AndroidNotificationAction>? actions,
  }) async {
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.name,
        channelDescription: channel.description,
        importance: Importance.high,
        priority: Priority.high,
        actions: actions,
      ),
      windows: const WindowsNotificationDetails(),
    );
    // Планируем в UTC — не зависит от имени часового пояса устройства.
    final when = tz.TZDateTime.from(fire.toUtc(), tz.UTC);
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: daily ? DateTimeComponents.time : null,
        payload: payload,
      );
    } catch (_) {
      // Точные будильники могут быть запрещены — планируем неточно.
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: daily ? DateTimeComponents.time : null,
          payload: payload,
        );
      } catch (e) {
        debugPrint('NotificationService._schedule($id): $e');
      }
    }
  }

  /// Стабильный int32-идентификатор уведомления (FNV-1a),
  /// одинаковый между запусками приложения.
  static int _notificationId(String cardId, String kind) {
    var hash = 0x811c9dc5;
    for (final unit in '$cardId:$kind'.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }

  static String _hhmm(int minutes) {
    final h = (minutes ~/ 60) % 24;
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  void dispose() {
    _debounce?.cancel();
    _state.removeListener(_onStateChanged);
  }
}
