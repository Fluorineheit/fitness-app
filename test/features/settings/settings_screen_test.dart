import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/backup/data/backup_files.dart';
import 'package:gym_tracker/features/backup/data/backup_service.dart';
import 'package:gym_tracker/core/platform/platform_providers.dart';
import 'package:gym_tracker/core/platform/platform_services.dart';
import 'package:gym_tracker/features/backup/providers.dart';
import 'package:gym_tracker/features/routines/data/routine_repository.dart';
import 'package:gym_tracker/features/routines/providers.dart';
import 'package:gym_tracker/features/settings/ui/settings_screen.dart';
import 'package:gym_tracker/features/workout/providers.dart';
import 'package:material_ui/material_ui.dart';

/// Never touches its database: a real one hangs inside testWidgets.
class _FakeService extends BackupService {
  _FakeService(super.db);

  String? imported;

  @override
  Future<String> exportJson() async => '{"app":"repforge"}';

  @override
  String fileName() => 'repforge-backup-2026-12-14.json';

  @override
  BackupSummary read(String json) {
    if (json == 'bad') throw const BackupException('Not a backup.');
    return BackupSummary(
      exportedAt: DateTime(2026, 12, 1),
      workouts: 12,
      routines: 1,
      customExercises: 0,
    );
  }

  @override
  Future<ImportResult> import(String json) async {
    imported = json;
    return const ImportResult(added: 40, updated: 2);
  }
}

class _FakeFiles implements BackupFiles {
  String? savedName;
  String? savedText;
  String? toPick;

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    savedName = fileName;
    savedText = utf8.decode(bytes);
    return true;
  }

  @override
  Future<Uint8List?> pick() async =>
      toPick == null ? null : Uint8List.fromList(utf8.encode(toPick!));
}

class _FakeReminders implements TrainingReminders {
  final shown = <String>[];

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> replaceAll(
    List<DateTime> times, {
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> showNow({required String title, required String body}) async =>
      shown.add('$title · $body');
}

class _FakeRestAlert implements RestAlert {
  DateTime? endsAt;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> show({
    required DateTime endsAt,
    required String title,
    required String body,
  }) async => this.endsAt = endsAt;

  @override
  Future<void> cancel() async {}
}

void main() {
  late AppDatabase db;
  late _FakeService service;
  late _FakeFiles files;
  late _FakeReminders reminders;
  late _FakeRestAlert restAlert;
  final now = DateTime(2026, 12, 14, 9);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    service = _FakeService(db);
    files = _FakeFiles();
    reminders = _FakeReminders();
    restAlert = _FakeRestAlert();
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, {bool training = false}) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final routine = Routine(
      id: 'legs',
      name: 'Legs A',
      position: 0,
      updatedAt: now,
      synced: false,
    );
    final summary = RoutineSummary(routine: routine, exerciseNames: const []);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backupServiceProvider.overrideWithValue(service),
          backupFilesProvider.overrideWithValue(files),
          trainingRemindersProvider.overrideWithValue(reminders),
          restAlertProvider.overrideWithValue(restAlert),
          clockProvider.overrideWithValue(() => now),
          rotationProvider.overrideWith(
            (ref) => Stream.value(RotationView(next: summary, then: summary)),
          ),
          activeWorkoutProvider.overrideWith(
            (ref) => Stream.value(
              training
                  ? Workout(
                      id: 'w',
                      startedAt: now,
                      updatedAt: now,
                      synced: false,
                    )
                  : null,
            ),
          ),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('debug checks open to say what they test and expect', (
    tester,
  ) async {
    await pump(tester);
    await tester.ensureVisible(find.text('Start 10-second rest'));
    await tester.pumpAndSettle();
    expect(find.text('Debug'), findsOneWidget);
    // Collapsed: title and button only.
    expect(find.text('Test reminder'), findsOneWidget);
    expect(find.text('Send test reminder'), findsOneWidget);
    expect(find.textContaining('Training reminders" channel'), findsNothing);

    for (final title in ['Test reminder', 'Test rest alert']) {
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Training reminders" channel'), findsOneWidget);
    expect(find.textContaining('"Next up: Legs A"'), findsOneWidget);
    expect(find.textContaining('battery set to Optimized'), findsOneWidget);
    expect(find.textContaining('two medium buzzes'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Test reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test reminder'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Training reminders" channel'), findsNothing);
  });

  testWidgets('test reminder shows the real reminder now', (tester) async {
    await pump(tester);
    await tapButton(tester, 'Send test reminder');
    expect(reminders.shown, ['Training day · Next up: Legs A']);
    expect(
      find.text('Test reminder sent: check your notifications'),
      findsOneWidget,
    );
  });

  testWidgets('test rest alert is a 10-second rest', (tester) async {
    await pump(tester);
    await tapButton(tester, 'Start 10-second rest');
    expect(restAlert.endsAt, now.add(const Duration(seconds: 10)));
  });

  testWidgets('test rest alert waits while a workout is open', (tester) async {
    await pump(tester, training: true);
    await tapButton(tester, 'Start 10-second rest');
    expect(restAlert.endsAt, isNull);
    expect(find.textContaining('replace your real rest timer'), findsOneWidget);
  });

  testWidgets('export saves the file under a dated name', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Export backup'));
    await tester.pumpAndSettle();

    expect(files.savedName, 'repforge-backup-2026-12-14.json');
    expect(files.savedText, '{"app":"repforge"}');
    expect(
      find.text('Backup saved: repforge-backup-2026-12-14.json'),
      findsOneWidget,
    );
  });

  testWidgets('import shows what is in the file, then merges', (tester) async {
    files.toPick = 'the file';
    await pump(tester);
    await tester.tap(find.text('Import backup'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('12 workouts, 1 routine and 0 custom'),
      findsOneWidget,
    );
    expect(find.textContaining('Nothing is deleted'), findsOneWidget);
    expect(service.imported, isNull, reason: 'waits for the user');

    await tester.tap(find.text('Import').last);
    await tester.pumpAndSettle();
    expect(service.imported, 'the file');
    expect(find.text('Imported: 40 added, 2 updated'), findsOneWidget);
  });

  testWidgets('a bad file explains itself and imports nothing', (tester) async {
    files.toPick = 'bad';
    await pump(tester);
    await tester.tap(find.text('Import backup'));
    await tester.pumpAndSettle();

    expect(find.text('Could not import'), findsOneWidget);
    expect(find.text('Not a backup.'), findsOneWidget);
    expect(service.imported, isNull);
  });

  testWidgets('cancelling the picker does nothing', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Import backup'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
