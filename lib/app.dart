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
      home: const AppShell(),
    );
  }
}
