import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/routine_repository.dart';
import '../providers.dart';
import 'routine_editor_screen.dart';

/// All routines in rotation order. Drag to change the order; tap to edit.
class RoutinesScreen extends ConsumerWidget {
  const RoutinesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routines = ref.watch(routinesProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(title: const Text('Routines')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => createRoutine(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New routine'),
      ),
      body: switch (routines) {
        AsyncData(value: []) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'No routines yet.\n\nA routine is the plan for one workout, '
              'like "Push A". They are done in order, then the rotation '
              'starts over.',
              textAlign: TextAlign.center,
              style: TextStyle(color: muted),
            ),
          ),
        ),
        AsyncData(:final value) => ReorderableListView.builder(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 96 + bottom),
          buildDefaultDragHandles: false,
          header: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              'Done in this order, then the rotation starts over. '
              'Drag ≡ to change it.',
              style: TextStyle(color: muted),
            ),
          ),
          itemCount: value.length,
          onReorderItem: (from, to) {
            final ids = [for (final r in value) r.routine.id];
            final moved = ids.removeAt(from);
            ids.insert(to, moved);
            ref.read(routineRepositoryProvider).reorder(ids);
          },
          itemBuilder: (context, i) => _RoutineCard(
            key: ValueKey(value[i].routine.id),
            index: i,
            summary: value[i],
          ),
        ),
        AsyncError(:final error) => Center(
          child: Text('Could not load: $error'),
        ),
        _ => const SizedBox(),
      },
    );
  }
}

class _RoutineCard extends StatelessWidget {
  const _RoutineCard({super.key, required this.index, required this.summary});

  final int index;
  final RoutineSummary summary;

  @override
  Widget build(BuildContext context) {
    final names = summary.exerciseNames;
    return Card(
      child: ListTile(
        minTileHeight: 72,
        leading: CircleAvatar(child: Text('${index + 1}')),
        title: Text(summary.routine.name),
        subtitle: Text(
          names.isEmpty ? 'No exercises yet' : names.join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: ReorderableDragStartListener(
          index: index,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Icon(Icons.drag_handle),
          ),
        ),
        onTap: () => openRoutine(context, summary.routine.id),
      ),
    );
  }
}

void openRoutine(BuildContext context, String id) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => RoutineEditorScreen(routineId: id)),
);

/// Asks for a name, adds the routine at the end of the rotation and opens it.
Future<void> createRoutine(BuildContext context, WidgetRef ref) async {
  final navigator = Navigator.of(context);
  final repo = ref.read(routineRepositoryProvider);
  final name = await askRoutineName(context, title: 'New routine');
  if (name == null) return;
  final id = await repo.create(name);
  if (navigator.mounted) {
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => RoutineEditorScreen(routineId: id),
      ),
    );
  }
}

/// Asks for a routine name; null if cancelled or blank.
Future<String?> askRoutineName(
  BuildContext context, {
  required String title,
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(title: title, initial: initial),
);

/// Owns its text controller so it lives until the dialog has closed.
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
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

  void _submit() {
    final name = _controller.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(hintText: 'e.g. Push A'),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _submit, child: const Text('Save')),
    ],
  );
}
