import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import 'core/shell/app_shell.dart';
import 'core/theme/app_theme.dart';

class RepforgeApp extends StatelessWidget {
  const RepforgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Repforge',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      scrollBehavior: const AppScrollBehavior(),
      home: const AppShell(),
    );
  }
}

/// Lets the mouse drag lists too, as a finger does on the phone. Flutter
/// leaves the mouse out by default, so on Windows a sideways list such as
/// the muscle-group chips could not be moved.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}
