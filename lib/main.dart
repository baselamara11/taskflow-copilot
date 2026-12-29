import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'logic/task_ai.dart';
import 'services/auth_service.dart';
import 'services/gemini.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  AuthService? auth;
  FirebaseFirestore? db;
  TaskAi? taskAi;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    db = FirebaseFirestore.instance
      // Phones keep a local copy by default; a browser does so only when asked (NFR-15).
      ..settings = const Settings(
        persistenceEnabled: true,
        webPersistentTabManager: WebPersistentMultipleTabManager(),
      );
    auth = AuthService(db: db);
    taskAi = Gemini.connect();
  } catch (e) {
    // Firebase not configured or unreachable: the app still runs in demo mode.
    debugPrint('Firebase unavailable, demo mode only: $e');
  }

  runApp(TaskFlowApp(prefs: prefs, auth: auth, db: db, taskAi: taskAi));
}
