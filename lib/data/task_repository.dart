import '../models/task.dart';

/// Storage abstraction for tasks. The UI and logic never talk to a database
/// directly, so a local store (demo / offline) and a cloud store can be swapped.
abstract class TaskRepository {
  Future<List<Task>> loadTasks();

  Future<void> saveTask(Task task);

  Future<void> saveTasks(Iterable<Task> tasks);

  Future<void> deleteTasks(Iterable<String> ids);

  /// Removes every task of this user (used by "delete account" and demo reset).
  Future<void> clear();
}
