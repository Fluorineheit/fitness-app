import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../workout/domain/set_rules.dart';
import '../providers.dart';

/// The gym's weight step per kind of equipment: what the + / − buttons move
/// and what progression adds. An exercise's own step (form guide) wins.
class WeightStepsSection extends ConsumerWidget {
  const WeightStepsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final steps = ref.watch(loadStepsProvider).value ?? const LoadSteps();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Text(
            'Weight steps',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'How much the + / − buttons move and what progression adds, '
            'to match the plates and dumbbells at your gym. An exercise can '
            'have its own step on its form guide.',
            style: TextStyle(color: muted),
          ),
        ),
        Card(
          child: Column(
            children: [
              for (final (i, group) in EquipmentGroup.values.indexed) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  minTileHeight: AppTheme.tapTarget + 8,
                  title: Text(group.label),
                  subtitle: Text(group.description),
                  trailing: Text(
                    '${SetFormat.weight(steps.of(group))} kg',
                    style: AppTheme.numbers.copyWith(
                      fontSize: 18,
                      color: steps.custom.containsKey(group)
                          ? AppColors.accent
                          : null,
                    ),
                  ),
                  onTap: () => _pick(context, ref, steps, group),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    LoadSteps steps,
    EquipmentGroup group,
  ) async {
    final current = steps.of(group);
    final picked = await showDialog<double>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text('${group.label} step'),
        children: [
          for (final kg in LoadStep.choices)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialog).pop(kg),
              child: Text(
                '${SetFormat.weight(kg)} kg'
                '${kg == group.defaultStep ? ' (default)' : ''}',
                style: TextStyle(
                  fontWeight: kg == current ? FontWeight.w700 : null,
                  color: kg == current ? AppColors.accent : null,
                ),
              ),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await ref.read(loadStepStoreProvider).save(steps.withStep(group, picked));
  }
}
