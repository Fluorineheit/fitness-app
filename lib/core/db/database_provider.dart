import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// Opened and seeded in `main()`, then injected with `overrideWithValue`.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider is overridden in main'),
);
