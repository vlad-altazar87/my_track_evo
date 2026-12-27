import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/task_card.dart';
import '../state/app_state.dart';
import '../widgets/color_picker.dart';
import '../widgets/date_chips.dart';

/// Окно карточки: просмотр, создание и изменение.
/// Открывается одним кликом по карточке.
class CardEditorDialog extends StatefulWidget {
  const CardEditorDialog({
    super.key,
    this.card,
    required this.sectionId,
    this.initialStatus = CardStatus.todo,
    this.allowSectionChoice = false,
    this.startInSchedule = false,
  });

  /// null — создание новой карточки.
  final TaskCard? card;
  final String sectionId;
  final CardStatus initialStatus;

  /// Показывать выбор раздела при создании (из распорядка дня).
  final bool allowSectionChoice;

  /// Новая карточка сразу попадает в распорядок дня.
  final bool startInSchedule;

  static Future<void> show(
    BuildContext context, {
    TaskCard? card,
    required String sectionId,
    CardStatus initialStatus = CardStatus.todo,
    bool allowSectionChoice = false,
    bool startInSchedule = false,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => CardEditorDialog(
        card: card,
        sectionId: sectionId,
        initialStatus: initialStatus,
        allowSectionChoice: allowSectionChoice,
        startInSchedule: startInSchedule,
      ),
    );
  }

  @override
  State<CardEditorDialog> createState() => _CardEditorDialogState();
}

