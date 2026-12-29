import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'logic/task_ai.dart';
import 'services/auth_service.dart';
import 'state/ai_controller.dart';
import 'state/session_controller.dart';
import 'state/source_store.dart';
import 'state/task_store.dart';
import 'ui/auth_gate.dart';
import 'ui/theme.dart';

/// Root widget: Hebrew, right-to-left, Material 3 (PRD section 10, NFR-10).
class TaskFlowApp extends StatefulWidget {
  const TaskFlowApp({super.key, required this.prefs, this.auth, this.db, this.taskAi});

  final SharedPreferences prefs;
  final AuthService? auth;
  final FirebaseFirestore? db;
  final TaskAi? taskAi;

  @override
  State<TaskFlowApp> createState() => _TaskFlowAppState();
}

class _TaskFlowAppState extends State<TaskFlowApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final SessionController _session;

  @override
  void initState() {
    super.initState();
    _session = SessionController(
      prefs: widget.prefs,
      auth: widget.auth,
      db: widget.db,
      taskAi: widget.taskAi,
    )..addListener(_onSessionChanged);
  }

  /// On sign-in / sign-out, close any screen opened on top of the home route.
  void _onSessionChanged() => _navigatorKey.currentState?.popUntil((r) => r.isFirst);

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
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
      // The session's stores sit above the Navigator, so every pushed screen can reach them.
      builder: (context, child) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) {
          final session = _session.session;
          final tasks = _session.tasks;
          final sources = _session.sources;
          final ai = _session.ai;
          if (session == null || tasks == null || sources == null || ai == null) return child!;
          return SessionScope(
            session: session,
            signOut: _session.signOut,
            child: TaskStoreScope(
              store: tasks,
              child: SourceStoreScope(
                store: sources,
                child: AiScope(controller: ai, child: child!),
              ),
            ),
          );
        },
      ),
      home: AuthGate(controller: _session),
    );
  }
}
