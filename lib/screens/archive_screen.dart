import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/section.dart';
import '../state/app_state.dart';
import '../theme/app_themes.dart';
import '../widgets/date_chips.dart';
import 'card_editor_screen.dart';

/// Архив раздела: не отображается на доске, открывается кнопкой «Архив».
class ArchiveScreen extends StatelessWidget {
  const ArchiveScreen({super.key, required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final cards = state.archivedOf(section.id);
    return Scaffold(
      appBar: AppBar(title: Text('Архив · ${section.name}')),
      body: cards.isEmpty
          ? const Center(child: Text('Архив пуст'))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: cards.length,
              itemBuilder: (context, i) {
                final card = cards[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => CardEditorDialog.show(context,
                        card: card, sectionId: section.id),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 64,
                              height: 64,
                              child: ColoredBox(
                                color: AppCardColors.of(card.color),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  card.title.isEmpty
                                      ? 'Без названия'
                                      : card.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 6),
                                DateChips(card: card),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Вернуть из архива',
                            icon: const Icon(Icons.unarchive_outlined),
                            onPressed: () async {
                              try {
                                await state.restoreCard(card);
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Ошибка: $e')));
                                }
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
