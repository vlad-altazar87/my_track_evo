import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_track_evo/models/section.dart';
import 'package:my_track_evo/models/task_card.dart';
import 'package:my_track_evo/screens/schedule_screen.dart';
import 'package:my_track_evo/services/data_service.dart';
import 'package:my_track_evo/state/app_state.dart';
import 'package:provider/provider.dart';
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
}
