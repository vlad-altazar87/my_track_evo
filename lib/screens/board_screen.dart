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
class BoardScreen extends StatelessWidget {
  const BoardScreen({super.key, required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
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
                    segments: const [
                      ButtonSegment(
                        value: BoardView.list,
                        icon: Icon(Icons.view_list_outlined, size: 18),
                        label: Text('Только список'),
                      ),
                      ButtonSegment(
                        value: BoardView.extended,
                        icon: Icon(Icons.view_kanban_outlined, size: 18),
                        label: Text('Расширенный вид'),
                      ),
                      ButtonSegment(
                        value: BoardView.tiles,
                        icon: Icon(Icons.grid_view_outlined, size: 18),
                        label: Text('Плитка'),
                      ),
                    ],
                    selected: {state.view},
                    onSelectionChanged: (s) => state.setView(s.first),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ArchiveScreen(section: section),
                  ),
                ),
                icon: const Icon(Icons.archive_outlined, size: 18),
                label: const Text('Архив'),
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (state.view) {
            BoardView.extended => _KanbanView(section: section),
            BoardView.list => _ListView(section: section),
            BoardView.tiles => _TilesView(section: section),
          },
        ),
      ],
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        final columns = CardStatus.values.map((status) {
          final cards = state.cardsOf(section.id, status: status);
          final column = _KanbanColumn(
            section: section,
            status: status,
            cards: cards,
          );
          return wide
              ? Expanded(child: column)
              : SizedBox(width: 300, child: column);
        }).toList();
        if (wide) {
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
        return ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final c in columns) ...[
              c,
              if (c != columns.last) const SizedBox(width: 8),
            ],
          ],
        );
      },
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
    final state = context.read<AppState>();
    return DragTarget<TaskCard>(
      onWillAcceptWithDetails: (details) => details.data.status != status,
      onAcceptWithDetails: (details) =>
          state.moveCard(details.data, status),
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
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        itemCount: cards.length,
                        itemBuilder: (context, i) =>
                            _DraggableCard(card: cards[i]),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  IconData _statusIcon(CardStatus s) => switch (s) {
        CardStatus.todo => Icons.radio_button_unchecked,
        CardStatus.doing => Icons.autorenew,
        CardStatus.done => Icons.check_circle_outline,
      };
}

class _DraggableCard extends StatelessWidget {
  const _DraggableCard({required this.card});

  final TaskCard card;

  @override
  Widget build(BuildContext context) {
    final child = _BoardCard(card: card);
    final feedback = Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(width: 260, child: _BoardCard(card: card)),
    );
    // На десктопе — перетаскивание мышью сразу, на сенсорных — долгим нажатием.
    final isDesktop = switch (Theme.of(context).platform) {
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS =>
        true,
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

/// Карточка в расширенном виде.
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
            if (card.imagePath != null)
              SizedBox(height: 110, child: CardImage(card: card)),
            Container(
              height: 4,
              color: AppCardColors.of(card.color),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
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
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 8),
                  DateChips(card: card, compact: card.imagePath != null),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- Только список ----------

class _ListView extends StatelessWidget {
  const _ListView({required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        for (final status in CardStatus.values) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: Row(
              children: [
                Text(status.title,
                    style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                IconButton(
                  tooltip: 'Создать карточку',
                  icon: const Icon(Icons.add, size: 20),
                  onPressed: () => CardEditorDialog.show(context,
                      sectionId: section.id, initialStatus: status),
                ),
              ],
            ),
          ),
          ...state.cardsOf(section.id, status: status).map(
                (card) => Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    leading: CircleAvatar(
                      radius: 12,
                      backgroundColor: AppCardColors.of(card.color),
                    ),
                    title: Text(
                      card.title.isEmpty ? 'Без названия' : card.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      'Создана ${formatDate(card.createdAt)}'
                      '${card.doneAt != null ? ' · Сделана ${formatDate(card.doneAt!)}' : ''}',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => CardEditorDialog.show(context,
                        card: card, sectionId: section.id),
                  ),
                ),
              ),
        ],
      ],
    );
  }
}

// ---------- Плитка ----------

class _TilesView extends StatelessWidget {
  const _TilesView({required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final cards = state.cardsOf(section.id);
    if (cards.isEmpty) {
      return const Center(child: Text('В разделе пока нет карточек'));
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.05,
      ),
      itemCount: cards.length,
      itemBuilder: (context, i) {
        final card = cards[i];
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => CardEditorDialog.show(context,
                card: card, sectionId: section.id),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CardImage(card: card),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.45),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Text(
                      card.title.isEmpty ? 'Без названия' : card.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
