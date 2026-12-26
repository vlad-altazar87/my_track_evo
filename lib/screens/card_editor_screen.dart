import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/task_card.dart';
import '../services/clipboard_service.dart';
import '../services/image_compress_service.dart';
import '../services/storage_service.dart';
import '../state/app_state.dart';
import '../widgets/card_image.dart';
import '../widgets/color_picker.dart';
import '../widgets/date_chips.dart';
import '../widgets/image_viewer.dart';

/// Окно карточки: просмотр, создание и изменение.
/// Открывается одним кликом по карточке.
class CardEditorDialog extends StatefulWidget {
  const CardEditorDialog({
    super.key,
    this.card,
    required this.sectionId,
    this.initialStatus = CardStatus.todo,
  });

  /// null — создание новой карточки.
  final TaskCard? card;
  final String sectionId;
  final CardStatus initialStatus;

  static Future<void> show(
    BuildContext context, {
    TaskCard? card,
    required String sectionId,
    CardStatus initialStatus = CardStatus.todo,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => CardEditorDialog(
        card: card,
        sectionId: sectionId,
        initialStatus: initialStatus,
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
  Uint8List? _newImage;
  String _newImageExt = 'png';
  bool _imageRemoved = false;
  bool _busy = false;
  late bool _inSchedule = widget.card?.inSchedule ?? false;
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

  bool get _hasImage =>
      _newImage != null ||
      (!_imageRemoved && widget.card?.imagePath != null);

  /// Старт по умолчанию для распорядка дня: текущее время + 30 минут,
  /// округлённое вверх до сетки 30 минут; длительность — 30 минут.
  (int, int) _defaultSchedule() {
    final now = DateTime.now();
    final minutes = now.hour * 60 + now.minute;
    final start = (((minutes + 30) / 30).ceil() * 30).clamp(0, 1410);
    return (start, start + 30);
  }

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

  Future<void> _pickFromFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png'],
    );
    if (files.isEmpty) return;
    final file = files.first;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    final ext = (file.extension ?? 'png').toLowerCase();
    await _setNewImage(bytes, ext);
  }

  /// Сжимает картинку сразу при выборе (сохранение и синхронизация уходят
  /// быстрее) и принимает только целые JPEG/PNG — битый файл не должен
  /// попасть в облако под чужим расширением.
  Future<void> _setNewImage(Uint8List bytes, String ext) async {
    setState(() => _busy = true);
    try {
      final compressed = await compressCardImage(bytes, extension: ext);
      if (!StorageService.isValidCardImageBytes(compressed.bytes)) {
        throw const FormatException('файл не является целой картинкой JPEG/PNG');
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _newImage = compressed.bytes;
        _newImageExt = compressed.extension;
        _imageRemoved = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось добавить картинку: $e')));
    }
  }

  /// Открывает картинку в полноэкранном просмотре (Windows и Android).
  Future<void> _openImageViewer() async {
    var bytes = _newImage;
    final path = widget.card?.imagePath;
    if (bytes == null && path != null && !_imageRemoved) {
      try {
        bytes = await context.read<StorageService>().downloadImage(path);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Не удалось загрузить картинку: $e')),
          );
        }
        return;
      }
    }
    if (bytes == null || !mounted) return;
    await ImageViewer.show(context, bytes: bytes, title: _title.text.trim());
  }

  Future<void> _pickFromClipboard() async {
    final bytes = await ClipboardService().readImage();
    if (!mounted) return;
    if (bytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('В буфере обмена нет картинки')),
      );
      return;
    }
    await _setNewImage(bytes, 'png');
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
          sectionId: widget.sectionId,
          title: title,
          description: _description.text.trim(),
          status: _status,
          color: _color,
          imageBytes: _newImage,
          imageExtension: _newImageExt,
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
        await state.saveCard(
          card,
          imageBytes: _newImage,
          imageExtension: _newImageExt,
          removeImage: _imageRemoved,
        );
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
          const SizedBox(height: 16),
          Text('Картинка (JPG или PNG)',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          if (_hasImage)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 180,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Картинка целиком; клик открывает большой просмотр.
                    _newImage != null
                        ? ColoredBox(
                            color: scheme.surfaceContainerHighest,
                            child:
                                Image.memory(_newImage!, fit: BoxFit.contain),
                          )
                        : CardImage(
                            card: card!,
                            fit: BoxFit.contain,
                            showTitle: false,
                          ),
                    Positioned.fill(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: _busy ? null : _openImageViewer,
                          child: const Align(
                            alignment: Alignment.topRight,
                            child: Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(Icons.zoom_in, size: 20),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickFromFile,
                icon: const Icon(Icons.folder_open, size: 18),
                label: const Text('Из проводника'),
              ),
              // Вставка из буфера обмена — только на Windows.
              if (Platform.isWindows)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickFromClipboard,
                  icon: const Icon(Icons.content_paste, size: 18),
                  label: const Text('Из буфера обмена'),
                ),
              if (_hasImage)
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _newImage = null;
                            _imageRemoved = true;
                          }),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Убрать картинку'),
                ),
            ],
          ),
          if (!_hasImage) ...[
            const SizedBox(height: 16),
            Text('Цвет карточки',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            CardColorPicker(
              selected: _color,
              onSelected: (c) => setState(() => _color = c),
            ),
          ],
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
