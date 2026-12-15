import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../analytics/domain/records.dart';
import '../../exercises/domain/exercise_classification.dart';
import '../data/workout_repository.dart';
import '../domain/set_rules.dart';
import '../providers.dart';

const _tabular = [FontFeature.tabularFigures()];

/// "W" for warm-ups, then 1, 2, 3… for working sets, in list order.
List<String> setLabels(List<WorkoutSet> sets) {
  var n = 0;
  return [for (final s in sets) s.kind == SetKind.warmup ? 'W' : '${++n}'];
}

/// "Tue 10 Dec".
String formatDay(DateTime local) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${days[local.weekday - 1]} ${local.day} ${months[local.month - 1]}';
}

/// "18:02" in 24-hour time.
String formatClock(DateTime local) =>
    '${local.hour.toString().padLeft(2, '0')}:'
    '${local.minute.toString().padLeft(2, '0')}';

/// "45 min" or "1 h 05 min".
String formatLength(Duration d) {
  final m = d.inMinutes % 60;
  return d.inHours == 0
      ? '${d.inMinutes} min'
      : '${d.inHours} h ${m.toString().padLeft(2, '0')} min';
}

/// A logged or planned set as one compact row. Tap to edit.
class SetRow extends StatelessWidget {
  const SetRow({
    super.key,
    required this.label,
    required this.type,
    required this.set,
    this.prs = const {},
    this.onTap,
  });

  final String label;
  final TrackingType type;
  final WorkoutSet set;

  /// Records this set beat; not empty shows the PR badge.
  final Set<PrKind> prs;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            SetBadge(label: label),
            const SizedBox(width: 12),
            Expanded(
              // Shrinks rather than wraps next to a badge and the rest time.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text.rich(
                  TextSpan(
                    text: SetFormat.one(type, set.values),
                    children: [
                      if (set.rir case final rir?)
                        TextSpan(
                          text:
                              ' · RIR ${rir >= RirPrompt.most ? '${RirPrompt.most}+' : rir}',
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 16,
                    fontFeatures: _tabular,
                    color: set.isDone ? null : muted,
                  ),
                ),
              ),
            ),
            if (prs.isNotEmpty) PrBadge(kinds: prs),
            if (set.restSeconds case final rest?)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Tooltip(
                  message: 'Rest after this set',
                  child: Text(
                    'rest ${SetFormat.duration(Duration(seconds: rest))}',
                    style: TextStyle(
                      fontSize: 12,
                      color: muted,
                      fontFeatures: _tabular,
                    ),
                  ),
                ),
              ),
            Icon(
              set.isDone ? Icons.check_circle : Icons.radio_button_unchecked,
              color: set.isDone ? AppColors.success : muted,
              size: 22,
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

/// A green "PR"; hold it to see which records were beaten.
class PrBadge extends StatelessWidget {
  const PrBadge({super.key, required this.kinds});

  final Set<PrKind> kinds;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Tooltip(
      message: 'PR: ${kinds.map((k) => k.label).join(', ')}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.success.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text(
          'PR',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.success,
          ),
        ),
      ),
    ),
  );
}

class SetBadge extends StatelessWidget {
  const SetBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final warmup = label == 'W';
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: warmup ? AppColors.surfaceHigh : AppColors.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontFeatures: _tabular,
          color: warmup ? AppColors.warning : AppColors.textPrimary,
        ),
      ),
    );
  }
}

/// Steppers for the values a set of [type] has. Every change is reported
/// at once; callers write it straight to the database.
class SetValuesEditor extends StatelessWidget {
  const SetValuesEditor({
    super.key,
    required this.type,
    required this.values,
    required this.loadStep,
    required this.onChanged,
  });

  final TrackingType type;
  final SetValues values;
  final double loadStep;
  final ValueChanged<SetValues> onChanged;

  @override
  Widget build(BuildContext context) {
    final kg = values.weightKg ?? 0;
    final assisted = type == TrackingType.bodyweightReps && kg < 0;
    return Column(
      children: [
        if (type != TrackingType.hold)
          ValueStepper(
            // Assisted load is stored negative but never shown that way.
            value: SetFormat.weight(kg.abs()),
            unit: switch (type) {
              TrackingType.bodyweightReps when assisted => 'kg assisted',
              TrackingType.bodyweightReps => 'kg added',
              _ => 'kg',
            },
            onMinus: () => onChanged(
              values.adjust(type, minLoad: loadStep, weightDelta: -loadStep),
            ),
            onPlus: () => onChanged(
              values.adjust(type, minLoad: loadStep, weightDelta: loadStep),
            ),
            onEdit: () => _typeValue(
              context,
              title: assisted ? 'Assistance (kg)' : 'Weight (kg)',
              initial: SetFormat.weight(kg.abs()),
              decimal: true,
              apply: (v) => SetValues(
                weightKg: assisted ? -v : v,
                reps: values.reps,
              ).adjust(type, minLoad: loadStep),
            ),
          ),
        if (type != TrackingType.hold) ...[
          const SizedBox(height: 8),
          ValueStepper(
            value: '${values.reps ?? 0}',
            unit: 'reps',
            onMinus: () => onChanged(
              values.adjust(type, minLoad: loadStep, repsDelta: -1),
            ),
            onPlus: () =>
                onChanged(values.adjust(type, minLoad: loadStep, repsDelta: 1)),
            onEdit: () => _typeValue(
              context,
              title: 'Reps',
              initial: '${values.reps ?? 0}',
              apply: (v) => SetValues(
                weightKg: values.weightKg,
                reps: v.round(),
              ).adjust(type, minLoad: loadStep),
            ),
          ),
        ],
        if (type == TrackingType.hold)
          ValueStepper(
            value: '${values.seconds ?? 0}',
            unit: 'seconds',
            onMinus: () => onChanged(
              values.adjust(
                type,
                minLoad: loadStep,
                secondsDelta: -LoadStep.holdSeconds,
              ),
            ),
            onPlus: () => onChanged(
              values.adjust(
                type,
                minLoad: loadStep,
                secondsDelta: LoadStep.holdSeconds,
              ),
            ),
            onEdit: () => _typeValue(
              context,
              title: 'Seconds',
              initial: '${values.seconds ?? 0}',
              apply: (v) =>
                  SetValues(seconds: v.round()).adjust(type, minLoad: loadStep),
            ),
          ),
      ],
    );
  }

