import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../domain/exercise_classification.dart';
import '../providers.dart';

/// A small square photo of the exercise (its first photo), for the left of
/// list rows. Downloaded once and cached like the form-guide photos; until
/// then, offline, or for exercises without photos (custom, calisthenics) it
/// shows an icon for the tracking type.
class ExerciseThumb extends ConsumerWidget {
  const ExerciseThumb({super.key, required this.exercise, this.size = 48});

  final Exercise exercise;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = Icon(
      switch (exercise.trackingType) {
        TrackingType.weightReps => Icons.fitness_center,
        TrackingType.bodyweightReps => Icons.accessibility_new,
        TrackingType.hold => Icons.timer_outlined,
      },
      size: size * 0.5,
      color: colors.onSurfaceVariant,
    );
    final path = exercise.images.firstOrNull;

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: AppColors.surfaceHigh,
          child: path == null
              ? placeholder
              : FutureBuilder<File?>(
                  future: ref.watch(exercisePhotoCacheProvider).photo(path),
                  builder: (context, snap) {
                    final file = snap.data;
                    if (file == null) return placeholder;
                    return Image.file(
                      file,
                      fit: BoxFit.cover,
                      // Decode at thumbnail size, not the full photo.
                      cacheWidth:
                          (size * MediaQuery.devicePixelRatioOf(context))
                              .round(),
                      errorBuilder: (_, _, _) => placeholder,
                    );
                  },
                ),
        ),
      ),
    );
  }
}
