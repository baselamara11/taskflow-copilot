import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/task.dart';
import 'task_repository.dart';

/// Keeps tasks on the device as JSON (demo mode and offline copy, PRD 11.1).
class LocalTaskRepository implements TaskRepository {
  LocalTaskRepository(this._prefs, {String namespace = 'demo'})
      : _key = 'tasks_$namespace';

  final SharedPreferences _prefs;
  final String _key;

  Map<String, Task> _read() {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      return {for (final m in list) m['id'] as String: Task.fromJson(m)};
    } on FormatException {
      return {};
    }
  }

  Future<void> _write(Map<String, Task> tasks) =>
      _prefs.setString(_key, jsonEncode(tasks.values.map((t) => t.toJson()).toList()));

  @override
  Future<List<Task>> loadTasks() async => _read().values.toList();

  @override
  Future<void> saveTask(Task task) => saveTasks([task]);

  @override
  Future<void> saveTasks(Iterable<Task> tasks) async {
    final all = _read();
    for (final t in tasks) {
      all[t.id] = t;
    }
    await _write(all);
  }

  @override
  Future<void> deleteTasks(Iterable<String> ids) async {
    final all = _read();
    for (final id in ids) {
      all.remove(id);
    }
    await _write(all);
  }

  @override
  Future<void> clear() => _prefs.remove(_key);
}
