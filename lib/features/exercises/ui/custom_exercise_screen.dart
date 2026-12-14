import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/exercise_classification.dart';
import '../providers.dart';
import 'exercise_detail_screen.dart';

/// Adds an exercise the dataset does not have.
class CustomExerciseScreen extends ConsumerStatefulWidget {
  const CustomExerciseScreen({super.key});

  @override
  ConsumerState<CustomExerciseScreen> createState() =>
      _CustomExerciseScreenState();
}

class _CustomExerciseScreenState extends ConsumerState<CustomExerciseScreen> {
  final _name = TextEditingController();
  TrackingType _trackingType = TrackingType.weightReps;
  MuscleGroup _group = MuscleGroup.back;
  LoadClass _loadClass = LoadClass.heavy;
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = 'Enter a name');
      return;
    }
    final id = await ref
        .read(exerciseRepositoryProvider)
        .createCustom(
          name: _name.text,
          trackingType: _trackingType,
          muscleGroup: _group,
          loadClass: _loadClass,
        );
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ExerciseDetailScreen(exerciseId: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Custom exercise')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Name',
              border: const OutlineInputBorder(),
              errorText: _nameError,
            ),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 20),
          const Text('Tracking'),
          const SizedBox(height: 8),
          RadioGroup<TrackingType>(
            groupValue: _trackingType,
            onChanged: (v) => setState(() => _trackingType = v!),
            child: Column(
              children: [
                for (final t in TrackingType.values)
                  RadioListTile<TrackingType>(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.label),
                    value: t,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<MuscleGroup>(
            initialValue: _group,
            decoration: const InputDecoration(
              labelText: 'Muscle group',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final g in MuscleGroup.values)
                DropdownMenuItem(value: g, child: Text(g.label)),
            ],
            onChanged: (v) => setState(() => _group = v!),
          ),
          const SizedBox(height: 20),
          const Text('Rest between sets'),
          const SizedBox(height: 8),
          SegmentedButton<LoadClass>(
            segments: [
              for (final c in LoadClass.values)
                ButtonSegment(
                  value: c,
                  label: Text('${c.label} · ${c.defaultRest.inMinutes}:00'),
                ),
            ],
            selected: {_loadClass},
            onSelectionChanged: (s) => setState(() => _loadClass = s.first),
          ),
          const SizedBox(height: 28),
          FilledButton(onPressed: _save, child: const Text('Save exercise')),
        ],
      ),
    );
  }
}
