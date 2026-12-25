import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_track_evo/models/section.dart';
import 'package:my_track_evo/models/task_card.dart';
import 'package:my_track_evo/screens/board_screen.dart';
import 'package:my_track_evo/services/data_service.dart';
import 'package:my_track_evo/services/storage_service.dart';
import 'package:my_track_evo/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final section = Section(
    id: 's1',
    userId: 'u1',
    name: 'Раздел',
    position: 0,
    createdAt: DateTime.utc(2026, 12, 24),
  );

  TaskCard card(String id, CardStatus status, String title) => TaskCard(
        id: id,
        sectionId: 's1',
        userId: 'u1',
        title: title,
        description: '',
        status: status,
        color: 'grey',
        imagePath: null,
        createdAt: DateTime.utc(2026, 12, 24, 10),
        startedAt: null,
        doneAt: null,
        archivedAt: null,
        position: 0,
      );

  late AppState state;

  setUp(() {
    // Клиент создаётся без сети: load() не вызывается, данные задаются напрямую.
    final client = SupabaseClient('https://example.supabase.co', 'test-key');
    state = AppState(DataService(client), StorageService(client));
    state.sections = [section];
    state.cards = [
      card('c1', CardStatus.todo, 'Задача сделать'),
      card('c2', CardStatus.doing, 'Задача в процессе'),
      card('c3', CardStatus.done, 'Задача готово'),
    ];
  });

  tearDown(() => state.dispose());

  Future<void> pumpBoard(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(body: BoardScreen(section: section)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('узкий экран: показан только один столбец', (tester) async {
    await pumpBoard(tester, const Size(400, 800));
    expect(find.text('Сделать'), findsOneWidget);
    expect(find.text('В процессе'), findsNothing);
    expect(find.text('Готово'), findsNothing);
    expect(find.text('Задача сделать'), findsOneWidget);
    expect(find.text('Задача в процессе'), findsNothing);
    expect(find.text('Задача готово'), findsNothing);
  });

  testWidgets('узкий экран: переключение столбца кнопкой с иконкой',
      (tester) async {
    await pumpBoard(tester, const Size(400, 800));
    await tester.tap(find.byTooltip('В процессе'));
    await tester.pumpAndSettle();
    expect(find.text('В процессе'), findsOneWidget);
    expect(find.text('Сделать'), findsNothing);
    expect(find.text('Задача в процессе'), findsOneWidget);
    expect(find.text('Задача сделать'), findsNothing);

    await tester.tap(find.byTooltip('Готово'));
    await tester.pumpAndSettle();
    expect(find.text('Готово'), findsOneWidget);
    expect(find.text('Задача готово'), findsOneWidget);
  });

  testWidgets('узкий экран: вид «Только список» тоже в один столбец',
      (tester) async {
    state.setView(BoardView.list);
    await pumpBoard(tester, const Size(400, 800));
    expect(find.text('Сделать'), findsOneWidget);
    expect(find.text('В процессе'), findsNothing);
    expect(find.text('Задача сделать'), findsOneWidget);
    expect(find.text('Задача в процессе'), findsNothing);
  });

  testWidgets('широкий экран: все три столбца', (tester) async {
    await pumpBoard(tester, const Size(1200, 800));
    expect(find.text('Сделать'), findsOneWidget);
    expect(find.text('В процессе'), findsOneWidget);
    expect(find.text('Готово'), findsOneWidget);
    expect(find.text('Задача сделать'), findsOneWidget);
    expect(find.text('Задача в процессе'), findsOneWidget);
    expect(find.text('Задача готово'), findsOneWidget);
  });

  testWidgets('кнопка архива показывает количество карточек', (tester) async {
    await pumpBoard(tester, const Size(1200, 800));
    expect(find.text('Архив (0)'), findsOneWidget);
  });

  testWidgets('вид «Плитка» показывает только названия карточек',
      (tester) async {
    state.setView(BoardView.tiles);
    await pumpBoard(tester, const Size(1200, 800));
    expect(find.text('Создана'), findsNothing);
    expect(find.text('Задача сделать'), findsOneWidget);
    expect(find.text('Задача в процессе'), findsOneWidget);
    expect(find.text('Задача готово'), findsOneWidget);
    // «В процессе» и «Готово» — только заголовки столбцов.
    expect(find.text('В процессе'), findsOneWidget);
    expect(find.text('Готово'), findsOneWidget);
  });

  testWidgets('вид «Только список» показывает состояние карточек',
      (tester) async {
    state.setView(BoardView.list);
    await pumpBoard(tester, const Size(1200, 800));
    expect(find.textContaining('Создана'), findsOneWidget);
    expect(find.textContaining('В процессе ·'), findsOneWidget);
    expect(find.textContaining('Готово ·'), findsOneWidget);
  });
}
