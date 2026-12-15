import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/choice_row.dart';
import '../../workout/data/workout_repository.dart';
import '../../workout/providers.dart';
import '../../workout/ui/set_widgets.dart';
import '../domain/readiness.dart';
import '../providers.dart';

/// The readiness check-in on a workout. Before the first set it offers to
/// check in or skip; once filled it is one line, tap to change.
class CheckInCard extends ConsumerWidget {
  const CheckInCard({super.key, required this.workout, required this.doneSets});

  final Workout workout;
  final int doneSets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readiness = workout.readiness;
    if (!readiness.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          child: ReadinessLine(
            readiness: readiness,
            onTap: () => editReadiness(context, ref, workout),
          ),
        ),
      );
    }
    final skipped = ref.watch(skippedCheckInsProvider).contains(workout.id);
    if (doneSets > 0 || skipped) return const SizedBox.shrink();

    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'How are you today?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Sleep and energy, to see later how they affect your lifts.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, AppTheme.tapTarget),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppTheme.radius),
                        ),
                      ),
                      onPressed: () => ref
                          .read(skippedCheckInsProvider.notifier)
                          .skip(workout.id),
                      child: const Text('Skip'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => editReadiness(context, ref, workout),
                      child: const Text('Check in'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Slept 7.5 h · sleep 4/5 · energy 3/5", tap to change.
class ReadinessLine extends StatelessWidget {
  const ReadinessLine({super.key, required this.readiness, this.onTap});

  final Readiness readiness;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 48,
    leading: const Icon(Icons.bedtime_outlined, size: 20),
    title: Text(
      readiness.summary,
      style: Theme.of(context).textTheme.bodyMedium,
    ),
    onTap: onTap,
  );
}

/// Opens the check-in for [workout], starting from its own answers or the
/// last check-in's sleep, and saves the result.
Future<void> editReadiness(
  BuildContext context,
  WidgetRef ref,
  Workout workout,
) async {
  final repo = ref.read(workoutRepositoryProvider);
  final current = workout.readiness;
  var initial = current;
  if (current.isEmpty) {
    final last = await repo.lastReadiness(except: workout.id);
    initial = Readiness(sleepHours: last?.sleepHours ?? Readiness.defaultSleep);
  }
  if (!context.mounted) return;
  final result = await showModalBottomSheet<Readiness>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) =>
        _ReadinessSheet(initial: initial, canRemove: !current.isEmpty),
  );
  if (result != null) await repo.setReadiness(workout.id, result);
}

class _ReadinessSheet extends StatefulWidget {
  const _ReadinessSheet({required this.initial, required this.canRemove});

  final Readiness initial;
  final bool canRemove;

  @override
  State<_ReadinessSheet> createState() => _ReadinessSheetState();
}

class _ReadinessSheetState extends State<_ReadinessSheet> {
  late Readiness _r = widget.initial;

  void _set(Readiness r) => setState(() => _r = r);

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final title = Theme.of(context).textTheme.titleSmall;
    Widget scale(
      String label,
      String low,
      String high,
      int? value,
      ValueChanged<int?> onChanged,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: title),
        const SizedBox(height: 6),
        ChoiceRow(
          labels: [for (var n = 1; n <= Readiness.scale; n++) '$n'],
          selected: value == null ? null : value - 1,
          // Tapping the chosen one clears it.
          onSelected: (i) => onChanged(value == i + 1 ? null : i + 1),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(low, style: TextStyle(fontSize: 12, color: muted)),
            Text(high, style: TextStyle(fontSize: 12, color: muted)),
          ],
        ),
      ],
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'How are you today?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          ValueStepper(
            value: _hoursText(_r.sleepHours ?? Readiness.defaultSleep),
            unit: 'hours of sleep',
            onMinus: () => _set(_r.stepSleep(-Readiness.sleepStep)),
            onPlus: () => _set(_r.stepSleep(Readiness.sleepStep)),
            onEdit: () {},
          ),
          const SizedBox(height: 16),
          scale(
            'Sleep quality (optional)',
            'Poor',
            'Great',
            _r.sleepQuality,
            (v) => _set(_r.copyWith(sleepQuality: () => v)),
          ),
          const SizedBox(height: 16),
          scale(
            'Energy',
            'Low',
            'High',
            _r.energy,
            (v) => _set(_r.copyWith(energy: () => v)),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(
              _r.sleepHours == null
                  ? _r.copyWith(sleepHours: Readiness.defaultSleep)
                  : _r,
            ),
            child: const Text('Save'),
          ),
          if (widget.canRemove)
            TextButton(
              onPressed: () => Navigator.of(context).pop(const Readiness()),
              child: const Text('Remove check-in'),
            ),
        ],
      ),
    );
  }

  static String _hoursText(double h) =>
      h == h.roundToDouble() ? h.toInt().toString() : h.toStringAsFixed(1);
}