class _CardEditorDialogState extends State<CardEditorDialog> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late CardStatus _status;
  late String _color;
  bool _busy = false;
  late bool _inSchedule = widget.card?.inSchedule ?? widget.startInSchedule;
  late String _sectionId = widget.sectionId;
  DateTime? _deadline;

  bool get _isCreate => widget.card == null;

  @override
  void initState() {
    super.initState();
    final card = widget.card;
    _title = TextEditingController(text: card?.title ?? '');
    _description = TextEditingController(text: card?.description ?? '');
    _status = card?.status ?? widget.initialStatus;
    _color = card?.color ?? 'grey';
    _deadline = card?.deadline;
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  /// Старт по умолчанию для распорядка дня: ближайший свободный слот
  /// (текущее время + 30 минут, округлённое вверх до сетки 30 минут),
  /// без пересечения с уже занятыми карточками; длительность — 30 минут.
  (int, int) _defaultSchedule() =>
      context.read<AppState>().freeScheduleSlot();

  /// Выбор даты и времени дедлайна.
  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final initial = _deadline?.toLocal() ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
      helpText: 'Дата дедлайна',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialEntryMode: TimePickerEntryMode.input,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: 'Время дедлайна',
    );
    if (time == null || !mounted) return;
    setState(() {
      _deadline = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка: $e')),
        );
      }
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите название карточки')),
      );
      return;
    }
    final state = context.read<AppState>();
    final (defStart, defEnd) = _defaultSchedule();
    await _run(() async {
      if (_isCreate) {
        await state.createCard(
          sectionId: _sectionId,
          title: title,
          description: _description.text.trim(),
          status: _status,
          color: _color,
          scheduleStart: _inSchedule ? defStart : null,
          scheduleEnd: _inSchedule ? defEnd : null,
          deadline: _deadline,
        );
      } else {
        var card = widget.card!.copyWith(
          title: title,
          description: _description.text.trim(),
          color: _color,
          scheduleStart: _inSchedule
              ? (widget.card!.scheduleStart ?? defStart)
              : null,
          scheduleEnd: _inSchedule
              ? (widget.card!.scheduleEnd ?? defEnd)
              : null,
          clearScheduleStart: !_inSchedule,
          clearScheduleEnd: !_inSchedule,
          deadline: _deadline,
          clearDeadline: _deadline == null,
        );
        if (card.status != _status) {
          card = card.copyWith(
            status: _status,
            startedAt:
                _status == CardStatus.doing ? DateTime.now().toUtc() : null,
            clearStartedAt: _status != CardStatus.doing,
            doneAt: _status == CardStatus.done ? DateTime.now().toUtc() : null,
            clearDoneAt: _status != CardStatus.done,
          );
        }
        await state.saveCard(card);
      }
    });
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить карточку?'),
        content: const Text('Карточка будет удалена безвозвратно.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final state = context.read<AppState>();
    await _run(() => state.deleteCard(widget.card!));
  }

  Future<void> _archive() async {
    final state = context.read<AppState>();
    final card = widget.card!;
    await _run(() =>
        card.isArchived ? state.restoreCard(card) : state.archiveCard(card));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final card = widget.card;
    final isWide = MediaQuery.of(context).size.width >= 640;

    final deleteButton = TextButton.icon(
      onPressed: _busy ? null : _delete,
      style: TextButton.styleFrom(foregroundColor: scheme.error),
      icon: const Icon(Icons.delete_outline, size: 18),
      label: const Text('Удалить'),
    );
    final archiveButton = card == null
        ? null
        : OutlinedButton.icon(
            onPressed: _busy ? null : _archive,
            icon: Icon(
                card.isArchived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
                size: 18),
            label: Text(card.isArchived ? 'Из архива' : 'Архив'),
          );
    final saveButton = FilledButton(
      onPressed: _busy ? null : _save,
      child: _busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2))
          : Text(_isCreate ? 'Создать' : 'Изменить'),
    );

    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _isCreate ? 'Новая карточка' : 'Карточка',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            autofocus: _isCreate,
            decoration: const InputDecoration(labelText: 'Название'),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: const InputDecoration(labelText: 'Описание'),
            maxLines: 4,
            minLines: 2,
          ),
          if (widget.allowSectionChoice && _isCreate) ...[
            const SizedBox(height: 16),
            Text('Раздел', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _sectionId,
              decoration: const InputDecoration(labelText: 'Раздел карточки'),
              items: context
                  .read<AppState>()
                  .sections
                  .map((s) => DropdownMenuItem(
                      value: s.id, child: Text(s.name)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _sectionId = v);
              },
            ),
          ],
          const SizedBox(height: 16),
          Text('Цвет карточки',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          CardColorPicker(
            selected: _color,
            onSelected: (c) => setState(() => _color = c),
          ),
          const SizedBox(height: 16),
          Text('Столбец', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<CardStatus>(
              segments: CardStatus.values
                  .map((s) => ButtonSegment(value: s, label: Text(s.title)))
                  .toList(),
              selected: {_status},
              onSelectionChanged: (s) => setState(() => _status = s.first),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => setState(() => _inSchedule = !_inSchedule),
                icon: Icon(
                    _inSchedule
                        ? Icons.event_busy_outlined
                        : Icons.schedule,
                    size: 18),
                label: Text(_inSchedule
                    ? 'Убрать из распорядка дня'
                    : 'В распорядок дня'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickDeadline,
                icon: const Icon(Icons.alarm, size: 18),
                label: Text(_deadline == null
                    ? 'Дедлайн'
                    : 'Дедлайн: ${formatDate(_deadline!)}'),
              ),
              if (_deadline != null)
                IconButton(
                  tooltip: 'Убрать дедлайн',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _deadline = null),
                ),
            ],
          ),
          if (card != null) ...[
            const SizedBox(height: 16),
            DateChips(card: card),
          ],
          const SizedBox(height: 24),
          if (isWide)
            Row(
              children: [
                if (!_isCreate) ...[
                  deleteButton,
                  const SizedBox(width: 4),
                  archiveButton!,
                ],
                const Spacer(),
                saveButton,
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_isCreate) ...[
                  Row(
                    children: [
                      deleteButton,
                      const SizedBox(width: 4),
                      archiveButton!,
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                saveButton,
              ],
            ),
        ],
      ),
    );

    return Dialog(
      insetPadding:
          isWide ? const EdgeInsets.all(32) : const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: MediaQuery.of(context).size.height * 0.92,
        ),
        child: content,
      ),
    );
  }
}
