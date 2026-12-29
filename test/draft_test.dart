import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/logic/draft_generator.dart';
import 'package:taskflow_copilot/models/task.dart';
import 'package:taskflow_copilot/state/task_store.dart';
import 'package:taskflow_copilot/ui/draft_screen.dart';

Task newTask(String title, String description, {Duration left = const Duration(days: 4)}) => Task(
      id: Task.newId(),
      sourceId: 'manual',
      sourceType: SourceType.manual,
      sourceName: 'ידני',
      title: title,
      description: description,
      deadline: DateTime.now().add(left),
    );

final assignment = newTask(
  'מטלה 3 — מבני נתונים',
  'מימוש עץ AVL ב-Java. יש להגיש קובץ ZIP עם קוד ודוח של עד 3 עמודים, כולל ניתוח סיבוכיות.',
);
final email = newTask('מייל למרצה — בקשת הארכה', 'לשלוח מייל עם בקשה להארכה במטלה 4 ולצרף אישור.');

void main() {
  group('DraftGenerator (FR-11, FR-12, PRD 7.4)', () {
    test('academic work: outline / summary / checklist only, never a full draft', () {
      expect(DraftGenerator.isAcademic(assignment), isTrue);
      expect(DraftGenerator.allowedKinds(assignment), isNot(contains(DraftKind.draft)));
      expect(DraftGenerator.defaultKind(assignment), DraftKind.outline);
      expect(() => DraftGenerator.build(assignment, DraftKind.draft), throwsA(isA<DraftGenerationException>()));
    });

    test('an exam at home is academic work too', () {
      for (final title in ['מבחן בית בתורת המשחקים', 'הגשת הבחינה המסכמת', 'בוחן 2', 'Take-home exam']) {
        expect(DraftGenerator.isAcademic(newTask(title, 'שלוש שאלות פתוחות')), isTrue, reason: title);
      }
      expect(DraftGenerator.isAcademic(newTask('בדיקת האתר מבחינה משפטית', 'Send an example')), isFalse);
      expect(DraftGenerator.defaultKind(newTask('Email about the exam', 'Ask for another date')), DraftKind.draft);
    });

    test('a message task gets a written draft', () {
      expect(DraftGenerator.defaultKind(email), DraftKind.draft);
      final d = DraftGenerator.build(email, DraftKind.draft);
      expect(d.content, contains('שלום רב'));
      expect(d.verifyPoints, contains('שם הנמען ופרטי הפנייה'));
    });

    test('every kind has sections / items and at least one verify point', () {
      for (final kind in DraftGenerator.allowedKinds(assignment)) {
        final d = DraftGenerator.build(assignment, kind);
        expect(d.content.split('\n').length, greaterThan(3), reason: kind.name);
        expect(d.verifyPoints, isNotEmpty, reason: kind.name);
        expect(d.approved, isFalse);
      }
      final outline = DraftGenerator.build(assignment, DraftKind.outline);
      expect(outline.content, contains('1. מבוא'));
      expect(outline.verifyPoints.any((p) => p.contains('3')), isTrue, reason: 'numbers are flagged to verify');
    });

    test('a task without description asks the user to complete the requirements', () {
      final d = DraftGenerator.build(newTask('סיכום פרק', ''), DraftKind.summary);
      expect(d.verifyPoints.last, contains('לא היה תיאור'));
    });

    test('draft JSON round trip keeps the ticked verify points', () {
      final d = DraftGenerator.build(assignment, DraftKind.checklist);
      final back = Draft.fromJson(d.copyWith(verified: [true, ...d.verified.skip(1)]).toJson());
      expect(back.verified.first, isTrue);
      expect(back.kind, DraftKind.checklist);
    });
  });

  group('Store: human review flow (PRD 9.3)', () {
    late TaskStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = TaskStore(LocalTaskRepository(await SharedPreferences.getInstance()));
    });

    test('a confident "preparable" task arrives with a draft in "draft ready"', () async {
      await store.addTask(assignment);
      final t = store.byId(assignment.id)!;
      expect(t.status, TaskStatus.draftReady);
      expect(t.draft, isNotNull);
      expect(t.draft!.approved, isFalse);
    });

    test('US-6: approve -> "awaiting approval" and the draft is marked approved; then done', () async {
      await store.addTask(assignment);
      await store.approveDraft(assignment.id, content: 'נערך על ידי');
      final t = store.byId(assignment.id)!;
      expect(t.status, TaskStatus.awaitingApproval);
      expect(t.draft!.approved, isTrue);
      expect(t.draft!.content, 'נערך על ידי');
      await store.changeStatus(assignment.id, TaskStatus.completed);
      expect(store.byId(assignment.id)!.status, TaskStatus.completed);
    });

    test('reject -> "manual required" without a draft', () async {
      await store.addTask(assignment);
      await store.rejectDraft(assignment.id);
      final t = store.byId(assignment.id)!;
      expect(t.status, TaskStatus.manualRequired);
      expect(t.draft, isNull);
    });

    test('regenerate from "awaiting approval" returns to "draft ready" with a new, unapproved draft', () async {
      await store.addTask(assignment);
      await store.approveDraft(assignment.id);
      await store.generateDraft(assignment.id, DraftKind.checklist, generator: const DraftGenerator(latency: Duration.zero));
      final t = store.byId(assignment.id)!;
      expect(t.status, TaskStatus.draftReady);
      expect(t.draft!.kind, DraftKind.checklist);
      expect(t.draft!.approved, isFalse);
    });

    test('changing "manual" to "preparable" creates a draft -> "draft ready"', () async {
      final t = newTask('לקרוא פרק 7', 'לקרוא את פרק 7 בספר הקורס לקראת השיעור');
      await store.addTask(t);
      expect(store.byId(t.id)!.status, TaskStatus.manualRequired);
      await store.setCategory(t.id, TaskCategory.preparable);
      expect(store.byId(t.id)!.status, TaskStatus.draftReady);
      expect(store.byId(t.id)!.draft, isNotNull);
    });

    test('overdue tasks get no automatic draft (PRD 9.2)', () async {
      final late = newTask('דוח מעבדה', 'דוח על הניסוי, מטרה ותוצאות', left: const Duration(days: -1));
      await store.addTask(late);
      expect(store.byId(late.id)!.draft, isNull);
      expect(store.byId(late.id)!.status, TaskStatus.manualRequired);
    });
  });

  testWidgets('US-5 / US-6 on S5: outline with a verify point, approve removes "not approved"', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = TaskStore(LocalTaskRepository(await SharedPreferences.getInstance()));
    await store.addTask(assignment);

    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: TaskStoreScope(
          store: store,
          child: DraftScreen(taskId: assignment.id, generator: const DraftGenerator(latency: Duration.zero)),
        ),
      ),
    ));

    expect(find.byKey(const Key('notApprovedBanner')), findsOneWidget);
    expect(find.textContaining('1. מבוא'), findsOneWidget);
    expect(find.text('לאימות ידני:'), findsOneWidget);
    expect(find.text('טיוטה'), findsNothing, reason: 'no full-draft option for academic work');

    await tester.scrollUntilVisible(find.byKey(const Key('approveDraft')), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('approveDraft')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('approveDraft')));
    await tester.pumpAndSettle();
    expect(store.byId(assignment.id)!.status, TaskStatus.awaitingApproval);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('approvedBanner')), findsOneWidget);
    expect(find.byKey(const Key('notApprovedBanner')), findsNothing);
  });
}