  Future<void> _typeValue(
    BuildContext context, {
    required String title,
    required String initial,
    required SetValues Function(double) apply,
    bool decimal = false,
  }) async {
    final result = await askNumber(
      context,
      title: title,
      initial: initial,
      decimal: decimal,
    );
    if (result != null) onChanged(apply(result));
  }
}

/// Asks for one number (never negative); null if cancelled or empty.
Future<double?> askNumber(
  BuildContext context, {
  required String title,
  required String initial,
  bool decimal = false,
}) => showDialog<double>(
  context: context,
  builder: (_) =>
      _NumberDialog(title: title, initial: initial, decimal: decimal),
);

/// Owns its text controller so the controller lives until the dialog has
/// finished closing.
class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.initial,
    required this.decimal,
  });

  final String title;
  final String initial;
  final bool decimal;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _controller = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() =>
      Navigator.of(context)
          .pop(double.tryParse(_controller.text.trim().replaceAll(',', '.')));

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          RegExp(widget.decimal ? r'[0-9.,]' : r'[0-9]'),
        ),
      ],
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _submit, child: const Text('OK')),
    ],
  );
}

/// − value + with 56 dp buttons. Tap the value to type it.
class ValueStepper extends StatelessWidget {
  const ValueStepper({
    super.key,
    required this.value,
    required this.unit,
    required this.onMinus,
    required this.onPlus,
    required this.onEdit,
  });

  final String value;
  final String unit;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    const size = Size.square(AppTheme.tapTarget);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        IconButton.filledTonal(
          tooltip: 'Less $unit',
          style: IconButton.styleFrom(minimumSize: size),
          onPressed: onMinus,
          icon: const Icon(Icons.remove),
        ),
        Expanded(
          child: InkWell(
            onTap: onEdit,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  Text(
                    value,
                    style: AppTheme.numbers.copyWith(
                      fontSize: 30,
                      fontWeight: FontWeight.w600,
                      fontVariations: const [FontVariation.weight(600)],
                    ),
                  ),
                  Text(unit, style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ),
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'More $unit',
          style: IconButton.styleFrom(minimumSize: size),
          onPressed: onPlus,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// Edits any set of a workout in a bottom sheet. Mark-not-done is only
/// offered while the workout is in progress.
Future<void> showSetSheet(
  BuildContext context, {
  required String workoutId,
  required String setId,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (sheet) => Consumer(
    builder: (context, ref, _) {
      final view = ref.watch(workoutProvider(workoutId)).value;
      final found = [
        for (final e in view?.exercises ?? const <WorkoutExerciseView>[])
          for (final s in e.sets)
            if (s.id == setId) (exercise: e, set: s),
      ];
      if (found.isEmpty) return const SizedBox(height: 120);
      final (:exercise, :set) = found.single;
      final repo = ref.read(workoutRepositoryProvider);
      final label = setLabels(exercise.sets)[exercise.sets.indexOf(set)];
      final inProgress = view!.workout.finishedAt == null;

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${exercise.exercise.name} · '
                '${label == 'W' ? 'warm-up' : 'set $label'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              SetValuesEditor(
                type: exercise.type,
                values: set.values,
                loadStep: exercise.loadStep,
                onChanged: (v) => repo.updateSet(set.id, v),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () {
                      repo.deleteSet(set.id);
                      Navigator.of(sheet).pop();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete set'),
                  ),
                  const Spacer(),
                  if (set.isDone && inProgress)
                    TextButton(
                      onPressed: () {
                        repo.uncompleteSet(set.id);
                        Navigator.of(sheet).pop();
                      },
                      child: const Text('Mark not done'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  ),
);

/// Choices for "reps in reserve": 0 … [most]+.
abstract final class RirPrompt {
  static const most = 5;
}

/// A note under a workout or an exercise: an icon and the text. Tap to edit
/// when [onTap] is given; [muted] for last session's note.
class NoteLine extends StatelessWidget {
  const NoteLine({
    super.key,
    required this.text,
    this.label,
    this.onTap,
    this.muted = false,
  });

  final String text;

  /// Shown before the text, e.g. "Last time".
  final String? label;
  final VoidCallback? onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    final color = muted ? grey : AppColors.textPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                muted ? Icons.history : Icons.sticky_note_2_outlined,
                size: 18,
                color: muted ? grey : AppColors.accent,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (label != null)
                      TextSpan(
                        text: '$label: ',
                        style: TextStyle(color: grey),
                      ),
                    TextSpan(text: text),
                  ],
                ),
                style: TextStyle(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
