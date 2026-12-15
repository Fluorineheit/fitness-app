import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../workout/domain/set_rules.dart';
import '../../workout/ui/set_widgets.dart';
import '../domain/exercise_classification.dart';
import '../providers.dart';

/// Form guide: photos, your cues and mistakes, the progression chain, the
/// rest class and the dataset instructions.
class ExerciseDetailScreen extends ConsumerWidget {
  const ExerciseDetailScreen({super.key, required this.exerciseId});

  final String exerciseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(exerciseDetailProvider(exerciseId));
    final repo = ref.read(exerciseRepositoryProvider);

    return detail.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) =>
          Scaffold(body: Center(child: Text('Could not load: $e'))),
      data: (d) {
        if (d == null) {
          return const Scaffold(
            body: Center(child: Text('Exercise not found')),
          );
        }
        final e = d.exercise;
        final tags = [
          e.muscleGroup.label,
          e.trackingType.label,
          ?e.mechanic,
          ?e.equipment,
          ?e.level,
        ];

        return Scaffold(
          appBar: AppBar(title: Text(e.name)),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              if (e.images.isNotEmpty) _Photos(paths: e.images),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final t in tags) Chip(label: Text(t))],
              ),
              const SizedBox(height: 12),
              _NoteCard(
                title: 'My cues',
                color: AppColors.accent,
                text: d.notes?.myCues ?? '',
                emptyHint: 'Add the cues that work for you',
                onSave: (v) => repo.saveCues(e.id, v),
              ),
              const SizedBox(height: 10),
              _NoteCard(
                title: 'Common mistakes',
                color: AppColors.danger,
                text: d.notes?.commonMistakes ?? '',
                emptyHint: 'Add mistakes to watch out for',
                onSave: (v) => repo.saveMistakes(e.id, v),
              ),
              if (d.chain.isNotEmpty) ...[
                const SizedBox(height: 10),
                _ChainCard(current: e, chain: d.chain),
              ],
              const SizedBox(height: 10),
              _RestCard(
                loadClass: d.loadClass,
                isOverridden: d.notes?.loadClassOverride != null,
                onChanged: (v) => repo.setLoadClass(e.id, v),
              ),
              if (e.trackingType != TrackingType.hold) ...[
                const SizedBox(height: 10),
                _IncrementCard(
                  increment: d.increment,
                  fallback: d.defaultStep ?? LoadStep.forEquipment(e.equipment),
                  isOverridden: d.notes?.incrementKg != null,
                  onChanged: (v) => repo.setIncrement(e.id, v),
                ),
              ],
              if (e.instructions.isNotEmpty) ...[
                const SizedBox(height: 10),
                _SectionCard(
                  title: 'Instructions',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, step) in e.instructions.indexed)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('${i + 1}. $step'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Photos extends ConsumerWidget {
  const _Photos({required this.paths});

  final List<String> paths;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cache = ref.watch(exercisePhotoCacheProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      height: 200,
      child: PageView(
        children: [
          for (final path in paths)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radius),
                child: ColoredBox(
                  color: AppColors.surfaceHigh,
                  child: FutureBuilder<File?>(
                    future: cache.photo(path),
                    builder: (context, snap) {
                      if (snap.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final file = snap.data;
                      if (file == null) {
                        return Center(
                          child: Text(
                            'Photo loads when you are online',
                            style: TextStyle(color: muted),
                          ),
                        );
                      }
                      return Image.file(file, fit: BoxFit.contain);
                    },
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child, this.color});

  final String title;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.title,
    required this.color,
    required this.text,
    required this.emptyHint,
    required this.onSave,
  });

  final String title;
  final Color color;
  final String text;
  final String emptyHint;
  final Future<void> Function(String) onSave;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radius),
      onTap: () async {
        final edited = await showModalBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          builder: (_) => _NoteEditor(title: title, initial: text),
        );
        if (edited != null) await onSave(edited);
      },
      child: _SectionCard(
        title: title,
        color: color,
        child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            text.isEmpty ? emptyHint : text,
            style: text.isEmpty
                ? TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 3,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: 'One point per line',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _ChainCard extends StatelessWidget {
  const _ChainCard({required this.current, required this.chain});

  final Exercise current;
  final List<Exercise> chain;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: 'Progression',
      child: Column(
        children: [
          for (final step in chain)
            ListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 48,
              leading: CircleAvatar(
                radius: 14,
                backgroundColor: step.id == current.id
                    ? AppColors.accent
                    : AppColors.surfaceHigh,
                foregroundColor: step.id == current.id
                    ? AppColors.onAccent
                    : AppColors.textPrimary,
                child: Text('${step.chainStep}'),
              ),
              title: Text(step.name),
              onTap: step.id == current.id
                  ? null
                  : () => Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ExerciseDetailScreen(exerciseId: step.id),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

class _RestCard extends StatelessWidget {
  const _RestCard({
    required this.loadClass,
    required this.isOverridden,
    required this.onChanged,
  });

  final LoadClass loadClass;
  final bool isOverridden;
  final Future<void> Function(LoadClass?) onChanged;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: 'Rest between sets',
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<LoadClass>(
                segments: [
                  for (final c in LoadClass.values)
                    ButtonSegment(
                      value: c,
                      label: Text('${c.label} · ${c.defaultRest.inMinutes}:00'),
                    ),
                ],
                selected: {loadClass},
                onSelectionChanged: (s) => onChanged(s.first),
              ),
            ),
            if (isOverridden)
              TextButton(
                onPressed: () => onChanged(null),
                child: const Text('Reset to default'),
              ),
          ],
        ),
      ),
    );
  }
}

/// The load step for the + / − buttons and for progression.
class _IncrementCard extends StatelessWidget {
  const _IncrementCard({
    required this.increment,
    required this.fallback,
    required this.isOverridden,
    required this.onChanged,
  });

  final double increment;

  /// The gym's step for this kind of equipment (Settings).
  final double fallback;
  final bool isOverridden;
  final Future<void> Function(double?) onChanged;

  /// Saves [kg], or clears the override when it is the default anyway.
  Future<void> _set(double kg) => onChanged(kg == fallback ? null : kg);

  @override
  Widget build(BuildContext context) {
    const choices = LoadStep.choices;
    final smaller = choices.lastWhere((c) => c < increment, orElse: () => 0);
    final bigger = choices.firstWhere((c) => c > increment, orElse: () => 0);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return _SectionCard(
      title: 'Weight step',
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueStepper(
              value: SetFormat.weight(increment),
              unit: 'kg',
              onMinus: () {
                if (smaller > 0) _set(smaller);
              },
              onPlus: () {
                if (bigger > 0) _set(bigger);
              },
              onEdit: () async {
                final picked = await showDialog<double>(
                  context: context,
                  builder: (context) => SimpleDialog(
                    title: const Text('Weight step'),
                    children: [
                      for (final c in choices)
                        SimpleDialogOption(
                          onPressed: () => Navigator.of(context).pop(c),
                          child: Text(
                            '${SetFormat.weight(c)} kg',
                            style: TextStyle(
                              fontWeight: c == increment
                                  ? FontWeight.w700
                                  : null,
                              color: c == increment ? AppColors.accent : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
                if (picked != null) await _set(picked);
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Used by the + / − buttons, and added when every set reaches '
              'the top of the range. The default comes from Settings › '
              'Weight steps.',
              style: TextStyle(color: muted),
            ),
            if (isOverridden)
              TextButton(
                onPressed: () => onChanged(null),
                child: Text(
                  'Reset to default (${SetFormat.weight(fallback)} kg)',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
