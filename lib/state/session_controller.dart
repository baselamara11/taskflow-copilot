import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' hide Source;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/firestore_repositories.dart';
import '../data/local_task_repository.dart';
import '../data/source_repository.dart';
import '../logic/task_ai.dart';
import '../services/auth_service.dart';
import 'ai_controller.dart';
import 'source_store.dart';
import 'task_store.dart';

/// Owns the current session and its stores: Firestore storage for a
/// signed-in user, device storage for demo mode. It lives above the
/// Navigator, so every screen (including pushed ones) sees the same stores.
class SessionController extends ChangeNotifier {
  SessionController({required this.prefs, this.auth, this.db, this.taskAi}) {
    if (prefs.getBool(demoFlag) ?? false) {
      _open(const AppSession.demo());
    }
    _sub = auth?.sessions().listen((s) {
      if (s != null) {
        _open(s);
        return;
      }
      final current = _failed ?? _session;
      if (current != null && !current.isDemo) _close();
    });
  }

  static const String demoFlag = 'demo_mode';

  /// NFR-17: stop waiting for the session's data after 30 seconds.
  static const Duration loadTimeout = Duration(seconds: 30);

  final SharedPreferences prefs;

  /// Null when Firebase is not configured: only demo mode is offered.
  final AuthService? auth;
  final FirebaseFirestore? db;

  /// Null when this build has no AI set up.
  final TaskAi? taskAi;

  StreamSubscription<AppSession?>? _sub;
  AppSession? _session;
  AppSession? _failed;
  TaskStore? _tasks;
  SourceStore? _sources;
  AiController? _ai;
  bool _opening = false;

  AppSession? get session => _session;

  /// The session whose data could not be loaded, until [retry] or [signOut]. Null when all is well.
  AppSession? get failedSession => _failed;
  TaskStore? get tasks => _tasks;
  SourceStore? get sources => _sources;
  AiController? get ai => _ai;
  bool get isOpening => _opening;

  Future<void> enterDemo() async {
    await prefs.setBool(demoFlag, true);
    await _open(const AppSession.demo());
  }

  /// Loads the data again after a failure.
  Future<void> retry() async {
    final session = _failed;
    if (session != null) await _open(session);
  }

  Future<void> signOut() async {
    if ((_failed ?? _session)?.isDemo ?? false) {
      await prefs.remove(demoFlag);
      _close();
    } else {
      await auth?.signOut(); // the auth stream closes the session
    }
  }

  Future<void> _open(AppSession session) async {
    if (_session != null && _session!.uid == session.uid && _session!.isDemo == session.isDemo) return;
    _opening = true;
    _failed = null;
    notifyListeners();
    final cloud = !session.isDemo && db != null;
    final tasks = TaskStore(cloud ? FirestoreTaskRepository(db!, session.uid!) : LocalTaskRepository(prefs));
    final sources = SourceStore(
      cloud ? FirestoreSourceRepository(db!, session.uid!) : LocalSourceRepository(prefs),
      tasks,
    );
    try {
      await Future.wait([tasks.load(), sources.load()]).timeout(loadTimeout);
    } catch (e) {
      debugPrint('Could not load the session data: $e');
      _failed = session;
      _opening = false;
      notifyListeners();
      return;
    }
    _disposeStores();
    _session = session;
    _tasks = tasks;
    _sources = sources;
    // Agreement and daily limit belong to the user, also on a shared device.
    _ai = AiController(prefs: prefs, tasks: tasks, user: session.uid ?? 'demo', ai: taskAi);
    _opening = false;
    notifyListeners();
    unawaited(_ai!.classifyWaiting(again: true));
  }

  void _close() {
    _disposeStores();
    _session = null;
    _failed = null;
    notifyListeners();
  }

  void _disposeStores() {
    _ai?.dispose();
    _tasks?.dispose();
    _sources?.dispose();
    _ai = null;
    _tasks = null;
    _sources = null;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _disposeStores();
    super.dispose();
  }
}
