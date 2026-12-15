import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';

/// A titled card on the Progress tab.
class ProgressSection extends StatelessWidget {
  const ProgressSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

/// The card's headline number.
class ProgressFigure extends StatelessWidget {
  const ProgressFigure(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppTheme.numbers.copyWith(fontSize: 32));
}

/// Muted explanation under a title or number.
class ProgressHint extends StatelessWidget {
  const ProgressHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(color: AppColors.textMuted));
}
