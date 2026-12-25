import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/section.dart';
import '../models/task_card.dart';
import '../state/app_state.dart';
import '../theme/app_themes.dart';
import '../widgets/card_image.dart';
import '../widgets/date_chips.dart';
import 'archive_screen.dart';
import 'card_editor_screen.dart';

/// Доска раздела: три столбца и три вида отображения.
/// На узком экране показывается один столбец на всю ширину,
/// переключение между столбцами — кнопками с иконками.
class BoardScreen extends StatelessWidget {
  const BoardScreen({super.key, required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        void openArchive() => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ArchiveScreen(section: section),
              ),
            );
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SegmentedButton<BoardView>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: BoardView.list,
                            icon: const Icon(Icons.view_list_outlined, size: 18),
                            label: wide ? const Text('Только список') : null,
                          ),
                          ButtonSegment(
                            value: BoardView.extended,
                            icon: const Icon(Icons.view_kanban_outlined, size: 18),
                            label: wide ? const Text('Расширенный вид') : null,
                          ),
                          ButtonSegment(
                            value: BoardView.tiles,
                            icon: const Icon(Icons.grid_view_outlined, size: 18),
                            label: wide ? const Text('Плитка') : null,
                          ),
                        ],
                        selected: {state.view},
                        onSelectionChanged: (s) => state.setView(s.first),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (wide)
                    OutlinedButton.icon(
                      onPressed: openArchive,
                      icon: const Icon(Icons.archive_outlined, size: 18),
                      label: Text(
                          'Архив (${state.archivedOf(section.id).length})'),
                    )
                  else
                    IconButton(
                      tooltip: 'Архив',
                      icon: Badge.count(
                        count: state.archivedOf(section.id).length,
                        isLabelVisible:
                            state.archivedOf(section.id).isNotEmpty,
                        child: const Icon(Icons.archive_outlined),
                      ),
                      onPressed: openArchive,
                    ),
                ],
              ),
            ),
            if (!wide)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: _MobileColumnSwitcher(section: section),
              ),
            Expanded(
              child: wide
                  ? switch (state.view) {
                      BoardView.extended => _KanbanView(section: section),
                      BoardView.list => _StatusColumnsView(
                          section: section, bodyBuilder: _listBody),
                      BoardView.tiles => _StatusColumnsView(
                          section: section, bodyBuilder: _tilesBody),
                    }
                  : _SingleColumnView(section: section),
            ),
          ],
        );
      },
    );
  }
}

