import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/analytics/ui/progress_screen.dart';
import '../../features/exercises/ui/exercise_list_screen.dart';
import '../../features/reminders/providers.dart';
import '../../features/history/ui/history_screen.dart';
import '../../features/workout/ui/home_screen.dart';

/// Bottom-tab shell: Home · History · Exercises · Progress (DESIGN.md › UI).
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _index = 0;

  static const _tabs = [
    (label: 'Home', icon: Icons.home_outlined),
    (label: 'History', icon: Icons.history),
    (label: 'Exercises', icon: Icons.menu_book_outlined),
    (label: 'Progress', icon: Icons.show_chart),
  ];

  @override
  Widget build(BuildContext context) {
    // Keeps the training reminders rescheduled while the app runs.
    ref.listen(reminderSyncProvider, (_, _) {});
    return Scaffold(
      body: switch (_index) {
        0 => const HomeScreen(),
        1 => const HistoryScreen(),
        2 => const ExerciseListScreen(),
        _ => const ProgressScreen(),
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
