import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Downloads dataset photos the first time they are shown and keeps them on
/// disk, so they work offline afterwards (DESIGN.md › Exercises and form).
/// Returns `null` when a photo is neither cached nor downloadable right now.
class ExercisePhotoCache {
  ExercisePhotoCache(this._client);

  static const _host = 'raw.githubusercontent.com';
  static const _basePath = '/yuhonas/free-exercise-db/main/exercises/';

  final http.Client _client;
  final _inFlight = <String, Future<File?>>{};
  Directory? _dir;

  Future<File?> photo(String relativePath) =>
      _inFlight.putIfAbsent(relativePath, () async {
        final file = await _fileFor(relativePath);
        if (await file.exists()) return file;
        try {
          final response = await _client.get(
            Uri.https(_host, '$_basePath$relativePath'),
          );
          if (response.statusCode != 200) {
            _inFlight.remove(relativePath);
            return null;
          }
          await file.create(recursive: true);
          await file.writeAsBytes(response.bodyBytes);
          return file;
        } on Exception {
          // Offline or blocked: forget the attempt so the next view retries.
          _inFlight.remove(relativePath);
          return null;
        }
      });

  Future<File> _fileFor(String relativePath) async {
    _dir ??= Directory(
      p.join((await getApplicationSupportDirectory()).path, 'exercise_photos'),
    );
    return File(p.joinAll([_dir!.path, ...relativePath.split('/')]));
  }
}
