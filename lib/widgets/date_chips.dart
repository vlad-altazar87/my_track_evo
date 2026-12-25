import 'package:material_ui/material_ui.dart';

import '../models/task_card.dart';

String formatDate(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}.${two(l.month)}.${l.year} ${two(l.hour)}:${two(l.minute)}';
}

/// Отметки карточки: «Создана», «Начата», «Сделана», «В архиве».
class DateChips extends StatelessWidget {
  const DateChips({super.key, required this.card, this.compact = false});

  final TaskCard card;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chips = <Widget>[
      _chip(context, 'Создана ${formatDate(card.createdAt)}',
          scheme.surfaceContainerHighest),
      if (card.startedAt != null)
        _chip(context, 'Начата ${formatDate(card.startedAt!)}',
            scheme.secondaryContainer),
      if (card.doneAt != null)
        _chip(context, 'Сделана ${formatDate(card.doneAt!)}',
            scheme.primaryContainer),
      if (card.archivedAt != null)
        _chip(context, 'В архиве ${formatDate(card.archivedAt!)}',
            scheme.tertiaryContainer),
    ];
    Widget? deadlineChip;
    final deadline = card.deadline;
    if (deadline != null) {
      final overdue = deadline.isBefore(DateTime.now()) &&
          card.status != CardStatus.done;
      deadlineChip = _chip(
        context,
        'Дедлайн ${formatDate(deadline)}',
        overdue ? scheme.errorContainer : scheme.secondaryContainer,
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: compact
          ? [chips.first, if (deadlineChip != null) deadlineChip]
          : [...chips, if (deadlineChip != null) deadlineChip],
    );
  }

  Widget _chip(BuildContext context, String text, Color background) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}
