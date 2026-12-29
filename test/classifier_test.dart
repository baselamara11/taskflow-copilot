import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/data/source_repository.dart';
import 'package:taskflow_copilot/logic/classifier.dart';
import 'package:taskflow_copilot/models/task.dart';
import 'package:taskflow_copilot/state/source_store.dart';
import 'package:taskflow_copilot/state/task_store.dart';
import 'package:taskflow_copilot/ui/task_details_screen.dart';

Task newTask(String title, {String description = ''}) => Task(
      id: Task.newId(),
      sourceId: 'manual',
      sourceType: SourceType.manual,
      sourceName: 'ידני',
      title: title,
      description: description,
      deadline: DateTime.now().add(const Duration(days: 3)),
    );

void main() {
  const c = RuleBasedClassifier();

  group('RuleBasedClassifier (FR-8, FR-9, FR-10)', () {
    test('written assignment with a description -> preparable, confident', () {
      final r = c.classify('מטלה 3 — מבני נתונים', 'מימוש עץ AVL. יש להגיש קוד ודוח של 3 עמודים.');
      expect(r.category, TaskCategory.preparable);
      expect(r.confidence, greaterThanOrEqualTo(0.6));
      expect(r.needsReview, isFalse);
      expect(r.complexity, 4);
      expect(r.estimatedHours, 6, reason: 'the example of PRD 8.1: complexity 4 is 6 hours of work');
    });

    test('FR-9: the first known word of the title decides the hours, not what the task is about', () {
      const long = 'שורה ארוכה עם הסבר נוסף. ';
      for (final (title, description, complexity, hours) in [
        ('מייל למרצה — בקשת הארכה', 'לשלוח מייל עם בקשה להארכה במטלה 4', 1, 1),
        ('פגישת הנחיה עם המרצה', 'פגישה בזום על התקדמות הפרויקט', 1, 1),
        ('מייל על הפרויקט', '', 1, 1),
        ('הכנה לבוחן אמצע', 'בוחן בכיתה על פרקים 1-4', 3, 3),
        ('דוח מעבדה בפיזיקה', '', 4, 6),
        ('עבודה סמינריונית — הצעת מחקר', '', 5, 10),
        ('תור לרופא שיניים', 'להביא צילומים מהטיפול הקודם', 2, 2),
        ('עדכון קורות חיים', 'להוסיף את שני הפרויקטים האחרונים', 2, 2),
        ('מייל ללקוח', long * 13, 2, 2), // over 300 characters: one level more
        ('פרויקט גמר', long * 13, 5, 10), // 5 is the highest level
      ]) {
        final r = c.classify(title, description);
        expect((r.complexity, r.estimatedHours), (complexity, hours.toDouble()), reason: title);
      }
    });

    test('exam / quiz / meeting -> manual', () {
      for (final title in ['בוחן אמצע — אלגוריתמים', 'בחינה — מערכות הפעלה', 'פגישת הנחיה עם המרצה', 'Quiz 3']) {
        expect(c.classify(title, 'פרטים נוספים על המועד והחומר').category, TaskCategory.manual, reason: title);
      }
    });

    test('no description -> lower confidence and "to check" (PRD 9.2 edge case)', () {
      final withText = c.classify('סיכום מאמר', 'סיכום של עמוד אחד, כולל שתי שאלות לדיון');
      final titleOnly = c.classify('סיכום מאמר', '');
      expect(titleOnly.confidence, lessThan(withText.confidence));
      expect(titleOnly.needsReview, isTrue);
    });

    test('confidence below 0.6 is always classified as manual (FR-10)', () {
      final r = c.classify('מייל', '');
      expect(r.confidence, lessThan(RuleBasedClassifier.reviewThreshold));
      expect(r.category, TaskCategory.manual);
      expect(r.needsReview, isTrue);
    });

    test('unknown text -> manual, confidence 0.4, to check', () {
      final r = c.classify('משהו', 'בלי מילות מפתח');
      expect(r.category, TaskCategory.manual);
      expect(r.confidence, 0.4);
      expect(r.needsReview, isTrue);
    });

    test('reason has at most 20 words and confidence is within 0-1', () {
      final r = c.classify('פרויקט גמר עבודה מטלה דוח סיכום מצגת', 'מטלה דוח עבודה ' * 50);
      expect(r.reason.split(RegExp(r'\s+')).length, lessThanOrEqualTo(21));
      expect(r.confidence, inInclusiveRange(0, 1));
      expect(r.complexity, 5);
    });

    test('limitWords cuts long text', () {
      expect(RuleBasedClassifier.limitWords('א ב ג ד', 2), 'א ב…');
    });
  });

  group('Store pipeline', () {
    late SharedPreferences prefs;
    late TaskStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      store = TaskStore(LocalTaskRepository(prefs));
    });

    test('a new task is classified on arrival; manual ones go to "manual required"', () async {
      final t = newTask('בוחן אמצע', description: 'בוחן בכיתה על פרקים 1-4');
      await store.addTask(t);
      final saved = store.byId(t.id)!;
      expect(saved.category, TaskCategory.manual);
      expect(saved.status, TaskStatus.manualRequired);
      expect(saved.reason, isNotEmpty);
      expect(saved.ruleBased, isTrue);
    });

    test('US-7: the user changes "preparable" to "manual"; a new sync keeps "manual"', () async {
      final sources = SourceStore(LocalSourceRepository(prefs), store);
      final bytes = File('assets/samples/moodle-calendar-sample.ics').readAsBytesSync();
      await sources.importFile('lms.ics', bytes);
      final report = store.tasks.firstWhere((t) => t.title == 'דוח מעבדה בפיזיקה');
      expect(report.category, TaskCategory.preparable);

      await store.setCategory(report.id, TaskCategory.manual);
      await sources.importFile('lms.ics', bytes); // sync again
      final after = store.byId(report.id)!;
      expect(after.category, TaskCategory.manual);
      expect(after.userOverride, isTrue);
      expect(after.status, TaskStatus.manualRequired);
    });

    test('FR-9: the user can change complexity and hours', () async {
      final t = newTask('פגישה', description: 'פגישה עם הצוות על התקדמות הפרויקט');
      await store.addTask(t);
      await store.setEstimates(t.id, complexity: 2, hours: 1.5);
      expect(store.byId(t.id)!.complexity, 2);
      expect(store.byId(t.id)!.estimatedHours, 1.5);
    });
  });

  testWidgets('US-4: S4 shows the category tag, the reason and the confidence', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = TaskStore(LocalTaskRepository(await SharedPreferences.getInstance()));
    final t = newTask('בוחן אמצע — אלגוריתמים', description: 'בוחן בכיתה, חומר סגור, פרקים 1-4');
    await store.addTask(t);

    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: TaskStoreScope(store: store, child: TaskDetailsScreen(taskId: t.id)),
      ),
    ));

    expect(find.text('סיווג: דורשת טיפול ידני'), findsOneWidget);
    expect(find.textContaining('ודאות '), findsOneWidget);
    expect(find.textContaining('נימוק:'), findsOneWidget);

    // One tap changes the classification (FR-14).
    await tester.tap(find.byKey(const Key('changeCategory')));
    await tester.pumpAndSettle();
    expect(store.byId(t.id)!.category, TaskCategory.preparable);
    expect(find.text('נקבע על ידך'), findsOneWidget);
  });
}
