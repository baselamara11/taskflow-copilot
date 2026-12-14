import 'package:flutter/widgets.dart';

import '../data/task_repository.dart';
import '../logic/task_pipeline.dart';
import '../logic/task_state_machine.dart';
import '../models/task.dart';

/// Holds the user's tasks in memory and writes every change through the
/// repository. All status changes go through [TaskStateMachine].
class TaskStore extends ChangeNotifier {
  TaskStore(this._repository, {TaskPipeline? pipeline}) : _pipeline = pipeline ?? const TaskPipeline();

  final TaskRepository _repository;

  /// Classifies every task that arrives in status "detected" (FR-8).
  final TaskPipeline _pipeline;

  final Map<String, Task> _tasks = {};
  bool _loading = false;

  bool get isLoading => _loading;

  List<Task> get tasks => List.unmodifiable(_tasks.values);

  Task? byId(String id) => _tasks[id];

  Future<void> load() async {
    _loading = true;
    notifyListeners();
    try {
      final loaded = await _repository.loadTasks();
      _tasks
        ..clear()
        ..addEntries(loaded.map((t) => MapEntry(t.id, t)));
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Adds a new task; it is classified on the way in.
  Future<void> addTask(Task task) async {
    final processed = _pipeline.process(task);
    _tasks[processed.id] = processed;
    notifyListeners();
    await _repository.saveTask(processed);
  }

  /// Adds several new tasks at once (demo data, bulk entry).
  Future<void> addTasks(List<Task> tasks) async {
    final processed = tasks.map(_pipeline.process).toList();
    for (final t in processed) {
      _tasks[t.id] = t;
    }
    notifyListeners();
    await _repository.saveTasks(processed);
  }

  /// FR-14: one-tap change of the classification. The user's choice always
  /// wins and is never replaced by the next sync.
  Future<Task> setCategory(String id, TaskCategory category) async {
    final task = _tasks[id];
    if (task == null) throw StateError('Unknown task $id');
    var next = task.copyWith(category: category, userOverride: true, needsReview: false);
    if (category == TaskCategory.manual &&
        TaskStateMachine.canTransition(next.status, TaskStatus.manualRequired)) {
      next = TaskStateMachine.transition(next, TaskStatus.manualRequired);
    }
    _tasks[id] = next;
    notifyListeners();
    await _repository.saveTask(next);
    return next;
  }

  /// FR-9: the user corrects complexity and / or estimated hours.
  Future<void> setEstimates(String id, {int? complexity, double? hours}) async {
    final task = _tasks[id];
    if (task == null) return;
    await updateTask(task.copyWith(complexity: complexity, estimatedHours: hours, userOverride: true));
  }

  /// Saves edits that do not change the status (title, complexity, ...).
  Future<void> updateTask(Task task) async {
    final current = _tasks[task.id];
    if (current != null && current.status != task.status) {
      throw StateError('Use changeStatus() to change a task status');
    }
    _tasks[task.id] = task;
    notifyListeners();
    await _repository.saveTask(task);
  }

  /// Moves a task to [to]; throws [InvalidTransitionException] if PRD 9.3 forbids it.
  Future<Task> changeStatus(String id, TaskStatus to) async {
    final task = _tasks[id];
    if (task == null) throw StateError('Unknown task $id');
    final next = TaskStateMachine.transition(task, to);
    _tasks[id] = next;
    notifyListeners();
    await _repository.saveTask(next);
    return next;
  }

  /// Writes the result of an import. Status changes inside it were already
  /// validated by the state machine (see TaskMerger.applyChanges).
  Future<void> saveImported(List<Task> imported) async {
    if (imported.isEmpty) return;
    imported = imported.map(_pipeline.process).toList();
    for (final t in imported) {
      _tasks[t.id] = t;
    }
    notifyListeners();
    await _repository.saveTasks(imported);
  }

  Future<void> deleteTasks(Iterable<String> ids) async {
    final list = ids.toList();
    for (final id in list) {
      _tasks.remove(id);
    }
    notifyListeners();
    await _repository.deleteTasks(list);
  }
}

/// Makes the [TaskStore] available to every screen below it.
class TaskStoreScope extends InheritedNotifier<TaskStore> {
  const TaskStoreScope({super.key, required TaskStore store, required super.child})
      : super(notifier: store);

  static TaskStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<TaskStoreScope>();
    assert(scope != null, 'No TaskStoreScope above this widget');
    return scope!.notifier!;
  }
}
