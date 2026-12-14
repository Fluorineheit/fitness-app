import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/routines/domain/rotation.dart';

void main() {
  const order = ['push', 'pull', 'legs'];

  group('next', () {
    for (final (name, list, pointer, want) in [
      ('no routines', const <String>[], null, null),
      ('no pointer yet → first', order, null, 'push'),
      ('pointer kept', order, 'legs', 'legs'),
      ('pointer to a deleted routine → first', order, 'arms', 'push'),
    ]) {
      test(name, () => expect(Rotation.next(list, pointer), want));
    }
  });

  group('after', () {
    for (final (name, list, id, want) in [
      ('no routines', const <String>[], 'push', null),
      ('the following one', order, 'push', 'pull'),
      ('wraps to the first', order, 'legs', 'push'),
      ('one routine → itself', const ['push'], 'push', 'push'),
      ('deleted routine → first', order, 'arms', 'push'),
    ]) {
      test(name, () => expect(Rotation.after(list, id), want));
    }
  });
}
