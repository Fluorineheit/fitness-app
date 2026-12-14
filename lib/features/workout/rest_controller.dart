import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_provider.dart';
import '../../core/platform/platform_providers.dart';
import 'data/rest_store.dart';
import 'domain/rest_rules.dart';
import 'providers.dart';

final restStoreProvider = Provider(
  (ref) => RestStore(ref.watch(databaseProvider)),
);

/// The running rest, or null. App-wide, so it keeps counting while you leave
/// the workout screen; saved, so it survives the app being closed.
final restControllerProvider = NotifierProvider<RestController, RestPeriod?>(
  RestController.new,
);

class RestController extends Notifier<RestPeriod?> {
  Timer? _timer;
  String _title = 'Resting';
  String _body = '';

  /// Completes once a rest saved before the app closed has been restored.
  late Future<void> restored;

  DateTime get _now => ref.read(clockProvider)();

  @override
  RestPeriod? build() {
    ref.onDispose(() => _timer?.cancel());
    restored = Future.microtask(_restore);
    return null;
  }

  /// Starts the rest after [setId]'s Done. A rest still running is ended
  /// first, counted up to now.
  Future<void> start({
    required String setId,
    required Duration length,
    required String title,
    required String body,
  }) async {
    final running = state;
    if (running != null) await _end(running, _now);
    _title = title;
    _body = body;
    await _run(RestPeriod.start(setId, _now, length));
  }

  /// −30 / +30. Shortening it to nothing ends the rest.
  Future<void> shift(Duration by) async {
    final running = state;
    if (running == null) return;
    final moved = running.shift(by);
    if (moved.isOver(_now)) return skip();
    await _run(moved);
  }

  /// Ends the rest now and records the time actually rested.
  Future<void> skip() async {
    final running = state;
    if (running == null) return;
    await _end(running, _now);
    await ref.read(restAlertProvider).cancel();
  }

  /// Drops the rest without recording it (workout finished or discarded).
  Future<void> cancel() async {
    _timer?.cancel();
    state = null;
    await ref.read(restStoreProvider).clear();
    await ref.read(restAlertProvider).cancel();
  }

  Future<void> _run(RestPeriod period) async {
    state = period;
    _timer?.cancel();
    _timer = Timer(period.remaining(_now), _ranOut);
    await ref.read(restStoreProvider).save((
      period: period,
      title: _title,
      body: _body,
    ));
    await ref
        .read(restAlertProvider)
        .show(endsAt: period.endsAt, title: _title, body: _body);
  }

  Future<void> _ranOut() async {
    final running = state;
    if (running == null) return;
    // The scheduled "Rest over" notification buzzes, app open or not, so
    // there is one alert that feels the same in the hand and in a pocket.
    await _end(running, running.endsAt);
  }

  Future<void> _end(RestPeriod period, DateTime endedAt) async {
    _timer?.cancel();
    state = null;
    await ref.read(restStoreProvider).clear();
    await ref
        .read(workoutRepositoryProvider)
        .setRest(period.setId, period.restedSeconds(endedAt));
  }

  Future<void> _restore() async {
    final saved = await ref.read(restStoreProvider).load();
    if (saved == null) return;
    _title = saved.title;
    _body = saved.body;
    if (saved.period.isOver(_now)) {
      // It ran out while the app was closed; the notification already fired.
      await _end(saved.period, saved.period.endsAt);
    } else {
      state = saved.period;
      _timer = Timer(saved.period.remaining(_now), _ranOut);
    }
  }
}
