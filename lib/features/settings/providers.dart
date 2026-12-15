import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_provider.dart';
import '../workout/domain/set_rules.dart';
import 'data/load_step_store.dart';

final loadStepStoreProvider = Provider(
  (ref) => LoadStepStore(ref.watch(databaseProvider)),
);

/// The gym's weight steps per kind of equipment.
final loadStepsProvider = StreamProvider.autoDispose<LoadSteps>(
  (ref) => ref.watch(loadStepStoreProvider).watch(),
);
