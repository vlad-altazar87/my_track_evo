import 'package:material_ui/material_ui.dart';

import '../theme/app_themes.dart';

/// Палитра из 10 базовых цветов карточки.
class CardColorPicker extends StatelessWidget {
  const CardColorPicker({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: AppCardColors.values.entries.map((entry) {
        final isSelected = entry.key == selected;
        return Tooltip(
          message: AppCardColors.names[entry.key] ?? entry.key,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => onSelected(entry.key),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: entry.value,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? Theme.of(context).colorScheme.onSurface
                      : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: isSelected
                  ? const Icon(Icons.check, size: 18, color: Colors.white)
                  : null,
            ),
          ),
        );
      }).toList(),
    );
  }
}
