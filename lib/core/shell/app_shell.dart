import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/exercises/ui/exercise_list_screen.dart';
import '../../features/reminders/providers.dart';
import '../../features/history/ui/history_screen.dart';
import '../../features/workout/ui/home_screen.dart';

/// Bottom-tab shell: Home · History · Exercises · Progress (DESIGN.md › UI).
/// Tabs without a screen yet show a placeholder naming their milestone.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _index = 0;

  static const _tabs = [
    (label: 'Home', icon: Icons.home_outlined, milestone: 'M1'),
    (label: 'History', icon: Icons.history, milestone: 'M1'),
    (label: 'Exercises', icon: Icons.menu_book_outlined, milestone: 'M1'),
    (label: 'Progress', icon: Icons.show_chart, milestone: 'M4'),
  ];

  @override
  Widget build(BuildContext context) {
    // Keeps the training reminders rescheduled while the app runs.
    ref.listen(reminderSyncProvider, (_, _) {});
    final tab = _tabs[_index];
    return Scaffold(
      body: switch (_index) {
        0 => const HomeScreen(),
        1 => const HistoryScreen(),
        2 => const ExerciseListScreen(),
        _ => SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tab.label,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'Coming in ${tab.milestone}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final t in _tabs)
            NavigationDestination(icon: Icon(t.icon), label: t.label),
        ],
      ),
    );
  }
}
