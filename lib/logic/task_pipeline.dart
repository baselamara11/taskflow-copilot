import '../models/task.dart';
import 'classifier.dart';
import 'draft_generator.dart';
import 'task_state_machine.dart';

/// What happens to a task in status "detected" (PRD 9.2 flow, diagram 2):
/// classify it (unless the user already decided), then move it on.
class TaskPipeline {
  const TaskPipeline({this.classifier = const RuleBasedClassifier()});

  final TaskClassifier classifier;

  /// Returns the processed task, or the same instance when there is nothing to do.
  Task process(Task task) {
    if (task.status != TaskStatus.detected) return task;
    if (task.userOverride) return _moveOn(task);
    final result = classifier.classify(task.title, task.description);
    return _moveOn(_classified(task, result, byRules: classifier is RuleBasedClassifier));
  }

  /// Replaces the classification by the rules with the AI's: back to "detected"
  /// (the re-classification arrow of PRD 9.3), and on from there as usual.
  Task reclassify(Task task, ClassificationResult result) {
    final detected = TaskStateMachine.transition(task.copyWith(draft: null), TaskStatus.detected);
    return _moveOn(_classified(detected, result, byRules: false));
  }

  static Task _classified(Task task, ClassificationResult r, {required bool byRules}) => task.copyWith(
        category: r.category,
        complexity: r.complexity,
        estimatedHours: r.estimatedHours,
        confidence: r.confidence,
        reason: r.reason,
        needsReview: r.needsReview,
        ruleBased: byRules,
      );

  static Task _moveOn(Task next) {
    // Manual (or low confidence, already folded into the category) -> "manual required".
    if (next.category != TaskCategory.preparable) {
      return TaskStateMachine.transition(next, TaskStatus.manualRequired);
    }

    // PRD 9.3 row 1: preparable with confidence >= 0.6 -> a prep output is created -> "draft ready".
    // Overdue tasks get no automatic draft (PRD 9.2 edge cases).
    if (next.deadline != null && next.deadline!.isBefore(DateTime.now())) {
      return TaskStateMachine.transition(next, TaskStatus.manualRequired);
    }
    final draft = DraftGenerator.build(next, DraftGenerator.defaultKind(next));
    return TaskStateMachine.transition(next.copyWith(draft: draft), TaskStatus.draftReady);
  }
}