/// Переключатель столбцов на узком экране: иконка статуса и счётчик.
/// Кнопка также принимает перетаскиваемую карточку — смена столбца
/// без необходимости показывать все три столбца сразу.
class _MobileColumnSwitcher extends StatelessWidget {
  const _MobileColumnSwitcher({required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (final status in CardStatus.values) ...[
          Expanded(
            child: DragTarget<TaskCard>(
              onWillAcceptWithDetails: (details) =>
                  details.data.status != status,
              onAcceptWithDetails: (details) =>
                  context.read<AppState>().moveCard(details.data, status),
              builder: (context, candidate, rejected) {
                final highlight = candidate.isNotEmpty;
                final selected = state.mobileColumn == status;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.primaryContainer
                        : scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: highlight ? scheme.primary : Colors.transparent,
                      width: 1.5,
                    ),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () =>
                          context.read<AppState>().setMobileColumn(status),
                      child: Tooltip(
                        message: status.title,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _statusIcon(status),
                                size: 20,
                                color: selected
                                    ? scheme.onPrimaryContainer
                                    : scheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${state.cardsOf(section.id, status: status).length}',
                                style:
                                    Theme.of(context).textTheme.labelLarge,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (status != CardStatus.values.last) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

/// Один столбец выбранного статуса на всю ширину узкого экрана.
class _SingleColumnView extends StatelessWidget {
  const _SingleColumnView({required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final status = state.mobileColumn;
    final cards = state.cardsOf(section.id, status: status);
    final column = switch (state.view) {
      BoardView.extended =>
        _KanbanColumn(section: section, status: status, cards: cards),
      BoardView.list => _DropColumn(
          section: section,
          status: status,
          cards: cards,
          child: _listBody(context, status, cards),
        ),
      BoardView.tiles => _DropColumn(
          section: section,
          status: status,
          cards: cards,
          child: _tilesBody(context, status, cards),
        ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: column,
    );
  }
}

// ---------- Расширенный вид: канбан с перетаскиванием ----------

class _KanbanView extends StatelessWidget {
  const _KanbanView({required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final columns = [
      for (final status in CardStatus.values)
        Expanded(
          child: _KanbanColumn(
            section: section,
            status: status,
            cards: state.cardsOf(section.id, status: status),
          ),
        ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in columns) ...[
          c,
          if (c != columns.last) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

class _KanbanColumn extends StatelessWidget {
  const _KanbanColumn({
    required this.section,
    required this.status,
    required this.cards,
  });

  final Section section;
  final CardStatus status;
  final List<TaskCard> cards;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<TaskCard>(
      onWillAcceptWithDetails: (details) => details.data.status != status,
      onAcceptWithDetails: (details) =>
          context.read<AppState>().moveCard(details.data, status),
      builder: (context, candidate, rejected) {
        final highlight = candidate.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: highlight
                ? scheme.primaryContainer.withValues(alpha: 0.35)
                : scheme.surfaceContainerLow.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: highlight ? scheme.primary : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
                child: Row(
                  children: [
                    Icon(_statusIcon(status), size: 18, color: scheme.primary),
                    const SizedBox(width: 6),
                    Text(status.title,
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(width: 6),
                    Text('${cards.length}',
                        style: Theme.of(context).textTheme.labelMedium),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Создать карточку в «${status.title}»',
                      icon: const Icon(Icons.add, size: 20),
                      onPressed: () => CardEditorDialog.show(
                        context,
                        sectionId: section.id,
                        initialStatus: status,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: cards.isEmpty
                    ? Center(
                        child: Text(
                          highlight ? 'Отпустите здесь' : 'Пусто',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                    : _HighlightScroll(
                        cards: cards,
                        itemExtent: 150,
                        builder: (controller) => ListView.builder(
                          controller: controller,
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          itemCount: cards.length,
                          itemBuilder: (context, i) => _CardDropTarget(
                            target: cards[i],
                            status: status,
                            index: i,
                            child: _DraggableCard(
                              card: cards[i],
                              child: _SearchHighlight(
                                cardId: cards[i].id,
                                child: _BoardCard(card: cards[i]),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

}

IconData _statusIcon(CardStatus s) => switch (s) {
      CardStatus.todo => Icons.radio_button_unchecked,
      CardStatus.doing => Icons.autorenew,
      CardStatus.done => Icons.check_circle_outline,
    };

/// Обёртка перетаскивания: на десктопе — мышью сразу,
/// на сенсорных экранах — долгим нажатием.
class _DraggableCard extends StatelessWidget {
  const _DraggableCard({
    required this.card,
    required this.child,
    this.feedbackWidth = 260,
  });

  final TaskCard card;
  final Widget child;
  final double feedbackWidth;

  @override
  Widget build(BuildContext context) {
    final feedback = Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(width: feedbackWidth, child: child),
    );
    // На десктопе — перетаскивание мышью сразу, на сенсорных — долгим нажатием.
    final isDesktop = switch (Theme.of(context).platform) {
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS => true,
      _ => false,
    };
    if (isDesktop) {
      return Draggable<TaskCard>(
        data: card,
        feedback: feedback,
        childWhenDragging: Opacity(opacity: 0.35, child: child),
        child: child,
      );
    }
    return LongPressDraggable<TaskCard>(
      data: card,
      feedback: feedback,
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      child: child,
    );
  }
}

/// Приём карточки на конкретную позицию столбца: перестановка внутри
/// столбца и вставка между карточками при переносе из другого столбца.
class _CardDropTarget extends StatelessWidget {
  const _CardDropTarget({
    required this.target,
    required this.status,
    required this.index,
    required this.child,
  });

  final TaskCard target;
  final CardStatus status;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<TaskCard>(
      onWillAcceptWithDetails: (details) => details.data.id != target.id,
      onAcceptWithDetails: (details) =>
          context.read<AppState>().moveCardToIndex(details.data, status, index),
      builder: (context, candidate, rejected) => Container(
        foregroundDecoration: BoxDecoration(
          border: Border.all(
            color: candidate.isNotEmpty ? scheme.primary : Colors.transparent,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: child,
      ),
    );
  }
}

/// Карточка в расширенном виде: текст слева, картинка целиком справа.
class _BoardCard extends StatelessWidget {
  const _BoardCard({required this.card});

  final TaskCard card;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => CardEditorDialog.show(context,
            card: card, sectionId: card.sectionId),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 4,
              color: AppCardColors.of(card.color),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.title.isEmpty ? 'Без названия' : card.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (card.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            card.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                        const SizedBox(height: 8),
                        DateChips(card: card, compact: card.imagePath != null),
                      ],
                    ),
                  ),
                  if (card.imagePath != null) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 96,
                      height: 96,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CardImage(
                          card: card,
                          fit: BoxFit.contain,
                          showTitle: false,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- Общий каркас видов «Список» и «Плитка»: ----------
// ---------- три столбца с перетаскиванием карточек   ----------

class _StatusColumnsView extends StatelessWidget {
  const _StatusColumnsView({required this.section, required this.bodyBuilder});

  final Section section;
  final Widget Function(BuildContext, CardStatus, List<TaskCard>) bodyBuilder;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final columns = <Widget>[];
    for (final status in CardStatus.values) {
      final cards = state.cardsOf(section.id, status: status);
      columns.add(Expanded(
        child: _DropColumn(
          section: section,
          status: status,
          cards: cards,
          child: bodyBuilder(context, status, cards),
        ),
      ));
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in columns) ...[
          c,
          if (c != columns.last) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

/// Столбец статуса: заголовок, счётчик, кнопка «+» и приём карточек.
class _DropColumn extends StatelessWidget {
  const _DropColumn({
    required this.section,
    required this.status,
    required this.cards,
    required this.child,
  });

  final Section section;
  final CardStatus status;
  final List<TaskCard> cards;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<TaskCard>(
      onWillAcceptWithDetails: (details) => details.data.status != status,
      onAcceptWithDetails: (details) =>
          context.read<AppState>().moveCard(details.data, status),
      builder: (context, candidate, rejected) {
        final highlight = candidate.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: highlight
                ? scheme.primaryContainer.withValues(alpha: 0.35)
                : scheme.surfaceContainerLow.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: highlight ? scheme.primary : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
                child: Row(
                  children: [
                    Icon(_statusIcon(status), size: 16, color: scheme.primary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(status.title,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    const SizedBox(width: 6),
                    Text('${cards.length}',
                        style: Theme.of(context).textTheme.labelMedium),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Создать карточку в «${status.title}»',
                      icon: const Icon(Icons.add, size: 18),
                      onPressed: () => CardEditorDialog.show(
                        context,
                        sectionId: section.id,
                        initialStatus: status,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: cards.isEmpty
                    ? Center(
                        child: Text(
                          highlight ? 'Отпустите здесь' : 'Пусто',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                    : child,
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------- Только список ----------

/// Подпись состояния карточки для вида «Только список».
String _cardStateSubtitle(TaskCard card) => switch (card.status) {
      CardStatus.todo => 'Создана ${formatDate(card.createdAt)}',
      CardStatus.doing =>
        'В процессе · ${formatDate(card.startedAt ?? card.createdAt)}',
      CardStatus.done =>
        'Готово · ${formatDate(card.doneAt ?? card.createdAt)}',
    };

Widget _listBody(
    BuildContext context, CardStatus status, List<TaskCard> cards) {
  final scheme = Theme.of(context).colorScheme;
  return _HighlightScroll(
    cards: cards,
    itemExtent: 88,
    builder: (controller) => ListView.builder(
    controller: controller,
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    itemCount: cards.length,
    itemBuilder: (context, i) {
      final card = cards[i];
      return _CardDropTarget(
        target: card,
        status: status,
        index: i,
        child: _DraggableCard(
          card: card,
          child: _SearchHighlight(
            cardId: card.id,
            child: Card(
            margin: const EdgeInsets.only(bottom: 4),
            child: ListTile(
              leading: card.imagePath != null
                  ? SizedBox(
                      width: 40,
                      height: 40,
                      child: ClipOval(
                          child: CardImage(card: card, showTitle: false)),
                    )
                  : CircleAvatar(
                      radius: 10,
                      backgroundColor: AppCardColors.of(card.color),
                    ),
              title: Text(
                card.title.isEmpty ? 'Без названия' : card.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _cardStateSubtitle(card),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  if (card.deadline != null)
                    Text(
                      'Дедлайн ${formatDate(card.deadline!)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: card.deadline!.isBefore(DateTime.now()) &&
                                card.status != CardStatus.done
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              isThreeLine: true,
              onTap: () => CardEditorDialog.show(context,
                  card: card, sectionId: card.sectionId),
            ),
          ),
          ),
        ),
      );
    },
    ),
  );
}

// ---------- Плитка: квадратные карточки в сетке внутри столбца ----------

Widget _tilesBody(
    BuildContext context, CardStatus status, List<TaskCard> cards) {
  return _HighlightScroll(
    cards: cards,
    itemExtent: 80,
    builder: (controller) => GridView.builder(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 150,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1,
      ),
      itemCount: cards.length,
      itemBuilder: (context, i) {
        final card = cards[i];
        return _CardDropTarget(
          target: card,
          status: status,
          index: i,
          child: _DraggableCard(
            card: card,
            feedbackWidth: 150,
            child: _SearchHighlight(
              cardId: card.id,
              radius: 12,
              child: _TileCard(card: card),
            ),
          ),
        );
      },
    ),
  );
}

/// Квадратная плитка: либо картинка целиком без текста,
/// либо монотонный выбранный цвет с названием по центру тела плитки.
class _TileCard extends StatelessWidget {
  const _TileCard({required this.card});

  final TaskCard card;

  @override
  Widget build(BuildContext context) {
    final color = AppCardColors.of(card.color);
    final textColor = ThemeData.estimateBrightnessForColor(color) ==
            Brightness.dark
        ? Colors.white
        : Colors.black87;
    return AspectRatio(
      aspectRatio: 1,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => CardEditorDialog.show(context,
              card: card, sectionId: card.sectionId),
          child: card.imagePath != null
              ? CardImage(card: card, fit: BoxFit.contain, showTitle: false)
              : Container(
                  color: color,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    card.title.isEmpty ? 'Без названия' : card.title,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

// ---------- Подсветка карточки после перехода из поиска ----------

/// Прокручивает столбец к подсвеченной карточке (грубая оценка позиции,
/// точную доводку делает Scrollable.ensureVisible в _SearchHighlight).
class _HighlightScroll extends StatefulWidget {
  const _HighlightScroll({
    required this.cards,
    required this.itemExtent,
    required this.builder,
  });

  final List<TaskCard> cards;
  final double itemExtent;
  final Widget Function(ScrollController controller) builder;

  @override
  State<_HighlightScroll> createState() => _HighlightScrollState();
}

class _HighlightScrollState extends State<_HighlightScroll> {
  final _controller = ScrollController();
  String? _handled;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = context.select<AppState, String?>((s) => s.highlightedCardId);
    if (id != null && id != _handled) {
      final index = widget.cards.indexWhere((c) => c.id == id);
      if (index >= 0) {
        _handled = id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_controller.hasClients) return;
          final target = (index * widget.itemExtent)
              .clamp(0.0, _controller.position.maxScrollExtent);
          _controller.jumpTo(target);
        });
      }
    }
    return widget.builder(_controller);
  }
}

/// Рамка-подсветка найденной карточки: появляется при переходе из поиска
/// и гаснет, когда AppState снимает подсветку.
class _SearchHighlight extends StatefulWidget {
  const _SearchHighlight({
    required this.cardId,
    required this.child,
    this.radius = 14,
  });

  final String cardId;
  final Widget child;
  final double radius;

  @override
  State<_SearchHighlight> createState() => _SearchHighlightState();
}

class _SearchHighlightState extends State<_SearchHighlight> {
  bool _wasActive = false;

  @override
  Widget build(BuildContext context) {
    final active = context.select<AppState, bool>(
        (s) => s.highlightedCardId == widget.cardId);
    if (active && !_wasActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 250),
          alignment: 0.3,
        );
      });
    }
    _wasActive = active;
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: active
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : Colors.transparent,
        border: Border.all(
          color: active ? scheme.primary : Colors.transparent,
          width: 2,
        ),
        borderRadius: BorderRadius.circular(widget.radius),
      ),
      child: widget.child,
    );
  }
}
