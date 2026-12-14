import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_provider.dart';
import 'data/backup_files.dart';
import 'data/backup_service.dart';

final backupServiceProvider = Provider(
  (ref) => BackupService(ref.watch(databaseProvider)),
);

final backupFilesProvider = Provider<BackupFiles>(
  (ref) => const PickerBackupFiles(),
);
