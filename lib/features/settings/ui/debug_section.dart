import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_providers.dart';
import '../../reminders/domain/reminder_rules.dart';
import '../../routines/providers.dart';
import '../../workout/providers.dart';

/// Checks for the phone's alerts. Each says what it tests and what you
/// should see, so a failure points at the right setting.
class DebugSection extends ConsumerWidget {
  const DebugSection({super.key});

  /// How long the test rest lasts.
  static const testRest = Duration(seconds: 10);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // Watched here, so the reminder text is ready when the button is tapped.
    final next = ref.watch(rotationProvider).value?.next.routine.name;
    final training = ref.watch(activeWorkoutProvider).value != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
          child: Text('Debug', style: Theme.of(context).textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Checks for the phone\'s alerts. Nothing here changes your '
            'workouts, routines or settings. Tap a check to see what it '
            'tests and what you should see.',
            style: TextStyle(color: muted),
          ),
        ),
        _DebugCheck(
          icon: Icons.notifications_outlined,
          title: 'Test reminder',
          tests:
              'That the training-day reminder can reach you: notifications '
              'are allowed for Repforge and its "Training reminders" channel '
              'is on.',
          expect:
              'Right away, a "${ReminderPlan.message(next).title}" '
              'notification in the shade and on the lock screen, saying '
              '"${ReminderPlan.message(next).body}". It arrives quietly '
              '(no pop-up), with sound only if the phone is not muted.',
          action: 'Send test reminder',
          onRun: () async {
            final reminders = ref.read(trainingRemindersProvider);
            await reminders.requestPermission();
            final message = ReminderPlan.message(next);
            await reminders.showNow(title: message.title, body: message.body);
            return 'Test reminder sent: check your notifications';
          },
        ),
        const SizedBox(height: 8),
        _DebugCheck(
          icon: Icons.timer_outlined,
          title: 'Test rest alert',
          tests:
              'That "Rest over" arrives on time when the phone is locked or '
              'the app is closed. Phone settings that break this: '
              'notifications off, or battery set to Optimized.',
          expect:
              'A "Test rest" countdown in the notifications. Lock the phone: '
              'after ${testRest.inSeconds} seconds "Rest over" pops up with '
              'two medium buzzes (in Sound or Vibrate mode; Mute silences it).',
          action: 'Start ${testRest.inSeconds}-second rest',
          blockedBy: training
              ? 'Not during a workout: it would replace your real rest '
                    'timer. Finish or discard the workout first.'
              : null,
          onRun: () async {
            final alert = ref.read(restAlertProvider);
            final now = ref.read(clockProvider)();
            await alert.requestPermission();
            await alert.show(
              endsAt: now.add(testRest),
              title: 'Test rest',
              body: 'Debug test: lock the phone now',
            );
            return 'Test rest started: lock the phone';
          },
        ),
      ],
    );
  }
}

/// One check: its title and button always show; tap the title for what it
/// tests and what to expect. Collapsed at first, so the list stays short.
class _DebugCheck extends StatefulWidget {
  const _DebugCheck({
    required this.icon,
    required this.title,
    required this.tests,
    required this.expect,
    required this.action,
    required this.onRun,
    this.blockedBy,
  });

  final IconData icon;
  final String title;
  final String tests;
  final String expect;
  final String action;

  /// Runs the check; returns the message to show.
  final Future<String> Function() onRun;

  /// Why the check cannot run right now, if it cannot. Shown even when
  /// collapsed, since it explains the greyed-out button.
  final String? blockedBy;

  @override
  State<_DebugCheck> createState() => _DebugCheckState();
}

class _DebugCheckState extends State<_DebugCheck> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget part(String label, String body) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label  ',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextSpan(
              text: body,
              style: TextStyle(color: muted),
            ),
          ],
        ),
      ),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Icon(widget.icon),
                  const SizedBox(width: 12),
                  Expanded(child: Text(widget.title, style: text.titleMedium)),
                  Tooltip(
                    message: _open ? 'Hide details' : 'What this tests',
                    child: SizedBox.square(
                      dimension: 48,
                      child: AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(Icons.expand_more),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topCenter,
                  child: _open
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            part('Tests', widget.tests),
                            part('Expect', widget.expect),
                          ],
                        )
                      : const SizedBox(width: double.infinity),
                ),
                if (widget.blockedBy != null) part('Paused', widget.blockedBy!),
                SizedBox(height: _open || widget.blockedBy != null ? 12 : 4),
                OutlinedButton(
                  onPressed: widget.blockedBy != null
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final message = await widget.onRun();
                          messenger.showSnackBar(
                            SnackBar(content: Text(message)),
                          );
                        },
                  child: Text(widget.action),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
