import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' hide Source;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/firestore_repositories.dart';
import '../data/local_task_repository.dart';
import '../data/source_repository.dart';
import '../services/auth_service.dart';
import 'source_store.dart';
import 'task_store.dart';

/// Owns the current session and its stores: Firestore storage for a
/// signed-in user, device storage for demo mode. It lives above the
/// Navigator, so every screen (including pushed ones) sees the same stores.
class SessionController extends ChangeNotifier {
  SessionController({required this.prefs, this.auth, this.db}) {
    if (prefs.getBool(demoFlag) ?? false) {
      _open(const AppSession.demo());
    }
    _sub = auth?.sessions().listen((s) {
      if (s != null) {
        _open(s);
      } else if (_session != null && !_session!.isDemo) {
        _close();
      }
    });
  }

  static const String demoFlag = 'demo_mode';

  final SharedPreferences prefs;

  /// Null when Firebase is not configured: only demo mode is offered.
  final AuthService? auth;
  final FirebaseFirestore? db;

  StreamSubscription<AppSession?>? _sub;
  AppSession? _session;
  TaskStore? _tasks;
  SourceStore? _sources;
  bool _opening = false;

  AppSession? get session => _session;
  TaskStore? get tasks => _tasks;
  SourceStore? get sources => _sources;
  bool get isOpening => _opening;

  Future<void> enterDemo() async {
    await prefs.setBool(demoFlag, true);
    await _open(const AppSession.demo());
  }

  Future<void> signOut() async {
    if (_session?.isDemo ?? false) {
      await prefs.remove(demoFlag);
      _close();
    } else {
      await auth?.signOut(); // the auth stream closes the session
    }
  }

  Future<void> _open(AppSession session) async {
    if (_session != null && _session!.uid == session.uid && _session!.isDemo == session.isDemo) return;
    _opening = true;
    notifyListeners();
    final cloud = !session.isDemo && db != null;
    final tasks = TaskStore(cloud ? FirestoreTaskRepository(db!, session.uid!) : LocalTaskRepository(prefs));
    final sources = SourceStore(
      cloud ? FirestoreSourceRepository(db!, session.uid!) : LocalSourceRepository(prefs),
      tasks,
    );
    await Future.wait([tasks.load(), sources.load()]);
    _disposeStores();
    _session = session;
    _tasks = tasks;
    _sources = sources;
    _opening = false;
    notifyListeners();
  }

  void _close() {
    _disposeStores();
    _session = null;
    notifyListeners();
  }

  void _disposeStores() {
    _tasks?.dispose();
    _sources?.dispose();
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
