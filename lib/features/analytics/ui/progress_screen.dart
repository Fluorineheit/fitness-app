import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../exercises/domain/exercise_classification.dart';
import '../../workout/domain/set_rules.dart';
import '../../workout/ui/set_widgets.dart';
import '../domain/consistency.dart';
import '../domain/records.dart';
import '../domain/training_log.dart';
import '../providers.dart';
import 'consistency_card.dart';
import 'progress_section.dart';
import 'readiness_card.dart';
import 'trend_cards.dart';

/// Progress tab: streak, consistency, weekly sets, strength, PRs, workout
/// length, readiness and bodyweight.
class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.read(clockProvider)();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Progress')),
      body: ref
          .watch(trainingLogProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Could not load: $e')),
            data: (log) => log.isEmpty
                ? Center(
                    child: Text(
                      'Log a workout to see your progress',
                      style: TextStyle(color: muted),
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      24 + MediaQuery.paddingOf(context).bottom,
                    ),
                    children: [
                      _StreakCard(streak: WeekStreak.of(log, now)),
                      const SizedBox(height: 12),
                      ConsistencyCard(log: log, now: now),
                      const SizedBox(height: 12),
                      _WeekSetsCard(log: log, now: now),
                      const SizedBox(height: 12),
                      StrengthCard(log: log),
                      const SizedBox(height: 12),
                      _RecentPrsCard(events: ref.watch(prEventsProvider)),
                      const SizedBox(height: 12),
                      const WorkoutLengthCard(),
                      const SizedBox(height: 12),
                      ReadinessCard(log: log),
                      const SizedBox(height: 12),
                      const BodyweightTrendCard(),
                    ],
                  ),
          ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  const _StreakCard({required this.streak});

  final WeekStreak streak;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    String count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
    return ProgressSection(
      title: 'Streak',
      children: [
        Text(
          count(streak.current, 'week'),
          style: AppTheme.numbers.copyWith(fontSize: 36),
        ),
        Text(
          streak.current == 0
              ? 'Train this week to start a new one'
              : 'in a row with a workout',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 8),
        Text(
          '${count(streak.thisWeek, 'workout')} this week · '
          'best streak ${count(streak.best, 'week')}',
        ),
      ],
    );
  }
}

/// Hard sets per muscle group this week, with last week's for comparison.
class _WeekSetsCard extends StatelessWidget {
  const _WeekSetsCard({required this.log, required this.now});

  final List<LogEntry> log;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final monday = Weeks.of(now);
    final current = HardSets.inWeek(log, monday);
    final last = HardSets.inWeek(log, Weeks.shift(monday, -1));
    final groups = [
      ...current.keys,
      ...last.keys.where((g) => !current.containsKey(g)),
    ];
    final most = [...current.values, ...last.values].fold(1, math.max);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return ProgressSection(
      title: 'Hard sets this week',
      children: [
        if (groups.isEmpty)
          Text('None yet this week', style: TextStyle(color: muted))
        else
          for (final g in groups)
            _SetsBar(
              group: g,
              sets: current[g] ?? 0,
              lastWeek: last[g] ?? 0,
              most: most,
            ),
        const SizedBox(height: 8),
        Text(
          'Done working sets per main muscle group. Warm-ups, stretches and '
          'cardio are not counted.',
          style: TextStyle(fontSize: 12, color: muted),
        ),
      ],
    );
  }
}

class _SetsBar extends StatelessWidget {
  const _SetsBar({
    required this.group,
    required this.sets,
    required this.lastWeek,
    required this.most,
  });

  final MuscleGroup group;
  final int sets;
  final int lastWeek;
  final int most;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(group.label)),
              Text(
                'last week $lastWeek',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              SizedBox(
                width: 40,
                child: Text(
                  '$sets',
                  textAlign: TextAlign.end,
                  style: AppTheme.numbers.copyWith(fontSize: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: sets / most,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            backgroundColor: AppColors.surfaceHigh,
          ),
        ],
      ),
    );
  }
}

class _RecentPrsCard extends StatelessWidget {
  const _RecentPrsCard({required this.events});

  static const _shown = 5;

  final List<PrEvent> events;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ProgressSection(
      title: 'Latest PRs',
      children: [
        if (events.isEmpty)
          Text(
            'An exercise can set a PR from its second workout on.',
            style: TextStyle(color: muted),
          ),
        for (final e in events.take(_shown))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.entry.exerciseName),
                Text(
                  '${SetFormat.one(e.entry.type, e.entry.values)} · '
                  '${e.kinds.map((k) => k.label).join(', ')}',
                  style: const TextStyle(color: AppColors.success),
                ),
                Text(
                  formatDay(e.entry.startedAt),
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RecordsScreen()),
            ),
            child: const Text('All records'),
          ),
        ),
      ],
    );
  }
}

/// Every exercise's best set and best estimated max.
class RecordsScreen extends ConsumerWidget {
  const RecordsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = Records.current(
      ref.watch(trainingLogProvider).value ?? const [],
    );
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Records')),
      body: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: records.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final r = records[i];
          final best = r.best;
          return Card(
            child: ListTile(
              minTileHeight: 72,
              title: Text(best.exerciseName),
              subtitle: Text(
                [
                  '${SetFormat.one(best.type, best.values)} · '
                      '${formatDay(best.startedAt)}',
                  if (r.bestE1rm case final from?)
                    'Best e1RM from '
                        '${SetFormat.one(from.type, from.values)} · '
                        '${formatDay(from.startedAt)}',
                ].join('\n'),
                style: TextStyle(color: muted),
              ),
              trailing: r.e1rm == null
                  ? null
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${r.e1rm!.round()} kg',
                          style: AppTheme.numbers.copyWith(fontSize: 18),
                        ),
                        Text(
                          'e1RM',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}
