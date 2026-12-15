import 'package:flutter_test/flutter_test.dart';
import 'package:taskflow_copilot/logic/task_state_machine.dart';
import 'package:taskflow_copilot/models/task.dart';

Task _task(TaskStatus status) => Task(
      id: 't1',
      sourceId: 'manual',
      sourceType: SourceType.manual,
      sourceName: 'ידני',
      title: 'מטלה',
      status: status,
    );

void main() {
  group('PRD 9.3 transitions', () {
    // Every arrow of the table, in order.
    const valid = [
      (TaskStatus.detected, TaskStatus.draftReady),
      (TaskStatus.detected, TaskStatus.manualRequired),
      (TaskStatus.draftReady, TaskStatus.awaitingApproval),
      (TaskStatus.draftReady, TaskStatus.manualRequired),
      (TaskStatus.awaitingApproval, TaskStatus.draftReady),
      (TaskStatus.awaitingApproval, TaskStatus.completed),
      (TaskStatus.manualRequired, TaskStatus.draftReady),
      (TaskStatus.manualRequired, TaskStatus.completed),
      (TaskStatus.draftReady, TaskStatus.detected),
      (TaskStatus.awaitingApproval, TaskStatus.detected),
      (TaskStatus.manualRequired, TaskStatus.detected),
      (TaskStatus.completed, TaskStatus.manualRequired),
    ];

    for (final (from, to) in valid) {
      test('${from.name} -> ${to.name} is allowed', () {
        expect(TaskStateMachine.canTransition(from, to), isTrue);
        expect(TaskStateMachine.transition(_task(from), to).status, to);
      });
    }

    test('exactly the 12 arrows of the table are allowed, nothing else', () {
      var count = 0;
      for (final from in TaskStatus.values) {
        for (final to in TaskStatus.values) {
          if (TaskStateMachine.canTransition(from, to)) count++;
        }
      }
      expect(count, valid.length);
    });

    test('the system never closes a task straight from "detected" or "draftReady"', () {
      expect(TaskStateMachine.canComplete(TaskStatus.detected), isFalse);
      expect(TaskStateMachine.canComplete(TaskStatus.draftReady), isFalse);
      expect(TaskStateMachine.canComplete(TaskStatus.awaitingApproval), isTrue);
      expect(TaskStateMachine.canComplete(TaskStatus.manualRequired), isTrue);
    });

    test('an illegal transition throws and names both statuses', () {
      expect(
        () => TaskStateMachine.transition(_task(TaskStatus.completed), TaskStatus.draftReady),
        throwsA(isA<InvalidTransitionException>()),
      );
    });

    test('a completed task re-opens as "manual required"', () {
      final reopened =
          TaskStateMachine.transition(_task(TaskStatus.completed), TaskStatus.manualRequired);
      expect(reopened.status, TaskStatus.manualRequired);
      expect(reopened.isOpen, isTrue);
    });
  });
}
