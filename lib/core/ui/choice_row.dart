import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// A row of equal 56 dp buttons, one per label, with [selected] (an index)
/// filled. Used for small scales: reps in reserve, energy, sleep quality.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;
  final int? selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, label) in labels.indexed) ...[
        if (i > 0) const SizedBox(width: 6),
        Expanded(
          child: _Choice(
            label: label,
            selected: selected == i,
            onPressed: () => onSelected(i),
          ),
        ),
      ],
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, AppTheme.tapTarget)),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
      ),
    );
    final text = Text(label, style: AppTheme.numbers.copyWith(fontSize: 20));
    return selected
        ? FilledButton(onPressed: onPressed, style: style, child: text)
        : OutlinedButton(onPressed: onPressed, style: style, child: text);
  }
}
