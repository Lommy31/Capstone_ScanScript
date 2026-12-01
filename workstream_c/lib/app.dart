import 'package:flutter/material.dart';

import 'app_scope.dart';
import 'screens/app_shell.dart';
import 'theme/app_theme.dart';

class ScanScriptApp extends StatelessWidget {
  const ScanScriptApp({super.key, required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      deps: deps,
      child: MaterialApp(
        title: 'ScanScript',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const AppShell(),
      ),
    );
  }
}
