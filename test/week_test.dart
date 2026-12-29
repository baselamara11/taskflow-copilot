import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/app.dart';
import 'package:taskflow_copilot/data/demo_data.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/logic/classifier.dart';
import 'package:taskflow_copilot/logic/week_plan.dart';
import 'package:taskflow_copilot/models/task.dart';
import 'package:taskflow_copilot/state/task_store.dart';
import 'package:taskflow_copilot/ui/format.dart';
import 'package:taskflow_copilot/ui/sources_screen.dart';
import 'package:taskflow_copilot/ui/task_details_screen.dart';
import 'package:taskflow_copilot/ui/week_screen.dart';

Task task(
  String id,
  DateTime? deadline, {
  double hours = 2,
  TaskStatus status = TaskStatus.manualRequired,
}) =>
    Task(
      id: id,
      sourceId: 'manual',
      sourceType: SourceType.manual,
      sourceName: 'הוספה ידנית',
      title: 'משימה $id',
      deadline: deadline,
      estimatedHours: hours,
      status: status,
    );

List<String> ids(DayPlan day) => [for (final t in day.tasks) t.id];

void main() {
  group('WeekPlan (FR-22)', () {
    final now = DateTime(2026, 12, 28, 15); // a Monday

    test('F9.1: seven days starting today, across the end of the year', () {
      final days = WeekPlan.of([], now).days.map((d) => d.date);
      expect(days, [
        for (var d = 28; d <= 31; d++) DateTime(2026, 12, d),
        for (var d = 1; d <= 3; d++) DateTime(2027, 1, d),
      ]);
    });

    test('F9.2: every task is on the day of its deadline, by time of day', () {
      final plan = WeekPlan.of([
        task('evening', DateTime(2026, 12, 28, 23, 59)),
        task('midnight', DateTime(2026, 12, 29)),
        task('morning', DateTime(2026, 12, 28, 8)),
      ], now);
      expect(ids(plan.days[0]), ['morning', 'evening']);
      expect(ids(plan.days[1]), ['midnight']);
    });

    test('F9.2: a deadline stored in UTC is on the local day', () {
      final plan = WeekPlan.of([task('a', DateTime(2026, 12, 29, 0, 30).toUtc())], now);
      expect(ids(plan.days[1]), ['a']);
    });

    test('F9.3: pages follow each other without a gap or an overlap', () {
      final tasks = [
        task('last', DateTime(2027, 1, 3, 23, 59)),
        task('next', DateTime(2027, 1, 4)),
        task('before', DateTime(2026, 12, 27, 23, 59)),
      ];
      List<String> onPage(int page) => WeekPlan.of(tasks, now, page: page).days.expand(ids).toList();
      expect(onPage(0), ['last']);
      expect(onPage(1), ['next']);
      expect(onPage(-1), ['before']);
    });

    test('F9.3: every day starts at midnight, also when the clock changes', () {
      // Israel changes the clock on 26 March and 31 October 2027.
      for (final start in [DateTime(2027, 3, 22), DateTime(2027, 10, 27)]) {
        final days = WeekPlan.of([], start).days;
        for (final (i, day) in days.indexed) {
          expect((day.date.hour, day.date.weekday), (0, (start.weekday - 1 + i) % 7 + 1));
        }
      }
    });

    test('F9.4: only open tasks count as work; more than 8 hours is a heavy day', () {
      final plan = WeekPlan.of([
        task('a', DateTime(2026, 12, 30, 10), hours: 6),
        task('b', DateTime(2026, 12, 30, 12), hours: 2.5),
        task('done', DateTime(2026, 12, 30, 9), hours: 20, status: TaskStatus.completed),
        task('eight', DateTime(2026, 12, 31, 9), hours: 8),
      ], now);
      expect(ids(plan.days[2]), ['done', 'a', 'b']);
      expect(plan.days[2].hours, 8.5);
      expect(plan.days[2].isHeavy, isTrue);
      expect(plan.days[3].isHeavy, isFalse);
      expect(plan.openCount, 3);
      expect(plan.hours, 16.5);
    });

    test('F9.4: the sample tasks add up to believable hours', () {
      const rules = RuleBasedClassifier();
      final plan = WeekPlan.of([
        for (final t in buildDemoTasks(now)) t.copyWith(estimatedHours: rules.classify(t.title, t.description).estimatedHours),
      ], now);
      // An email today, a meeting and a summary on Tuesday, an assignment on Wednesday, a lab report on Saturday.
      expect(plan.days.map((d) => d.hours), [1, 1 + 3, 6, 0, 0, 6, 0]);
      expect(plan.days.any((d) => d.isHeavy), isFalse);
    });

    test('F9.5: open tasks that are not in the coming days are counted, not lost', () {
      final plan = WeekPlan.of([
        task('late', DateTime(2026, 12, 27, 12)),
        task('late, done', DateTime(2026, 12, 27, 12), status: TaskStatus.completed),
        task('earlier today', DateTime(2026, 12, 28, 9)),
        task('no date', null),
      ], now);
      expect((plan.overdue, plan.undated), (1, 1));
      expect(ids(plan.days[0]), ['earlier today']);
    });
  });

  test('Hebrew labels for days, hours and counts', () {
    final sunday = DateTime(2027, 1, 3), saturday = DateTime(2027, 1, 2);
    expect((dayName(sunday), dayLetter(sunday)), ('ראשון', 'א׳'));
    expect((dayName(saturday), dayLetter(saturday)), ('שבת', 'ש׳'));
    expect([1.0, 2.0, 4.0, 1.5].map(workLabel),
        ['כשעת עבודה', 'כשעתיים עבודה', 'כ-4 שעות עבודה', 'כ-1.5 שעות עבודה']);
    expect([0, 1, 3].map(tasksLabel), ['אין משימות', 'משימה אחת', '3 משימות']);
  });

  group('S7 widget', () {
    /// Noon, [days] days from today. The screen reads the real clock.
    DateTime noon(int days) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day + days, 12);
    }

    Future<TaskStore> pump(WidgetTester tester, List<Task> tasks) async {
      SharedPreferences.setMockInitialValues({});
      final store = TaskStore(LocalTaskRepository(await SharedPreferences.getInstance()));
      await store.addTasks(tasks);
      await tester.pumpWidget(TaskStoreScope(
        store: store,
        child: const MaterialApp(
          home: Directionality(textDirection: TextDirection.rtl, child: WeekScreen()),
        ),
      ));
      return store;
    }

    testWidgets('F9.6: the arrows move by a week and "היום" returns', (tester) async {
      await pump(tester, [task('now', noon(3)), task('later', noon(9))]);
      expect(find.text('משימה now'), findsOneWidget);
      expect(find.text('משימה later'), findsNothing);
      expect(find.byKey(const Key('weekToday')), findsNothing);

      await tester.tap(find.byTooltip('השבוע הבא'));
      await tester.pumpAndSettle();
      expect(find.text('משימה now'), findsNothing);
      expect(find.text('משימה later'), findsOneWidget);

      await tester.tap(find.byKey(const Key('weekToday')));
      await tester.pumpAndSettle();
      expect(find.text('משימה now'), findsOneWidget);

      await tester.tap(find.byTooltip('השבוע הקודם'));
      await tester.pumpAndSettle();
      expect(find.text('אין הגשות פתוחות בימים האלה'), findsOneWidget);
    });

    testWidgets('F9.5: tasks outside the days are counted in a note', (tester) async {
      await pump(tester, [task('old', noon(-3)), task('x', noon(1))]);
      expect(find.text('במסך "משימות" יש עוד: משימה אחת שהמועד שלה עבר'), findsOneWidget);

      await pump(tester, [task('old', noon(-3)), task('older', noon(-9)), task('some day', null)]);
      expect(find.text('במסך "משימות" יש עוד: 2 משימות שהמועד שלהן עבר · משימה אחת ללא תאריך'), findsOneWidget);
    });

    testWidgets('F9.7: a tap on a task opens its details; done tasks stop counting', (tester) async {
      final store = await pump(tester, [task('x', noon(2), hours: 9)]);
      expect(find.text('משימה אחת להגשה · כ-9 שעות עבודה'), findsOneWidget);

      await tester.tap(find.text('משימה x'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskDetailsScreen), findsOneWidget);

      await store.changeStatus('x', TaskStatus.completed);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.text('משימה x'), findsOneWidget);
      expect(find.text('אין הגשות פתוחות בימים האלה'), findsOneWidget);
    });

    testWidgets('F9.8: a tap on a day button scrolls to that day', (tester) async {
      await pump(tester, [for (var d = 0; d < 7; d++) ...[task('$d-a', noon(d)), task('$d-b', noon(d))]]);
      final last = find.text('משימה 6-b');
      expect(tester.getTopLeft(last).dy, greaterThan(600), reason: 'starts below the screen');
      await tester.tap(find.byKey(const Key('weekDay6')));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(last).dy, lessThan(600));
    });

    testWidgets('NFR-9: a narrow phone with text at 200% shows everything without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, [
        task('ארוכה עם שם שממשיך לשורה שנייה ואפילו לשלישית', noon(0)),
        task('b', noon(1), status: TaskStatus.awaitingApproval, hours: 12),
        task('c', null),
      ]);
      expect(find.text('יום עמוס'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the Week tab opens S7, and "חברו מקור" still opens the Sources tab', (tester) async {
    SharedPreferences.setMockInitialValues({'demo_mode': true});
    await tester.pumpWidget(TaskFlowApp(prefs: await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('שבוע'));
    await tester.pumpAndSettle();
    expect(find.byType(WeekScreen), findsOneWidget);

    await tester.tap(find.text('משימות'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('חברו מקור'));
    await tester.pumpAndSettle();
    expect(find.byType(SourcesScreen), findsOneWidget);
  });
}
