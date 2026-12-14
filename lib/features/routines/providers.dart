import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_provider.dart';
import 'data/routine_repository.dart';

final routineRepositoryProvider = Provider(
  (ref) => RoutineRepository(ref.watch(databaseProvider)),
);

/// Routines in rotation order.
final routinesProvider = StreamProvider.autoDispose<List<RoutineSummary>>(
  (ref) => ref.watch(routineRepositoryProvider).watchRoutines(),
);

/// The routine to do next and the one after it; null without routines.
final rotationProvider = StreamProvider.autoDispose<RotationView?>(
  (ref) => ref.watch(routineRepositoryProvider).watchRotation(),
);

final routineProvider = StreamProvider.autoDispose.family<RoutineView?, String>(
  (ref, id) => ref.watch(routineRepositoryProvider).watchRoutine(id),
);
