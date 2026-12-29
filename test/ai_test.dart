import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/logic/classifier.dart';
import 'package:taskflow_copilot/logic/draft_generator.dart';
import 'package:taskflow_copilot/logic/redactor.dart';
import 'package:taskflow_copilot/logic/task_ai.dart';
import 'package:taskflow_copilot/models/task.dart';
import 'package:taskflow_copilot/state/ai_controller.dart';
import 'package:taskflow_copilot/state/task_store.dart';

/// Stands in for the language model: gives the prepared answers one by one
/// (an [Exception] is thrown) and keeps what it was asked.
class FakeModel {
  FakeModel(this.answers);

  final List<Object> answers;
  final List<String> rules = [];
  final List<Map<String, dynamic>> sent = [];

  Future<String> call(AiAnswer answer, {required String rules, required String data}) async {
    this.rules.add(rules);
    sent.add(jsonDecode(data) as Map<String, dynamic>);
    final next = answers.removeAt(0);
    return next is String ? next : throw next;
  }

  /// The titles in each classification request.
  List<List<String>> get titles => [
        for (final request in sent) [for (final t in request['tasks'] as List) (t as Map)['title'] as String],
      ];
}

Map<String, Object?> item(
  int id, {
  String category = 'preparable',
  num confidence = 0.9,
  Object complexity = 3,
  num hours = 5,
  String reason = 'נימוק של המודל',
}) =>
    {
      'id': id,
      'reason': reason,
      'category': category,
      'confidence': confidence,
      'complexity': complexity,
      'hours': hours,
    };

String classified(List<Map<String, Object?>> items) => jsonEncode({'tasks': items});

String written(String content, [List<Object?> verify = const ['נקודה לבדיקה']]) =>
    jsonEncode({'content': content, 'verify': verify});

Task task(String title, String description, {int days = 4}) => Task(
      id: Task.newId(),
      sourceId: 'manual',
      sourceType: SourceType.manual,
      sourceName: 'ידני',
      title: title,
      description: description,
      deadline: DateTime.now().add(Duration(days: days)),
    );

Task homework() => task('מטלה 3 — מבני נתונים', 'מימוש עץ AVL ב-Java, כולל דוח של 3 עמודים.');
Task errand() => task('להחליף כרטיס סטודנט', 'להגיע למשרד של המזכירות עם תעודה מזהה.');

