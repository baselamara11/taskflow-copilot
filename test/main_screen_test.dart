import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/data/source_repository.dart';
import 'package:taskflow_copilot/logic/task_filter.dart';
import 'package:taskflow_copilot/logic/urgency.dart';
import 'package:taskflow_copilot/models/task.dart';
import 'package:taskflow_copilot/state/source_store.dart';
import 'package:taskflow_copilot/state/task_store.dart';
import 'package:taskflow_copilot/ui/main_screen.dart';
import 'package:taskflow_copilot/ui/widgets/task_card.dart';

final now = DateTime(2026, 12, 14, 12);

Task task(
  String id, {
  String title = 'משימה',
  String description = '',
  Duration? left = const Duration(hours: 48),
  int complexity = 3,
  double hours = 2,
  TaskStatus status = TaskStatus.manualRequired,
  TaskCategory? category,
  String sourceId = 'manual',
}) =>
    Task(
      id: id,
      sourceId: sourceId,
      sourceType: SourceType.manual,
      sourceName: sourceId,
      title: title,
      description: description,
      deadline: left == null ? null : now.add(left),
      complexity: complexity,
      estimatedHours: hours,
      status: status,
      category: category,
    );

void main() {
  group('Urgency (PRD 8.1)', () {
    test('PRD example: 6 h of work, complexity 4, draft ready, 48 h left = 35', () {
      final t = task('a', hours: 6, complexity: 4, status: TaskStatus.draftReady);
      expect(Urgency.score(t, now), 35);
    });

    test('capped at 100 and T never below 1 hour', () {
      final t = task('a', hours: 20, complexity: 5, left: const Duration(minutes: 10));
      expect(Urgency.score(t, now), 100);
    });

    test('status factor follows the PRD table', () {
      expect(Urgency.statusFactor(TaskStatus.manualRequired), 1.0);
      expect(Urgency.statusFactor(TaskStatus.awaitingApproval), 0.7);
      expect(Urgency.statusFactor(TaskStatus.draftReady), 0.5);
      expect(Urgency.statusFactor(TaskStatus.detected), 0.3);
    });

    test('completed tasks and tasks without a deadline score 0', () {
      expect(Urgency.score(task('a', status: TaskStatus.completed), now), 0);
      expect(Urgency.score(task('a', left: null), now), 0);
    });

    test('US-3: the task with score 80 is listed before the one with 35', () {
      final low = task('low', hours: 6, complexity: 4, status: TaskStatus.draftReady); // 35
      final high = task('high', hours: 8, complexity: 4, left: const Duration(hours: 24)); // 80
      expect(Urgency.score(high, now), 80);
      expect(Urgency.sort([low, high], now).map((t) => t.id), ['high', 'low']);
    });

    test('a short task gets more urgent in its last 48 hours', () {
      Task email(double hoursLeft) => task('email', hours: 1, complexity: 1, status: TaskStatus.draftReady,
          left: Duration(minutes: (hoursLeft * 60).round()));
      // 48, 24, 6 and 2 hours before are the reminder levels of a simple task (PRD 8.2).
      expect([72, 48, 24, 6, 2].map((h) => Urgency.score(email(h.toDouble()), now)), [13, 14, 40, 66, 90]);
      expect(Urgency.score(email(-24), now), 100, reason: 'overdue');

      final project = task('project', hours: 10, complexity: 5, left: const Duration(days: 7), status: TaskStatus.draftReady);
      final assignment = task('assignment', hours: 6, complexity: 4, left: const Duration(hours: 24), status: TaskStatus.draftReady);
      expect(Urgency.sort([project, email(6)], now).first.id, 'email', reason: 'tonight comes before next week');
      expect(Urgency.sort([email(23), assignment], now).first.id, 'assignment', reason: 'due together: more work comes first');
    });
  });

  group('TaskFilter (FR-21)', () {
    final tasks = [
      for (var i = 0; i < 7; i++) task('m$i', title: 'ידנית $i'),
      for (var i = 0; i < 3; i++) task('w$i', status: TaskStatus.awaitingApproval, sourceId: 'lms'),
    ];

    test('US-12: 10 tasks, 3 awaiting approval -> the filter shows exactly 3', () {
      expect(const TaskFilter(status: TaskStatus.awaitingApproval).apply(tasks).length, 3);
    });

    test('filter by source and by category', () {
      expect(const TaskFilter(sourceId: 'lms').apply(tasks).length, 3);
      final classified = [task('p', category: TaskCategory.preparable), task('u')];
      expect(const TaskFilter(category: CategoryFilter.preparable).apply(classified).single.id, 'p');
      expect(const TaskFilter(category: CategoryFilter.unclassified).apply(classified).single.id, 'u');
    });

    test('search matches title or description, case-insensitive', () {
      final list = [task('a', title: 'Lab report'), task('b', description: 'עץ AVL'), task('c')];
      expect(const TaskFilter(query: 'LAB').apply(list).single.id, 'a');
      expect(const TaskFilter(query: 'avl').apply(list).single.id, 'b');
    });

    test('completed tasks are hidden unless the "completed" status is chosen', () {
      final list = [task('a'), task('done', status: TaskStatus.completed)];
      expect(TaskFilter.none.apply(list).single.id, 'a');
      expect(const TaskFilter(status: TaskStatus.completed).apply(list).single.id, 'done');
    });

    test('counters: urgent = due within 72 h, plus awaiting and manual', () {
      final c = TaskCounters.of([
        task('soon', left: const Duration(hours: 10)),
        task('later', left: const Duration(days: 6)),
        task('late', left: const Duration(hours: -2)),
        task('wait', status: TaskStatus.awaitingApproval, left: const Duration(days: 4)),
      ], now);
      expect(c.urgent, 1);
      expect(c.awaiting, 1);
      expect(c.manual, 3);
    });

    test('F1.4: the urgent filter keeps exactly the tasks the urgent counter counts', () {
      final list = [
        task('soon', left: const Duration(hours: 10)),
        task('edge', left: const Duration(hours: 72)),
        task('later', left: const Duration(hours: 73)),
        task('late', left: const Duration(hours: -2)),
        task('undated', left: null),
        task('done', left: const Duration(hours: 10), status: TaskStatus.completed),
      ];
      const filter = TaskFilter(urgentOnly: true);
      expect(filter.isActive, isTrue);
      expect(filter.apply(list, now: now).map((t) => t.id), ['soon', 'edge']);
      expect(TaskCounters.of(list, now).urgent, 2);
    });
  });

  group('S3 widget', () {
    Future<TaskStore> pump(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = TaskStore(LocalTaskRepository(prefs));
      final sources = SourceStore(LocalSourceRepository(prefs), store);
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: TaskStoreScope(
            store: store,
            child: SourceStoreScope(store: sources, child: const MainScreen()),
          ),
        ),
      ));
      return store;
    }

    testWidgets('empty state offers demo tasks, which then appear sorted', (tester) async {
      final store = await pump(tester);
      expect(find.text('עדיין אין משימות'), findsOneWidget);
      await tester.tap(find.byKey(const Key('loadDemo')));
      await tester.pumpAndSettle();
      expect(store.tasks, isNotEmpty);
      expect(find.byType(TaskCard), findsWidgets);
      final list = find.byType(Scrollable).first; // the vertical list, not the filter row
      await tester.scrollUntilVisible(find.text('עבר המועד (1)'), 300, scrollable: list);
      expect(find.text('עבר המועד (1)'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('ללא תאריך (1)'), 300, scrollable: list);
      expect(find.text('ללא תאריך (1)'), findsOneWidget);
    });

    testWidgets('NFR-9: with text at 200% the word in the urgency box is not broken in two', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SizedBox(width: 360, child: TaskCard(task: task('a'), now: now))),
      ));
      final word = tester.renderObject<RenderParagraph>(find.text('דחיפות'));
      expect(word.size.width, greaterThanOrEqualTo(word.getMaxIntrinsicWidth(double.infinity)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('swipe marks a manual task as done', (tester) async {
      final store = await pump(tester);
      await store.addTask(task('x', title: 'להחליף כרטיס', left: const Duration(days: 30)));
      await tester.pumpAndSettle();
      await tester.drag(find.text('להחליף כרטיס'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(store.byId('x')!.status, TaskStatus.completed);
    });

    testWidgets('swipe on a task with an unreviewed draft is refused with an explanation', (tester) async {
      final store = await pump(tester);
      await store.addTask(task('d', title: 'טיוטה', status: TaskStatus.draftReady, left: const Duration(days: 30)));
      await tester.pumpAndSettle();
      await tester.drag(find.text('טיוטה'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(store.byId('d')!.status, TaskStatus.draftReady);
      expect(find.textContaining('אשרו או דחו'), findsOneWidget);
    });

    /// One manual task due in 10 days and one awaiting approval due in 10 hours.
    /// The screen reads the real clock, so the deadlines are relative to it.
    Future<void> addFarAndSoon(WidgetTester tester, TaskStore store) async {
      final real = DateTime.now();
      await store.addTasks([
        task('far', title: 'רחוקה').copyWith(deadline: real.add(const Duration(days: 10))),
        task('soon', title: 'קרובה', status: TaskStatus.awaitingApproval)
            .copyWith(deadline: real.add(const Duration(hours: 10))),
      ]);
      await tester.pumpAndSettle();
      expect(find.byType(TaskCard), findsNWidgets(2));
    }

    testWidgets('F1.4: the urgent counter shows only urgent tasks; a second tap shows all', (tester) async {
      await addFarAndSoon(tester, await pump(tester));

      await tester.tap(find.text('דחופות'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskCard), findsOneWidget);
      expect(find.text('קרובה'), findsOneWidget);

      await tester.tap(find.text('דחופות'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskCard), findsNWidgets(2));
    });

    testWidgets('F1.4: tapping another counter replaces the urgent filter', (tester) async {
      await addFarAndSoon(tester, await pump(tester));

      await tester.tap(find.text('דחופות'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ידניות'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskCard), findsOneWidget);
      expect(find.text('רחוקה'), findsOneWidget);
    });

    testWidgets('F1.5: the first entry of a filter menu clears that filter', (tester) async {
      await addFarAndSoon(tester, await pump(tester));

      Future<void> choose(String entry) async {
        await tester.tap(find.byTooltip('סינון לפי סטטוס'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(entry).last); // the menu lies above the cards
        await tester.pumpAndSettle();
      }

      await choose(TaskStatus.awaitingApproval.label);
      expect(find.byType(TaskCard), findsOneWidget);
      await choose('כל הסטטוס');
      expect(find.byType(TaskCard), findsNWidgets(2));
    });
  });
}
