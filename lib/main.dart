import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/db/app_database.dart';
import 'core/db/database_provider.dart';
import 'features/exercises/data/exercise_seeder.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = AppDatabase();
  await ExerciseSeeder(db, rootBundle).run();

  runApp(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const RepforgeApp(),
    ),
  );
}
