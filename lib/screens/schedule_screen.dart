import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/task_card.dart';
import '../state/app_state.dart';
import '../theme/app_themes.dart';
import 'card_editor_screen.dart';

/// Распорядок дня: столбец на весь экран, слева временная шкала
/// 00:00–24:00 с шагом 30 минут. Карточки перетаскиваются по шкале
/// и растягиваются за нижний край. В распорядок карточка попадает
/// кнопкой «В распорядок дня» в редакторе карточки.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  static const _slotHeight = 44.0;
  static const _slots = 48;
  static const _gutter = 62.0;

  /// Предпросмотр во время перетаскивания/растягивания.
  String? _dragCardId;
  bool _resizing = false;
  double _dragDy = 0;
  int _origStart = 0;
  int _origEnd = 0;

  int get _previewStart {
    if (_resizing) return _origStart;
    final duration = _origEnd - _origStart;
    return _snap(_origStart + _dragDy / _slotHeight * 30)
        .clamp(0, 1440 - duration);
  }

  int get _previewEnd {
    if (_resizing) {
      return _snap(_origEnd + _dragDy / _slotHeight * 30)
          .clamp(_origStart + 30, 1440);
    }
    return _previewStart + (_origEnd - _origStart);
  }

  static int _snap(double minutes) => (minutes / 30).round() * 30;

  void _dragStart(TaskCard card, {required bool resizing}) {
    setState(() {
      _dragCardId = card.id;
      _resizing = resizing;
      _dragDy = 0;
      _origStart = card.scheduleStart!;
      _origEnd = card.scheduleEnd!;
    });
  }

  void _dragUpdate(DragUpdateDetails details) {
    setState(() => _dragDy += details.delta.dy);
  }

  Future<void> _dragEnd() async {
    final id = _dragCardId;
    if (id == null) return;
    final state = context.read<AppState>();
    final card = state.cards.where((c) => c.id == id).firstOrNull;
    final start = _previewStart;
    final end = _previewEnd;
    setState(() => _dragCardId = null);
    if (card == null ||
        (card.scheduleStart == start && card.scheduleEnd == end)) {
      return;
    }
    try {
      await state.setCardSchedule(card, start, end);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка: $e')));
      }
    }
  }

  static String _hhmm(int minutes) {
    final h = (minutes ~/ 60) % 24;
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  /// Создание карточки прямо из распорядка дня: в редакторе можно выбрать
  /// раздел, карточка сразу попадает на свободный слот шкалы.
  Future<void> _createCard() async {
    final state = context.read<AppState>();
    if (state.sections.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала создайте раздел')),
      );
      return;
    }
    await CardEditorDialog.show(
      context,
      sectionId: state.sections.first.id,
      allowSectionChoice: true,
      startInSchedule: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final cards = state.scheduledCards;
    final totalHeight = _slots * _slotHeight;
    final now = TimeOfDay.now();
    final nowMinutes = now.hour * 60 + now.minute;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Распорядок дня'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                '${cards.length} карточек',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createCard,
        icon: const Icon(Icons.add),
        label: const Text('Карточка'),
      ),
      body: cards.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Распорядок пуст.\nОткройте карточку и нажмите '
                  '«В распорядок дня» — она появится на временной шкале.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : SingleChildScrollView(
              child: SizedBox(
                height: totalHeight + 24,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: _gutter,
                      height: totalHeight,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (var i = 0; i <= _slots; i++)
                            Positioned(
                              top: i * _slotHeight - 8,
                              right: 8,
                              child: Text(
                                _hhmm(i * 30),
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: i % 2 == 0
                                          ? scheme.onSurface
                                          : scheme.onSurfaceVariant,
                                      fontWeight: i % 2 == 0
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SizedBox(
                        height: totalHeight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            for (var i = 0; i <= _slots; i++)
                              Positioned(
                                top: i * _slotHeight,
                                left: 0,
                                right: 0,
                                child: Container(
                                  height: 1,
                                  color: i % 2 == 0
                                      ? scheme.outlineVariant
                                      : scheme.outlineVariant
                                          .withValues(alpha: 0.4),
                                ),
                              ),
                            // Линия текущего времени.
                            Positioned(
                              top: nowMinutes / 30 * _slotHeight,
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: scheme.error,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                          height: 1.5, color: scheme.error),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            for (var i = 0; i < cards.length; i++)
                              _buildCard(context, cards[i]),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildCard(BuildContext context, TaskCard card) {
    final scheme = Theme.of(context).colorScheme;
    final dragging = _dragCardId == card.id;
    final start = dragging ? _previewStart : card.scheduleStart!;
    final end = dragging ? _previewEnd : card.scheduleEnd!;
    final top = start / 30 * _slotHeight;
    final height = (end - start) / 30 * _slotHeight;
    final isDone = card.status == CardStatus.done;

    return Positioned(
      top: top + 1,
      left: 4,
      right: 4,
      height: height - 2,
      child: Material(
        elevation: dragging ? 8 : 2,
        borderRadius: BorderRadius.circular(12),
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => CardEditorDialog.show(context,
              card: card, sectionId: card.sectionId),
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                    color: AppCardColors.of(card.color), width: 5),
                top: BorderSide(color: scheme.outlineVariant),
                right: BorderSide(color: scheme.outlineVariant),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: (_) =>
                        _dragStart(card, resizing: false),
                    onVerticalDragUpdate: _dragUpdate,
                    onVerticalDragEnd: (_) => _dragEnd(),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          card.title.isEmpty ? 'Без названия' : card.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(
                                decoration: isDone
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: isDone
                                    ? scheme.onSurfaceVariant
                                    : null,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Растягивание карточки за нижний край.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) =>
                      _dragStart(card, resizing: true),
                  onVerticalDragUpdate: _dragUpdate,
                  onVerticalDragEnd: (_) => _dragEnd(),
                  child: Container(
                    height: 14,
                    color: scheme.surfaceContainerHighest,
                    child: Icon(Icons.drag_handle,
                        size: 12, color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
