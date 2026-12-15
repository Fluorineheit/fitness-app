import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../workout/domain/set_rules.dart';
import '../../workout/ui/set_widgets.dart';
import '../domain/readiness.dart';
import '../providers.dart';

/// "Today", "Yesterday" or "Tue 10 Dec" for a stored day.
String bodyweightDayLabel(String day, DateTime now) {
  final today = BodyweightRules.day(now);
  if (day == today) return 'Today';
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  if (day == BodyweightRules.day(yesterday)) return 'Yesterday';
  return formatDay(BodyweightRules.parseDay(day));
}

/// Home entry: the latest reading, and the way into the log.
class BodyweightTile extends ConsumerWidget {
  const BodyweightTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = ref.watch(bodyweightsProvider).value?.firstOrNull;
    final now = ref.read(clockProvider)();
    return Card(
      child: ListTile(
        minTileHeight: 72,
        leading: const Icon(Icons.monitor_weight_outlined),
        title: const Text('Bodyweight'),
        subtitle: Text(
          latest == null
              ? 'Log it now and then to see the trend'
              : '${SetFormat.weight(latest.kg)} kg · '
                    '${bodyweightDayLabel(latest.day, now)}',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const BodyweightScreen()),
        ),
      ),
    );
  }
}

/// The bodyweight log, newest first: tap a reading to change or delete it.
class BodyweightScreen extends ConsumerWidget {
  const BodyweightScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readings = ref.watch(bodyweightsProvider);
    final now = ref.read(clockProvider)();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final items = readings.value ?? const <Bodyweight>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Bodyweight')),
      body: readings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load: $e')),
        data: (_) => items.isEmpty
            ? Center(
                child: Text('No readings yet', style: TextStyle(color: muted)),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final b = items[i];
                  final before = i + 1 < items.length ? items[i + 1] : null;
                  return Card(
                    child: ListTile(
                      minTileHeight: 64,
                      title: Text(bodyweightDayLabel(b.day, now)),
                      subtitle: before == null
                          ? null
                          : Text(
                              '${BodyweightRules.change(b.kg - before.kg)} '
                              'since ${bodyweightDayLabel(before.day, now)}',
                              style: TextStyle(color: muted),
                            ),
                      trailing: Text(
                        '${SetFormat.weight(b.kg)} kg',
                        style: AppTheme.numbers.copyWith(fontSize: 20),
                      ),
                      onTap: () => _edit(context, ref, b.kg, reading: b),
                    ),
                  );
                },
              ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: () => _edit(
              context,
              ref,
              items.firstOrNull?.kg ?? BodyweightRules.fallback,
            ),
            icon: const Icon(Icons.add),
            label: const Text("Log today's weight"),
          ),
        ),
      ),
    );
  }

  /// Logs today's weight, or changes [reading].
  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    double initial, {
    Bodyweight? reading,
  }) async {
    final repo = ref.read(bodyweightRepositoryProvider);
    final result = await showModalBottomSheet<({double? kg, bool delete})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _WeightSheet(
        title: reading == null
            ? "Today's weight"
            : bodyweightDayLabel(reading.day, ref.read(clockProvider)()),
        initial: initial,
        canDelete: reading != null,
      ),
    );
    if (result == null) return;
    if (result.delete && reading != null) return repo.delete(reading.id);
    if (result.kg != null) await repo.log(result.kg!, day: reading?.day);
  }
}

class _WeightSheet extends StatefulWidget {
  const _WeightSheet({
    required this.title,
    required this.initial,
    required this.canDelete,
  });

  final String title;
  final double initial;
  final bool canDelete;

  @override
  State<_WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<_WeightSheet> {
  late double _kg = BodyweightRules.clamp(widget.initial);

  void _step(double by) =>
      setState(() => _kg = BodyweightRules.clamp(_kg + by));

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      16 + MediaQuery.paddingOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        ValueStepper(
          value: _kg.toStringAsFixed(1),
          unit: 'kg',
          onMinus: () => _step(-BodyweightRules.step),
          onPlus: () => _step(BodyweightRules.step),
          onEdit: _type,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((kg: _kg, delete: false)),
          child: const Text('Save'),
        ),
        if (widget.canDelete)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop((kg: null, delete: true)),
            child: const Text('Delete reading'),
          ),
      ],
    ),
  );

  Future<void> _type() async {
    final controller = TextEditingController(text: _kg.toStringAsFixed(1));
    final text = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Weight in kg'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onSubmitted: (t) => Navigator.of(dialog).pop(t),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    controller.dispose();
    final kg = double.tryParse((text ?? '').trim().replaceAll(',', '.'));
    if (kg != null && mounted) {
      setState(() => _kg = BodyweightRules.clamp(kg));
    }
  }
}
