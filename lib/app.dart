import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'state/source_store.dart';
import 'state/task_store.dart';
import 'ui/home_shell.dart';
import 'ui/theme.dart';

/// Root widget: Hebrew, right-to-left, Material 3 (PRD section 10, NFR-10).
class TaskFlowApp extends StatelessWidget {
  const TaskFlowApp({super.key, required this.store, required this.sources});

  final TaskStore store;
  final SourceStore sources;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TaskFlow Co-Pilot',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: const Locale('he'),
      supportedLocales: const [Locale('he'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // The stores sit above the Navigator, so every pushed screen can reach them.
      builder: (context, child) => TaskStoreScope(
        store: store,
        child: SourceStoreScope(store: sources, child: child!),
      ),
      home: const HomeShell(),
    );
  }
}
