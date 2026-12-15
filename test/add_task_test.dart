import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/logic/task_validators.dart';
import 'package:taskflow_copilot/state/task_store.dart';
import 'package:taskflow_copilot/ui/add_task_screen.dart';

void main() {
  group('TaskValidators', () {
    final now = DateTime(2026, 12, 14, 12);

    test('title is required and limited in length', () {
      expect(TaskValidators.title(''), isNotNull);
      expect(TaskValidators.title('   '), isNotNull);
      expect(TaskValidators.title('a' * 121), isNotNull);
      expect(TaskValidators.title('דוח מעבדה'), isNull);
    });

    test('deadline is required and must be in the future', () {
      expect(TaskValidators.deadline(null, now), 'יש לבחור דד-ליין כדי לשמור');
      expect(TaskValidators.deadline(now.subtract(const Duration(hours: 1)), now), isNotNull);
      expect(TaskValidators.deadline(now.add(const Duration(days: 1)), now), isNull);
    });

    test('description is optional', () {
      expect(TaskValidators.description(''), isNull);
      expect(TaskValidators.description(null), isNull);
    });
  });

  // US-11: saving without a deadline shows an error next to the field and saves nothing.
  testWidgets('US-11: save without deadline shows error and does not save', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = TaskStore(LocalTaskRepository(await SharedPreferences.getInstance()));

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: TaskStoreScope(store: store, child: const AddTaskScreen()),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField).first, 'דוח מעבדה בפיזיקה');
    await tester.tap(find.byKey(const Key('saveTask')));
    await tester.pumpAndSettle();

    expect(find.text('יש לבחור דד-ליין כדי לשמור'), findsOneWidget);
    expect(store.tasks, isEmpty);
  });
}
