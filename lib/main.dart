import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/local_task_repository.dart';
import 'data/source_repository.dart';
import 'state/source_store.dart';
import 'state/task_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final store = TaskStore(LocalTaskRepository(prefs));
  final sources = SourceStore(LocalSourceRepository(prefs), store);
  await Future.wait([store.load(), sources.load()]);
  runApp(TaskFlowApp(store: store, sources: sources));
}
