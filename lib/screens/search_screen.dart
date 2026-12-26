import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/task_card.dart';
import '../state/app_state.dart';
import '../theme/app_themes.dart';

/// Поиск карточек по всем разделам, включая архивы.
/// Клик по результату переходит к карточке на доске или в архиве
/// (без автоматического открытия редактора).
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.onOpenCard});

  /// Переход к карточке: открывает её раздел (или архив раздела).
  final void Function(TaskCard card) onOpenCard;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<TaskCard>? _results;
  bool _searching = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(value));
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      setState(() => _results = null);
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await context.read<AppState>().search(q);
      if (mounted) setState(() => _results = results);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final results = _results;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Поиск по всем разделам и архивам…',
            border: InputBorder.none,
            filled: false,
          ),
          onChanged: _onChanged,
          onSubmitted: _search,
        ),
        actions: [
          if (_controller.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () {
                _controller.clear();
                setState(() => _results = null);
              },
            ),
        ],
      ),
      body: _searching
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Ошибка поиска: $_error'))
              : results == null
                  ? const Center(
                      child: Text('Введите запрос: название или описание'))
                  : results.isEmpty
                      ? const Center(child: Text('Ничего не найдено'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: results.length,
                          itemBuilder: (context, i) {
                            final card = results[i];
                            final sectionName = state.sections
                                .where((s) => s.id == card.sectionId)
                                .map((s) => s.name)
                                .firstOrNull;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: ColoredBox(
                                      color: AppCardColors.of(card.color),
                                    ),
                                  ),
                                ),
                                title: Text(
                                  card.title.isEmpty
                                      ? 'Без названия'
                                      : card.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${sectionName ?? 'Раздел'} · '
                                  '${card.isArchived ? 'В архиве' : card.status.stateLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.onOpenCard(card);
                                },
                              ),
                            );
                          },
                        ),
    );
  }
}