void main() {
  group('Redactor (NFR-7)', () {
    String hidden(String text) => Redactor().hide(text);

    test('F8.2: emails, phones, ID numbers and links are hidden', () {
      expect(hidden('לכתוב ל-noa.levi@example.com היום'), 'לכתוב ל-[מייל 1] היום');
      expect(hidden('הצטרפות: https://zoom.us/j/123?pwd=abc בשעה 10'), 'הצטרפות: [קישור 1] בשעה 10');
      expect(hidden('לצרף את https://x.co/a?id=5. תודה (www.x.co/b)'), 'לצרף את [קישור 1]. תודה ([קישור 2])');
      expect(hidden('ת"ז 123456789'), 'ת"ז [מספר מזהה 1]');
      for (final phone in ['054-1234567', '0541234567', '04-665-3800', '+972 54-123-4567', '050-12-34-567', '+44 20 7946 0958']) {
        expect(hidden('טלפון $phone, דחוף'), 'טלפון [טלפון 1], דחוף', reason: phone);
      }
    });

    test('F8.2: a name after a title or a role is hidden, also when it is repeated without it', () {
      expect(hidden('פגישה עם ד"ר כהן על הפרויקט'), 'פגישה עם ד"ר [שם 1] על הפרויקט');
      expect(hidden('לכתוב לפרופ\' דנה בן-ארי. דנה בן-ארי ביקשה דוח'), 'לכתוב לפרופ\' [שם 1]. [שם 1] ביקשה דוח');
      expect(hidden('מרצה: יוסי לוי'), 'מרצה: [שם 1]');
      expect(hidden('Email Dr. Dana Cohen about the exam'), 'Email Dr. [שם 1] about the exam');
    });

    test('F8.2: dates, times, grades and ordinary words stay', () {
      const text = 'להגיש עד 28.12.2026 בשעה 23:59, 6 שאלות, קורס 10145, ציון 87.5. שמר על כללי הציטוט, גומר פרק 7';
      expect(hidden(text), text);
      expect(hidden('02-03-2027 10:00'), '02-03-2027 10:00');
    });

    test('F8.2: the originals are put back on the device', () {
      final r = Redactor();
      final text = r.hide('ד"ר כהן, dana@x.co.il, dana@x.co.il');
      expect(text, 'ד"ר [שם 2], [מייל 1], [מייל 1]');
      expect(r.restore('שלום [שם 2], כתבו אל [מייל 1]'), 'שלום כהן, כתבו אל dana@x.co.il');
    });
  });

  // The tasks that the real AI was measured on (F8, section 13), here with the rules for comparison.
  test('the rules alone classify 38 of the 50 sample tasks and 14 of the 20 extra ones (PRD 14.2)', () {
    List<dynamic> tasks(String file) => jsonDecode(File('test/data/$file').readAsStringSync()) as List;
    int right(List<dynamic> tasks) => tasks
        .where((t) =>
            const RuleBasedClassifier().classify(t['title'] as String, t['description'] as String).category.name ==
            t['category'])
        .length;
    final samples = tasks('sample_tasks.json');
    expect(samples, hasLength(50));
    expect(right(samples), greaterThanOrEqualTo(38), reason: 'the goal of the PRD is 40, which needs the AI');

    final extra = tasks('extra_tasks.json').where((t) => t['category'] != 'unclear').toList();
    expect(extra, hasLength(20));
    expect(right(extra), greaterThanOrEqualTo(14));
  });

  group('TaskAi.classify (FR-8 – FR-10)', () {
    test('F8.2, NFR-7: only title, description and deadline are sent', () async {
      final model = FakeModel([classified([item(1)])]);
      final t = task('פגישה עם ד"ר כהן', 'כהן ביקש לשלוח חומר ל-cohen@x.ac.il');
      await TaskAi(model.call).classify([t]);
      expect(model.sent.single['tasks'], [
        {
          'id': 1,
          'title': 'פגישה עם ד״ר [שם 2]', // a plain " would end the text in JSON
          'description': '[שם 2] ביקש לשלוח חומר ל-[מייל 1]',
          'deadline': matches(r'^\d\d\.\d\d\.\d{4} \d\d:\d\d$'),
        },
      ]);
      final request = jsonEncode(model.sent.single);
      for (final secret in ['כהן', 'cohen', t.id, t.sourceName]) {
        expect(request, isNot(contains(secret)));
      }
    });

    test('F8.3: the answer becomes a classification with a reason of up to 20 words', () async {
      final model = FakeModel([classified([item(1, reason: 'מילה ' * 30, hours: 7.8, complexity: 4)])]);
      final t = homework();
      final r = (await TaskAi(model.call).classify([t]))[t.id]!;
      expect((r.category, r.complexity, r.estimatedHours, r.confidence), (TaskCategory.preparable, 4, 8.0, 0.9));
      expect(r.needsReview, isFalse);
      expect(r.reason.split(' ').length, 20);
    });

    test('F8.4: below 0.6 it is "manual" and "to check", whatever the model says', () async {
      final a = homework(), b = task('מטלה 5', '');
      final model = FakeModel([classified([item(1, confidence: 0.59), item(2, confidence: 1)])]);
      final r = await TaskAi(model.call).classify([a, b]);
      expect((r[a.id]!.category, r[a.id]!.needsReview), (TaskCategory.manual, true));
      expect(r[b.id]!.confidence, 0.55, reason: 'no description: at most 0.55 (PRD 9.2)');
      expect((r[b.id]!.category, r[b.id]!.needsReview), (TaskCategory.manual, true));
    });

    test('F8.5: only what does not fit the structure is asked for again, once', () async {
      final tasks = [for (var i = 1; i <= 8; i++) task('מטלה $i', 'תיאור מפורט של המטלה')];
      final model = FakeModel([
        classified([
          item(1),
          item(2, category: 'maybe'),
          item(3, confidence: 1.4),
          item(4, complexity: 9),
          item(5, reason: ' '),
          item(6, hours: 0),
          item(7, reason: 'קובעים את המבחan'), // goes on in Latin letters
          item(99),
        ]),
        classified([item(1), item(2)]),
      ]);
      final r = await TaskAi(model.call).classify(tasks);
      expect(model.titles[1], [for (var i = 2; i <= 8; i++) 'מטלה $i']);
      expect(r.keys, [tasks[0].id, tasks[1].id, tasks[2].id]);
      expect(model.answers, isEmpty);
    });

    test('F8.5: text that is not JSON twice gives no result; a failed second attempt keeps the first', () async {
      final a = homework(), b = errand();
      expect(await TaskAi(FakeModel(['sorry', '{"tasks": 3}']).call).classify([a]), isEmpty);
      final r = await TaskAi(FakeModel([classified([item(1)]), Exception('offline')]).call).classify([a, b]);
      expect(r.keys, [a.id]);
      expect(TaskAi(FakeModel([Exception('offline')]).call).classify([a]), throwsA(isA<AiUnavailable>()));
    });
  });

  group('TaskAi.draft (FR-11, FR-12, PRD 7.4)', () {
    const outline = '1. מבוא\n• מה נדרש במטלה\n2. גוף העבודה';

    test('F8.9: plain text by the AI, with its points and the fixed ones', () async {
      final model = FakeModel([written('## שלד\n**1. מבוא**\n- מה נדרש במטלה', ['לבדוק את *היקף* הדוח', '', 7])]);
      final d = await TaskAi(model.call).draft(homework(), DraftKind.outline);
      expect(d.content, 'שלד\n1. מבוא\n• מה נדרש במטלה');
      final oneLine = FakeModel([written('• מה להגיש: קובץ • באיזה פורמט: PDF')]);
      final summary = await TaskAi(oneLine.call).draft(homework(), DraftKind.summary);
      expect(summary.content, '• מה להגיש: קובץ\n• באיזה פורמט: PDF');
      expect((d.byAi, d.approved, d.kind), (true, false, DraftKind.outline));
      expect(d.verifyPoints.first, 'לבדוק את *היקף* הדוח');
      expect(d.verifyPoints.any((p) => p.startsWith('מועד ההגשה')), isTrue);
      expect(Draft.fromJson(d.toJson()).byAi, isTrue);
      expect(Draft.fromJson({'kind': 'outline'}).byAi, isFalse, reason: 'saved before this feature');
    });

    test('F8.2: hidden details return to the text on the device', () async {
      final model = FakeModel([written('שלום [שם 1],\nאשמח לקבל הארכה במטלה 4.')]);
      final d = await TaskAi(model.call)
          .draft(task('מייל לד"ר כהן', 'לבקש הארכה במטלה 4 ולצרף אישור'), DraftKind.draft);
      expect(d.content, startsWith('שלום כהן,'));
      expect(jsonEncode(model.sent), isNot(contains('כהן')));
    });

    test('F8.9: the draft is in the language of the task', () async {
      final model = FakeModel([written('Hello [full name], all is done.'), written('שלום רב, הכול מוכן למשלוח.')]);
      final ai = TaskAi(model.call);
      await ai.draft(task('Weekly status update', 'Short email to the client'), DraftKind.draft);
      await ai.draft(task('מייל ל-Acme', 'Weekly status update'), DraftKind.draft);
      expect(model.rules[0], allOf(contains('is not Hebrew'), contains('[full name]')));
      expect(model.rules[1], allOf(contains('Write content in Hebrew'), contains('[שם מלא]')));
    });

    test('F8.5: an Arabic letter in a Hebrew word becomes the Hebrew letter with the same sound', () async {
      final t = homework();
      final model = FakeModel([
        written('הצגת מ\u0637ריצת התשלומים, תוצאת פר\u0637ו', ['האם זה \u0628\u062A\u0631גיל 4?']), // ט, ב ת ר
        classified([item(1, reason: 'כתיבת מ\u0637לה ב\u0642\u0648רס, לפני הש\u064A\u0639ור')]), // ט, ק ו, י ע
      ]);
      final ai = TaskAi(model.call);
      final d = await ai.draft(t, DraftKind.outline);
      expect(d.content, 'הצגת מטריצת התשלומים, תוצאת פרטו');
      expect(d.verifyPoints.first, 'האם זה בתרגיל 4?');
      expect((await ai.classify([t]))[t.id]!.reason, 'כתיבת מטלה בקורס, לפני השיעור');
      expect(model.answers, isEmpty);
      expect(model.sent, hasLength(2), reason: 'nothing had to be asked for again');
    });

    test('F8.5: a word in another alphabet is asked for again, once', () async {
      final model = FakeModel([
        written('ציון ההגדרה לפי החומר المدروس'),
        written('שלום רב, מצורף תרגיל 4. הAPI מוכן.', ['האם المدروس נבדק?', 'האם המבחan נקבע?', 'תאריך ההגשה']),
      ]);
      final d = await TaskAi(model.call).draft(errand(), DraftKind.checklist);
      expect(d.content, endsWith('הAPI מוכן.'), reason: 'a prefix before a name is normal Hebrew');
      expect(d.verifyPoints.first, 'תאריך ההגשה');

      final twice = FakeModel([written('לפי החומר المدروس בקורס'), written('לפי הסיכום المدروس בקורס')]);
      final kept = await TaskAi(twice.call).draft(errand(), DraftKind.checklist);
      expect(kept.content, startsWith('לפי הסיכום'), reason: 'better than no draft');
    });

    test('F8.5: another alphabet is fine when the task is written that way or asks for it', () async {
      for (final (title, description, answer) in [
        ('בדיקת המערכת', 'לבדוק מה קורה כשהserver נופל', '☐ לבדוק את המערכת כשהserver נופל'),
        ('מייל ללקוח בערבית', 'להודיע שהאתר מוכן', 'לכבוד לقמאל, السلام عليكم، الموقع جاهز'),
        ('לתרגם את ההזמנה לרוסית', 'שלוש שורות', 'Приглашаем вас на встречу'),
        ('رسالة إلى العميل', 'الموقع جاهز', 'السلام عليكم، الموقع جاهز'),
      ]) {
        final d = await TaskAi(FakeModel([written(answer)]).call).draft(task(title, description), DraftKind.checklist);
        expect(d.content, answer, reason: title);
      }
    });

    test('F8.10: academic work is never solved', () async {
      final model = FakeModel([written('```java\nclass Tree {}\n```\nזה הפתרון המלא'), written(outline)]);
      final ai = TaskAi(model.call);
      expect(() => ai.draft(homework(), DraftKind.draft), throwsA(isA<DraftGenerationException>()));
      expect(model.sent, isEmpty, reason: 'refused before anything is sent');

      final d = await ai.draft(homework(), DraftKind.outline);
      expect(d.content, outline, reason: 'the answer with code was rejected');
      expect(model.rules, everyElement(contains('Do not solve')));

      // An exam at home is coursework too, whatever the model or the user calls it.
      expect(() => ai.draft(task('מבחן בית', 'שלוש שאלות פתוחות, מגישים קובץ'), DraftKind.draft),
          throwsA(isA<DraftGenerationException>()));
    });

    test('F8.5: without points to verify, or too short, twice -> no draft', () async {
      final ai = TaskAi(FakeModel([written(outline, const []), written('שלד')]).call);
      expect(ai.draft(homework(), DraftKind.outline), throwsA(isA<AiUnavailable>()));
    });
  });

  group('AiController', () {
    late SharedPreferences prefs;
    late TaskStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      store = TaskStore(LocalTaskRepository(prefs));
    });

    AiController controller(FakeModel? model, {String user = 'demo', DateTime Function() clock = DateTime.now}) =>
        AiController(prefs: prefs, tasks: store, user: user, clock: clock, ai: model == null ? null : TaskAi(model.call));

    /// Lets the background work finish.
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

    test('F8.1: nothing is sent before the user agreed, and after turning it off', () async {
      final model = FakeModel([classified([item(1)])]);
      final ai = controller(model);
      await store.addTask(homework());
      await ai.classifyWaiting(again: true);
      expect(ai.enabled, isFalse);
      expect(model.sent, isEmpty);

      await ai.setEnabled(true);
      expect(model.sent, hasLength(1));
      await ai.setEnabled(false);
      await store.addTask(errand());
      await settle();
      expect(model.sent, hasLength(1));
      expect(controller(model, user: 'other').enabled, isFalse, reason: 'every user agrees for themselves');
    });

    test('F8.1: a build without AI stays off', () async {
      final ai = controller(null);
      await ai.setEnabled(true);
      expect((ai.available, ai.enabled), (false, false));
    });

    test('F8.3: new tasks get the rules at once and the AI in the background', () async {
      final model = FakeModel([classified([item(1, category: 'manual', reason: 'דורש ידע אישי'), item(2)])]);
      final ai = controller(model);
      await ai.setEnabled(true);
      final a = homework(), b = errand();
      await store.addTasks([a, b]);
      expect(ai.isTemporary(store.byId(b.id)!) || model.sent.isNotEmpty, isTrue);
      await settle();

      // The AI disagreed with the rules on both, and both moved through the state machine.
      final first = store.byId(a.id)!, second = store.byId(b.id)!;
      expect((first.category, first.status, first.draft), (TaskCategory.manual, TaskStatus.manualRequired, null));
      expect((second.category, second.status), (TaskCategory.preparable, TaskStatus.draftReady));
      expect(second.draft!.byAi, isFalse, reason: 'an AI draft is written only on request');
      expect((first.ruleBased, first.reason, first.estimatedHours), (false, 'דורש ידע אישי', 5.0));
      expect((ai.isTemporary(first), ai.classifying), (false, 0));
      expect((await LocalTaskRepository(prefs).loadTasks()).map((t) => t.ruleBased), everyElement(isFalse));
    });

    test('F8.8: a classified task is not sent again until its text changes', () async {
      final model = FakeModel([classified([item(1)]), classified([item(1)])]);
      final ai = controller(model);
      await ai.setEnabled(true);
      final t = homework();
      await store.addTask(t);
      await settle();
      await ai.classifyWaiting(again: true);
      expect(model.sent, hasLength(1));

      final changed = store.byId(t.id)!.copyWith(description: 'דרישה חדשה לגמרי', status: TaskStatus.detected);
      await store.saveImported([changed]);
      await settle();
      expect(model.sent, hasLength(2));
    });

    test('F8.6: without an answer the rules stay, marked temporary, until the next sync', () async {
      final model = FakeModel([Exception('offline'), classified([item(1, reason: 'מה-AI')])]);
      final ai = controller(model);
      await ai.setEnabled(true);
      final t = homework();
      await store.addTask(t);
      await settle();
      expect(store.byId(t.id)!.ruleBased, isTrue);
      expect(store.byId(t.id)!.status, TaskStatus.draftReady);
      expect((ai.isTemporary(store.byId(t.id)!), ai.classifying), (true, 0));

      await store.load(); // a change that is not a sync does not send it again
      await settle();
      expect(model.sent, hasLength(1));

      await ai.classifyWaiting(again: true);
      expect(store.byId(t.id)!.reason, 'מה-AI');
      expect(ai.isTemporary(store.byId(t.id)!), isFalse);
    });

    test('F8.3: many tasks are sent in several requests', () async {
      String answer(int n) => classified([for (var i = 1; i <= n; i++) item(i)]);
      final model = FakeModel([answer(20), answer(20), answer(5)]);
      final ai = controller(model);
      await store.addTasks([for (var i = 0; i < 45; i++) homework()]);
      await ai.setEnabled(true);
      expect(model.titles.map((t) => t.length), [20, 20, 5]);
      expect(store.tasks.where((t) => t.ruleBased), isEmpty);
    });

    test('F8.7: what the user decided or worked on is never sent', () async {
      final decided = homework(), estimated = homework(), ticked = homework(), edited = homework();
      final approved = homework(), done = errand();
      await store.addTasks([decided, estimated, ticked, edited, approved, done]);
      await store.setCategory(decided.id, TaskCategory.manual);
      await store.setEstimates(estimated.id, hours: 1);
      final marks = store.byId(ticked.id)!.draft!.verified;
      await store.saveDraftEdits(ticked.id, verified: [true, ...marks.skip(1)]);
      await store.saveDraftEdits(edited.id, content: 'הטקסט שלי');
      await store.approveDraft(approved.id);
      await store.changeStatus(done.id, TaskStatus.completed);

      final model = FakeModel([]);
      await controller(model).setEnabled(true);
      expect(model.sent, isEmpty);
    });

    test('F8.7: an answer that comes after the user acted is dropped', () async {
      final answer = Completer<String>();
      final ai = AiController(
        prefs: prefs,
        tasks: store,
        user: 'demo',
        ai: TaskAi((_, {required rules, required data}) => answer.future),
      );
      final changed = homework(), open = homework(), deleted = homework(), untouched = homework();
      await store.addTasks([changed, open, deleted, untouched]);
      final running = ai.setEnabled(true);
      await settle();
      expect(ai.classifying, 4);

      await store.setCategory(changed.id, TaskCategory.manual);
      ai.hold(open.id); // its draft is open on the screen
      await store.deleteTasks([deleted.id]);
      answer.complete(classified([for (var i = 1; i <= 4; i++) item(i, category: 'manual', reason: 'מה-AI')]));
      await running;

      expect(store.byId(changed.id)!.userOverride, isTrue);
      expect(store.byId(changed.id)!.reason, isNot('מה-AI'));
      expect(store.byId(open.id)!.draft, isNotNull);
      expect(store.byId(deleted.id), isNull);
      expect(store.byId(untouched.id)!.reason, 'מה-AI');
    });

    test('F8.1: an answer that comes after turning it off, or after signing out, is dropped', () async {
      for (final stop in <Future<void> Function(AiController)>[
        (ai) => ai.setEnabled(false),
        (ai) async => ai.dispose(),
      ]) {
        final answer = Completer<String>();
        final ai = AiController(
          prefs: prefs,
          tasks: store,
          user: 'demo',
          ai: TaskAi((_, {required rules, required data}) => answer.future),
        );
        final t = homework();
        await store.addTask(t);
        final running = ai.setEnabled(true);
        await settle();
        await stop(ai);
        answer.complete(classified([item(1, reason: 'מה-AI')]));
        await running;
        expect(store.byId(t.id)!.ruleBased, isTrue);
        await store.deleteTasks([t.id]);
      }
    });

    test('F8.12: 30 AI drafts a day for each user; templates are free; a new day starts over', () async {
      var now = DateTime(2026, 12, 28, 23);
      final model = FakeModel([for (var i = 0; i < 31; i++) written('תוכן ארוך מספיק של הטיוטה')]);
      final ai = controller(model, clock: () => now);
      await store.addTask(homework());
      final t = store.tasks.single;
      await ai.setEnabled(false);
      expect((await ai.generator.generate(t, DraftKind.outline)).byAi, isFalse);
      await prefs.setBool('ai_agreed_demo', true);

      expect(ai.draftsLeft, 30);
      for (var i = 0; i < 30; i++) {
        expect((await ai.generator.generate(t, DraftKind.outline)).byAi, isTrue);
      }
      expect(ai.draftsLeft, 0);
      await expectLater(ai.generator.generate(t, DraftKind.outline),
          throwsA(isA<DraftGenerationException>().having((e) => e.message, 'message', contains('נסו שוב מחר'))));
      expect(model.sent, hasLength(30));
      expect(controller(model, user: 'other', clock: () => now).draftsLeft, 30);

      now = now.add(const Duration(hours: 2)); // after midnight
      expect(ai.draftsLeft, 30);
      expect((await ai.generator.generate(t, DraftKind.outline)).byAi, isTrue);
      expect(ai.draftsLeft, 29);
    });

    test('F8.11: a failed draft says what to do and does not count', () async {
      final ai = controller(FakeModel([Exception('quota exceeded for project 123')]));
      await prefs.setBool('ai_agreed_demo', true);
      await expectLater(
        ai.generator.generate(homework(), DraftKind.outline),
        throwsA(isA<DraftGenerationException>()
            .having((e) => e.message, 'message', 'לא הצלחנו להכין טיוטה כרגע — נסו שוב, או הכינו מתבנית')),
      );
      expect(ai.draftsLeft, 30);
    });
  });

  group('TaskStore.generateDraft while the AI is writing', () {
    late TaskStore store;
    late Task t;
    late Completer<Draft> writing;
    late _SlowGenerator generator;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = TaskStore(LocalTaskRepository(await SharedPreferences.getInstance()));
      t = homework();
      await store.addTask(t);
      writing = Completer();
      generator = _SlowGenerator(writing.future);
    });

    Draft draft() => Draft(kind: DraftKind.outline, content: 'חדש', verifyPoints: const ['א'], byAi: true);

    test('PRD 9.2: a second request for the same task waits for the first one', () async {
      final both = [for (var i = 0; i < 2; i++) store.generateDraft(t.id, DraftKind.outline, generator: generator)];
      writing.complete(draft());
      expect((await Future.wait(both)).map((next) => next.draft!.content), ['חדש', 'חדש']);
      expect(generator.calls, 1);
      await store.generateDraft(t.id, DraftKind.outline, generator: generator);
      expect(generator.calls, 2, reason: 'and a later one is new');
    });

    test('FR-14: a draft that is ready too late does not undo what the user did', () async {
      final late = store.generateDraft(t.id, DraftKind.outline, generator: generator);
      await store.setCategory(t.id, TaskCategory.manual);
      writing.complete(draft());
      expect((await late).draft, isNull);
      expect(store.byId(t.id)!.status, TaskStatus.manualRequired);

      final other = homework();
      await store.addTask(other);
      final deleted = store.generateDraft(other.id, DraftKind.outline, generator: generator);
      await store.deleteTasks([other.id]);
      await deleted;
      expect(store.byId(other.id), isNull);
    });
  });
}

class _SlowGenerator extends DraftGenerator {
  _SlowGenerator(this._draft);

  final Future<Draft> _draft;
  int calls = 0;

  @override
  Future<Draft> generate(Task task, DraftKind kind) {
    calls++;
    return _draft;
  }
}
