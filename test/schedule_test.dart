import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_track_evo/models/notification_settings.dart';
import 'package:my_track_evo/models/section.dart';
import 'package:my_track_evo/models/task_card.dart';
import 'package:my_track_evo/screens/schedule_screen.dart';
import 'package:my_track_evo/services/data_service.dart';
import 'package:my_track_evo/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final section = Section(
    id: 's1',
    userId: 'u1',
    name: 'Раздел',
    position: 0,
    createdAt: DateTime.utc(2026, 12, 27),
  );

  TaskCard card(String id, CardStatus status, String title,
          {int? start, int? end}) =>
      TaskCard(
        id: id,
        sectionId: 's1',
        userId: 'u1',
        title: title,
        description: '',
        status: status,
        color: 'grey',
        createdAt: DateTime.utc(2026, 12, 27, 10),
        startedAt: null,
        doneAt: null,
        archivedAt: null,
        position: 0,
        scheduleStart: start,
        scheduleEnd: end,
      );

  late AppState state;

  setUp(() {
    final client = SupabaseClient('https://example.supabase.co', 'test-key');
    state = AppState(DataService(client));
    state.sections = [section];
  });

  tearDown(() => state.dispose());

  group('freeScheduleSlot', () {
    test('пустой распорядок — слот на предпочтительном времени', () {
      expect(state.freeScheduleSlot(preferredStart: 540), (540, 570));
    });

    test('занятый слот — сдвигается к следующему свободному', () {
      state.cards = [card('c1', CardStatus.todo, 'A', start: 540, end: 600)];
      expect(state.freeScheduleSlot(preferredStart: 540), (600, 630));
    });

    test('несколько занятых подряд — пропускает все', () {
      state.cards = [
        card('c1', CardStatus.todo, 'A', start: 540, end: 600),
        card('c2', CardStatus.todo, 'B', start: 600, end: 660),
      ];
      expect(state.freeScheduleSlot(preferredStart: 540), (660, 690));
    });

    test('до конца суток места нет — ищет с начала суток', () {
      state.cards = [card('c1', CardStatus.todo, 'A', start: 1410, end: 1440)];
      expect(state.freeScheduleSlot(preferredStart: 1410), (0, 30));
    });
  });

  group('ScheduleScreen', () {
    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const MaterialApp(home: ScheduleScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('показывает только названия, без времени и раздела',
        (tester) async {
      state.cards = [card('c1', CardStatus.todo, 'Утренняя задача', start: 540, end: 600)];
      await pump(tester);
      expect(find.text('Утренняя задача'), findsOneWidget);
      // Подпись времени/раздела внутри карточки убрана (диапазон «09:00–10:00»).
      expect(find.textContaining('–'), findsNothing);
      expect(find.textContaining('Раздел'), findsNothing);
    });

    testWidgets('карточка «Готово» зачёркнута', (tester) async {
      state.cards = [card('c1', CardStatus.done, 'Готовая', start: 540, end: 600)];
      await pump(tester);
      final text = tester.widget<Text>(find.text('Готовая'));
      expect(text.style?.decoration, TextDecoration.lineThrough);
    });
  });

  group('clearScheduleIfNewDay (согласованная между устройствами)', () {
    String dayStamp(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final today = dayStamp(DateTime.now());
    final yesterday =
        dayStamp(DateTime.now().subtract(const Duration(days: 1)));

    late _FakeDataService data;
    late AppState s;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      data = _FakeDataService();
      s = AppState(data);
      s.online = true;
      s.sections = [section];
    });

    tearDown(() => s.dispose());

    test('отметка в базе = сегодня — чужое расписание не стирается', () async {
      data.serverSettings = NotificationSettings(scheduleClearedDay: today);
      s.cards = [card('c1', CardStatus.todo, 'A', start: 540, end: 600)];
      await s.clearScheduleIfNewDay();
      expect(s.cards.single.inSchedule, isTrue);
      expect(data.upserted, isEmpty);
      expect(data.markedDays, isEmpty);
    });

    test('отметка в базе = вчера — расписание очищается, день отмечается',
        () async {
      data.serverSettings =
          NotificationSettings(scheduleClearedDay: yesterday);
      s.cards = [card('c1', CardStatus.todo, 'A', start: 540, end: 600)];
      await s.clearScheduleIfNewDay();
      expect(s.cards.single.inSchedule, isFalse);
      expect(data.upserted.single.scheduleStart, isNull);
      expect(data.markedDays, [today]);
    });

    test('без сети — расписание не стирается', () async {
      s.online = false;
      s.cards = [card('c1', CardStatus.todo, 'A', start: 540, end: 600)];
      await s.clearScheduleIfNewDay();
      expect(s.cards.single.inSchedule, isTrue);
      expect(data.upserted, isEmpty);
    });

    test('ошибка чтения настроек — расписание не стирается', () async {
      data.offline = true;
      s.cards = [card('c1', CardStatus.todo, 'A', start: 540, end: 600)];
      await s.clearScheduleIfNewDay();
      expect(s.cards.single.inSchedule, isTrue);
      expect(data.upserted, isEmpty);
    });

    test('постановка в распорядок отмечает день — очистка его не трогает',
        () async {
      s.cards = [card('c1', CardStatus.todo, 'A')];
      await s.setCardSchedule(s.cards.single, 540, 600);
      await Future<void>.delayed(Duration.zero);
      expect(data.markedDays, [today]);
      await s.clearScheduleIfNewDay();
      expect(s.cards.single.inSchedule, isTrue);
      expect(data.upserted.where((c) => c.scheduleStart == null), isEmpty);
    });
  });
}

/// Подмена DataService: сетевые вызовы заменяются записью в списки.
class _FakeDataService extends DataService {
  _FakeDataService()
      : super(SupabaseClient('https://example.supabase.co', 'test-key'));

  NotificationSettings? serverSettings;
  bool offline = false;
  final List<TaskCard> upserted = [];
  final List<String> markedDays = [];

  @override
  Future<NotificationSettings?> fetchNotificationSettings() async {
    if (offline) throw const SocketException('offline');
    return serverSettings;
  }

  @override
  Future<void> upsertCard(TaskCard card) async {
    if (offline) throw const SocketException('offline');
    upserted.add(card);
  }

  @override
  Future<void> markScheduleClearedDay(String day) async {
    if (offline) throw const SocketException('offline');
    markedDays.add(day);
  }
}
