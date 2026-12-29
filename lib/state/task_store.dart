import 'package:flutter/widgets.dart';

import '../data/task_repository.dart';
import '../logic/classifier.dart';
import '../logic/draft_generator.dart';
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

  /// Prep outputs being written right now, by task id.
  final Map<String, Future<Task>> _generating = {};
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

  /// Replaces the rules' classification of the tasks in [sent] with the AI's
  /// [results] (by task id). A task that changed after it was sent keeps what it
  /// has: what the user does always wins (FR-14).
  Future<void> applyClassification(List<Task> sent, Map<String, ClassificationResult> results) async {
    final changed = <Task>[];
    for (final task in sent) {
      final result = results[task.id];
      final current = _tasks[task.id];
      if (result == null || current == null || !current.updatedAt.isAtSameMomentAs(task.updatedAt)) continue;
      changed.add(_pipeline.reclassify(current, result));
    }
    if (changed.isEmpty) return;
    for (final t in changed) {
      _tasks[t.id] = t;
    }
    notifyListeners();
    await _repository.saveTasks(changed);
  }

  /// FR-14: one-tap change of the classification. The user's choice always
  /// wins and is never replaced by the next sync.
  Future<Task> setCategory(String id, TaskCategory category) async {
    final task = _tasks[id];
    if (task == null) throw StateError('Unknown task $id');
    var next = task.copyWith(category: category, userOverride: true, needsReview: false);
    if (category == TaskCategory.manual &&
        TaskStateMachine.canTransition(next.status, TaskStatus.manualRequired)) {
      // PRD 9.3: "draft ready" -> "manual required" when the classification changes.
      next = TaskStateMachine.transition(next.copyWith(draft: null), TaskStatus.manualRequired);
    } else if (category == TaskCategory.preparable &&
        TaskStateMachine.canTransition(next.status, TaskStatus.draftReady)) {
      // PRD 9.3: "manual required" -> "draft ready" once a prep output is created.
      final draft = DraftGenerator.build(next, DraftGenerator.defaultKind(next));
      next = TaskStateMachine.transition(next.copyWith(draft: draft), TaskStatus.draftReady);
    }
    _tasks[id] = next;
    notifyListeners();
    await _repository.saveTask(next);
    return next;
  }

  // ---- Prep outputs and human review (FR-11 – FR-13) ----

  /// Creates or regenerates the prep output of [kind]. From "awaiting approval"
  /// this is the "regenerate" arrow back to "draft ready" (PRD 9.3).
  ///
  /// One request at a time for each task: a second call gets the first one's result (PRD 9.2).
  Future<Task> generateDraft(String id, DraftKind kind, {DraftGenerator generator = const DraftGenerator()}) =>
      _generating[id] ??= _generateDraft(id, kind, generator).whenComplete(() {
        _generating.remove(id);
      });

  Future<Task> _generateDraft(String id, DraftKind kind, DraftGenerator generator) async {
    final task = _tasks[id];
    if (task == null) throw StateError('Unknown task $id');
    final draft = await generator.generate(task, kind);
    final current = _tasks[id];
    // Deleted, closed or classified differently while it was being written: the user's decision stays.
    if (current == null || !current.isOpen || current.category != task.category) return current ?? task;
    var next = current.copyWith(draft: draft);
    if (current.status != TaskStatus.draftReady) {
      next = TaskStateMachine.transition(next, TaskStatus.draftReady);
    }
    _tasks[id] = next;
    notifyListeners();
    await _repository.saveTask(next);
    return next;
  }

  /// Saves edits to the draft text or the ticked verify points (no status change).
  Future<void> saveDraftEdits(String id, {String? content, List<bool>? verified}) async {
    final task = _tasks[id];
    if (task?.draft == null) return;
    await updateTask(task!.copyWith(draft: task.draft!.copyWith(content: content, verified: verified)));
  }

  /// US-6: approve (with or without edits) -> "awaiting approval"; the "not approved" label goes away.
  Future<void> approveDraft(String id, {String? content}) async {
    final task = _tasks[id];
    if (task?.draft == null) throw StateError('No draft to approve');
    final approved = task!.copyWith(draft: task.draft!.copyWith(content: content, approved: true));
    final next = TaskStateMachine.transition(approved, TaskStatus.awaitingApproval);
    _tasks[id] = next;
    notifyListeners();
    await _repository.saveTask(next);
  }

  /// Reject the draft -> "manual required"; the draft is discarded.
  Future<void> rejectDraft(String id) async {
    final task = _tasks[id];
    if (task == null) throw StateError('Unknown task $id');
    final next = TaskStateMachine.transition(task.copyWith(draft: null), TaskStatus.manualRequired);
    _tasks[id] = next;
    notifyListeners();
    await _repository.saveTask(next);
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
