import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../backup/data/backup_service.dart';
import '../../backup/providers.dart';
import '../../workout/ui/set_widgets.dart';
import 'debug_section.dart';
import 'weight_steps_section.dart';

/// App settings: weight steps, backup, and debug checks for the phone's
/// alerts.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          const WeightStepsSection(),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
            child: Text(
              'Backup',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              'Everything stays on this phone until sync arrives. Export a '
              'file now and then, and keep it somewhere safe like Drive.',
              style: TextStyle(color: muted),
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  minTileHeight: 72,
                  leading: const Icon(Icons.upload_file),
                  title: const Text('Export backup'),
                  subtitle: const Text(
                    'Workouts, routines, notes and custom exercises',
                  ),
                  onTap: () => _export(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  minTileHeight: 72,
                  leading: const Icon(Icons.download),
                  title: const Text('Import backup'),
                  subtitle: const Text(
                    'Adds what is missing; nothing here is deleted',
                  ),
                  onTap: () => _import(context, ref),
                ),
              ],
            ),
          ),
          const DebugSection(),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(backupServiceProvider);
    final name = service.fileName();
    final json = await service.exportJson();
    final saved = await ref
        .read(backupFilesProvider)
        .save(name, Uint8List.fromList(utf8.encode(json)));
    if (saved) {
      messenger.showSnackBar(SnackBar(content: Text('Backup saved: $name')));
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(backupServiceProvider);
    final bytes = await ref.read(backupFilesProvider).pick();
    if (bytes == null || !context.mounted) return;

    final String json;
    final BackupSummary summary;
    try {
      json = utf8.decode(bytes);
      summary = service.read(json);
    } on FormatException {
      return _showError(context, 'This is not a Repforge backup file.');
    } on BackupException catch (e) {
      return _showError(context, e.message);
    }

    String count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
    final made = summary.exportedAt == null
        ? ''
        : ' from ${formatDay(summary.exportedAt!.toLocal())}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Import backup$made?'),
        content: Text(
          'It has ${count(summary.workouts, 'workout')}, '
          '${count(summary.routines, 'routine')} and '
          '${count(summary.customExercises, 'custom exercise')}.\n\n'
          'Anything missing here is added, and anything changed more '
          'recently in the file replaces what is here. Nothing is deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    try {
      final result = await service.import(json);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.added + result.updated == 0
                ? 'Already up to date: nothing new in the file'
                : 'Imported: ${result.added} added, ${result.updated} updated',
          ),
        ),
      );
    } on BackupException catch (e) {
      if (context.mounted) await _showError(context, e.message);
    }
  }

  Future<void> _showError(BuildContext context, String message) =>
      showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Could not import'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
}
