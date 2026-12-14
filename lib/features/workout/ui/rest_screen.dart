import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../data/workout_repository.dart';
import '../domain/rest_rules.dart';
import '../domain/set_rules.dart';
import '../providers.dart';
import '../rest_controller.dart';
import 'set_widgets.dart';

/// Done: marks the set done, starts the rest for its heavy / light class and
/// opens the rest screen.
///
/// Completing the set removes the widget that called this (the next set
/// takes its place), so everything taken from [ref] and [context] is read
/// before the first await.
Future<void> completeSetAndRest(
  BuildContext context,
  WidgetRef ref, {
  required String workoutId,
  required WorkoutExerciseView item,
  required WorkoutSet set,
}) async {
  final repo = ref.read(workoutRepositoryProvider);
  final haptics = ref.read(hapticsProvider);
  final rest = ref.read(restControllerProvider.notifier);
  final navigator = Navigator.of(context);

  await repo.completeSet(set.id);
  haptics.tap();

  final next = (await repo.loadWorkout(workoutId))?.nextOpenSet(item.entry.id);
  await rest.start(
    setId: set.id,
    length: RestRules.target(item.loadClass, set.kind),
    title: 'Resting · ${item.exercise.name}',
    body: next == null
        ? 'All sets done. Finish when ready.'
        : 'Next: ${describeNext(next)}',
  );
  if (navigator.mounted) _pushRestScreen(navigator, workoutId);
}

/// "Bench press · set 3 · 60 kg × 8".
String describeNext(({WorkoutExerciseView exercise, WorkoutSet set}) next) {
  final e = next.exercise;
  final label = setLabels(e.sets)[e.sets.indexOf(next.set)];
  return '${e.exercise.name} · ${label == 'W' ? 'warm-up' : 'set $label'} · '
      '${SetFormat.one(e.type, next.set.values)}';
}

void openRestScreen(BuildContext context, String workoutId) =>
    _pushRestScreen(Navigator.of(context), workoutId);

void _pushRestScreen(NavigatorState navigator, String workoutId) =>
    navigator.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => RestScreen(workoutId: workoutId),
      ),
    );

/// Asks once, on the phone, for what keeps the rest alert reliable:
/// notifications and an exemption from battery optimisation.
Future<void> maybeAskRestSetup(BuildContext context, WidgetRef ref) async {
  if (!ref.read(isAndroidProvider)) return;
  final store = ref.read(restStoreProvider);
  if (await store.isSetupDone() || !context.mounted) return;

  final go = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Rest timer alerts'),
      content: const Text(
        'To count down on the lock screen and alert you when rest is over, '
        'Repforge needs to show notifications.\n\n'
        'Letting it run without battery limits keeps the alert on time when '
        'the phone is asleep.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: const Text('Set up'),
        ),
      ],
    ),
  );
  await store.markSetupDone();
  if (go != true) return;
  await ref.read(restAlertProvider).requestPermission();
  await ref.read(batteryOptimizationProvider).request();
}

/// Ticks [onTick] while mounted, for countdown displays.
mixin _Ticking<T extends StatefulWidget> on State<T> {
  Timer? _ticker;
  Duration get tickEvery;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(tickEvery, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

/// Full-screen rest: countdown ring, what's next, and −30 / Skip / +30 in
/// the thumb zone. Closes itself when the rest ends.
class RestScreen extends ConsumerStatefulWidget {
  const RestScreen({super.key, required this.workoutId});

  final String workoutId;

  @override
  ConsumerState<RestScreen> createState() => _RestScreenState();
}

class _RestScreenState extends ConsumerState<RestScreen>
    with _Ticking<RestScreen> {
  bool _closing = false;

  @override
  Duration get tickEvery => const Duration(milliseconds: 250);

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(restControllerProvider, (_, next) {
      if (next == null) _close();
    });
    final rest = ref.watch(restControllerProvider);
    final controller = ref.read(restControllerProvider.notifier);
    final view = ref.watch(workoutProvider(widget.workoutId)).value;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    if (rest == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
      return const Scaffold();
    }
    final now = ref.read(clockProvider)();
    final entryId = view?.exercises
        .where((e) => e.sets.any((s) => s.id == rest.setId))
        .firstOrNull
        ?.entry
        .id;
    final next = entryId == null ? null : view!.nextOpenSet(entryId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rest'),
        leading: IconButton(
          tooltip: 'Back to workout',
          icon: const Icon(Icons.keyboard_arrow_down),
          onPressed: _close,
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Center(
                child: SizedBox.square(
                  dimension: 240,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: 1 - rest.progress(now),
                        strokeWidth: 10,
                        strokeCap: StrokeCap.round,
                        backgroundColor: AppColors.surfaceHigh,
                      ),
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              SetFormat.duration(rest.remaining(now)),
                              style: AppTheme.numbers.copyWith(
                                fontSize: 64,
                                fontWeight: FontWeight.w600,
                                fontVariations: const [
                                  FontVariation.weight(600),
                                ],
                              ),
                            ),
                            Text(
                              'of ${SetFormat.duration(rest.length)}',
                              style: TextStyle(color: muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Card(
                child: ListTile(
                  title: Text(next == null ? 'All sets done' : 'Next'),
                  subtitle: Text(
                    next == null
                        ? 'Add a set or finish the workout'
                        : describeNext(next),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _ShiftButton(
                    label: '−30',
                    tooltip: '30 seconds less',
                    onPressed: () => controller.shift(-RestRules.step),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: controller.skip,
                      icon: const Icon(Icons.skip_next),
                      label: const Text('Skip rest'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _ShiftButton(
                    label: '+30',
                    tooltip: '30 seconds more',
                    onPressed: () => controller.shift(RestRules.step),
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

class _ShiftButton extends StatelessWidget {
  const _ShiftButton({
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(80, AppTheme.tapTarget),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
      ),
      onPressed: onPressed,
      child: Text(label, style: AppTheme.numbers.copyWith(fontSize: 18)),
    ),
  );
}

/// The rest indicator under the workout list: time left and a progress
/// line. Tap to open the full rest screen.
class RestBar extends ConsumerStatefulWidget {
  const RestBar({super.key, required this.workoutId});

  final String workoutId;

  @override
  ConsumerState<RestBar> createState() => _RestBarState();
}

class _RestBarState extends ConsumerState<RestBar> with _Ticking<RestBar> {
  @override
  Duration get tickEvery => const Duration(milliseconds: 500);

  @override
  Widget build(BuildContext context) {
    final rest = ref.watch(restControllerProvider);
    if (rest == null) return const SizedBox.shrink();
    final now = ref.read(clockProvider)();

    return Material(
      color: AppColors.surfaceHigh,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openRestScreen(context, widget.workoutId),
        child: SizedBox(
          height: AppTheme.tapTarget,
          child: Stack(
            children: [
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1 - rest.progress(now),
                  child: ColoredBox(
                    color: AppColors.accent.withValues(alpha: 0.18),
                  ),
                ),
              ),
              Row(
                children: [
                  const SizedBox(width: 16),
                  const Icon(Icons.timer_outlined, color: AppColors.accent),
                  const SizedBox(width: 12),
                  Text(
                    'Rest ${SetFormat.duration(rest.remaining(now))}',
                    style: AppTheme.numbers.copyWith(fontSize: 18),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: ref.read(restControllerProvider.notifier).skip,
                    child: const Text('Skip'),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
