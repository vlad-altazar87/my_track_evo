import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/section.dart';
import '../models/task_card.dart';
import '../state/app_state.dart';
import 'board_screen.dart';
import 'card_editor_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _selectedSectionId;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    if (state.sections.isEmpty && !state.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) => state.load());
    }
  }

  Section? get _selected {
    final state = context.read<AppState>();
    if (state.sections.isEmpty) return null;
    return state.sections.firstWhere(
      (s) => s.id == _selectedSectionId,
      orElse: () => state.sections.first,
    );
  }

  Future<void> _createSection() async {
    final name = await _sectionNameDialog(title: 'Новый раздел');
    if (name == null || name.isEmpty || !mounted) return;
    final state = context.read<AppState>();
    try {
      await state.createSection(name);
      setState(() =>
          _selectedSectionId = state.sections.last.id);
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _renameSection(Section section) async {
    final name = await _sectionNameDialog(
        title: 'Переименовать раздел', initial: section.name);
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await context.read<AppState>().renameSection(section.id, name);
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _deleteSection(Section section) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить раздел «${section.name}»?'),
        content: const Text(
            'Все карточки раздела, включая архив, будут удалены безвозвратно.'),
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
    try {
      await context.read<AppState>().deleteSection(section.id);
      if (mounted) setState(() => _selectedSectionId = null);
    } catch (e) {
      _showError(e);
    }
  }

  Future<String?> _sectionNameDialog(
      {required String title, String initial = ''}) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Название раздела'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Сохранить')),
        ],
      ),
    );
  }

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Ошибка: $e')));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final selected = _selected;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(selected?.name ?? 'My Track Evo'),
        actions: [
          IconButton(
            tooltip: 'Поиск по всем разделам',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SearchScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Настройки',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.track_changes_rounded, color: scheme.primary),
                    const SizedBox(width: 8),
                    Text('Разделы',
                        style: Theme.of(context).textTheme.titleMedium),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: state.sections.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Разделов пока нет.\nСоздайте первый!',
                              textAlign: TextAlign.center),
                        ),
                      )
                    : ListView.builder(
                        itemCount: state.sections.length,
                        itemBuilder: (context, i) {
                          final section = state.sections[i];
                          return ListTile(
                            selected: section.id == selected?.id,
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(section.name,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () {
                              setState(() => _selectedSectionId = section.id);
                              Navigator.pop(context);
                            },
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) {
                                Navigator.pop(context); // закрыть drawer
                                if (action == 'rename') {
                                  _renameSection(section);
                                } else if (action == 'delete') {
                                  _deleteSection(section);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                    value: 'rename',
                                    child: Text('Переименовать')),
                                PopupMenuItem(
                                    value: 'delete', child: Text('Удалить')),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: _createSection,
                  icon: const Icon(Icons.add),
                  label: const Text('Новый раздел'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: state.loading && state.sections.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : state.error != null && state.sections.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Не удалось загрузить данные:\n${state.error}',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(
                          onPressed: state.load,
                          child: const Text('Повторить')),
                    ],
                  ),
                )
              : selected == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.dashboard_customize_outlined,
                              size: 56, color: scheme.primary),
                          const SizedBox(height: 12),
                          const Text('Создайте первый раздел'),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _createSection,
                            icon: const Icon(Icons.add),
                            label: const Text('Новый раздел'),
                          ),
                        ],
                      ),
                    )
                  : BoardScreen(section: selected),
      floatingActionButton: selected == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => CardEditorDialog.show(context,
                  sectionId: selected.id,
                  initialStatus: MediaQuery.of(context).size.width < 860
                      ? state.mobileColumn
                      : CardStatus.todo),
              icon: const Icon(Icons.add),
              label: const Text('Карточка'),
            ),
    );
  }
}
