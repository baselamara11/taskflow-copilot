import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/app.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/logic/task_ai.dart';
import 'package:taskflow_copilot/models/task.dart';
import 'package:taskflow_copilot/ui/draft_screen.dart';
import 'package:taskflow_copilot/ui/settings_screen.dart';
import 'package:taskflow_copilot/ui/task_details_screen.dart';
import 'package:taskflow_copilot/ui/widgets/task_card.dart';

const title = 'מטלה 3 — מבני נתונים';

/// The AI's answers, one for each request.
String get classified => jsonEncode({
      'tasks': [
        {
          'id': 1,
          'reason': 'עבודה כתובה עם דרישות ברורות',
          'category': 'preparable',
          'confidence': 0.92,
          'complexity': 4,
          'hours': 9,
        },
      ],
    });
String get written => jsonEncode({
      'content': '1. מבוא\n• מה זה עץ AVL ולמה צריך אותו',
      'verify': ['לבדוק את מספר העמודים'],
    });

void main() {
  /// Every request waits here until the test answers it.
  late List<({AiAnswer kind, Completer<String> answer})> requests;

  Future<String> ask(AiAnswer kind, {required String rules, required String data}) {
    final answer = Completer<String>();
    requests.add((kind: kind, answer: answer));
    return answer.future;
  }

  /// The whole app in demo mode with one task that the rules have classified.
  Future<SharedPreferences> pumpApp(WidgetTester tester, {bool agreed = false, bool withAi = true}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    requests = [];
    SharedPreferences.setMockInitialValues({'demo_mode': true, 'ai_agreed_demo': agreed});
    final prefs = await SharedPreferences.getInstance();
    await LocalTaskRepository(prefs).saveTask(Task(
      id: 'a',
      sourceId: 'demo',
      sourceType: SourceType.demo,
      sourceName: 'דוגמה',
      title: title,
      description: 'מימוש עץ AVL ב-Java, כולל דוח של 3 עמודים.',
      deadline: DateTime.now().add(const Duration(days: 4)),
      status: TaskStatus.manualRequired,
      category: TaskCategory.preparable,
      confidence: 0.85,
      reason: 'זוהו מילות מפתח',
      ruleBased: true,
    ));
    await tester.pumpWidget(TaskFlowApp(prefs: prefs, taskAi: withAi ? TaskAi(ask) : null));
    await tester.pump(const Duration(seconds: 1));
    return prefs;
  }

  Future<void> settle(WidgetTester tester) async {
    // While a request is open the progress bar never settles.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openDetails(WidgetTester tester) async {
    await tester.tap(find.text('משימות'));
    await settle(tester);
    await tester.tap(find.text(title));
    await settle(tester);
  }

  Future<void> openDraft(WidgetTester tester) async {
    await openDetails(tester);
    await tester.ensureVisible(find.byKey(const Key('prepare')));
    await tester.tap(find.byKey(const Key('prepare')));
    await settle(tester);
    expect(find.byType(DraftScreen), findsOneWidget);
  }

  testWidgets('F8.1: the switch asks first; "cancel" sends nothing, agreeing classifies the waiting tasks',
      (tester) async {
    final prefs = await pumpApp(tester);
    await tester.tap(find.text('הגדרות'));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const Key('aiSwitch'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    for (final fact in ['Gemini, מודל השפה של Google', 'לשפר את המוצרים', 'מידע אישי', 'לבני 18']) {
      expect(find.textContaining(fact), findsOneWidget, reason: fact);
    }
    await tester.tap(find.text('ביטול'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(requests, isEmpty);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiAgree')));
    await settle(tester);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    expect(prefs.getBool('ai_agreed_demo'), isTrue);
    expect(requests.single.kind, AiAnswer.classification);

    await tester.tap(find.text('משימות'));
    await settle(tester);
    expect(find.text('ה-AI מסווג משימה אחת…'), findsOneWidget);
    expect(find.descendant(of: find.byType(TaskCard), matching: find.text('סיווג זמני')), findsOneWidget);

    requests.single.answer.complete(classified);
    await tester.pumpAndSettle();
    expect(find.text('סיווג זמני'), findsNothing);
    await openDetails(tester);
    expect(find.text('סווג עם AI'), findsOneWidget);
    expect(find.text('נימוק: עבודה כתובה עם דרישות ברורות'), findsOneWidget);
    expect(find.textContaining('ודאות 0.92 · מורכבות 4/5'), findsOneWidget);
  });

  testWidgets('F8.1: a build without AI says so, and the rules keep their name', (tester) async {
    await pumpApp(tester, withAi: false, agreed: true);
    await tester.tap(find.text('הגדרות'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('aiSwitch'))).onChanged, isNull);
    expect(find.textContaining('לא מוגדר בגרסה הזו'), findsOneWidget);
    await openDetails(tester);
    expect(find.text('סיווג לפי כללים'), findsOneWidget);
    expect(find.text('סיווג זמני'), findsNothing);
  });

  testWidgets('F8.6: no answer -> "temporary" with an explanation; pulling down tries again', (tester) async {
    await pumpApp(tester, agreed: true);
    requests.single.answer.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('סיווג זמני'), findsOneWidget);
    await openDetails(tester);
    expect(find.textContaining('ננסה שוב בסנכרון הבא'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await tester.fling(find.text(title), const Offset(0, 500), 1500);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(requests, hasLength(2));
    requests.last.answer.complete(classified);
    await tester.pumpAndSettle();
    expect(find.text('סיווג זמני'), findsNothing);
  });

  testWidgets('F8.9: "prepare" opens S5, which asks the AI and says who wrote the text', (tester) async {
    await pumpApp(tester, agreed: true);
    requests.single.answer.completeError(Exception('no classification needed here'));
    await openDraft(tester);
    expect(requests.last.kind, AiAnswer.draft);
    expect(find.textContaining('ה-AI מכין את התוצר'), findsOneWidget);

    requests.last.answer.complete(written);
    await tester.pumpAndSettle();
    expect(find.textContaining('מה זה עץ AVL'), findsOneWidget);
    expect(find.text('נכתב על ידי AI וייתכנו בו טעויות'), findsOneWidget);
    expect(find.byKey(const Key('notApprovedBanner')), findsOneWidget);
    expect(find.text('לבדוק את מספר העמודים'), findsOneWidget);
  });

  testWidgets('F8.11: after 30 seconds there is a clear message, "try again" and a template', (tester) async {
    await pumpApp(tester, agreed: true);
    requests.single.answer.completeError(Exception('offline'));
    await openDraft(tester);
    await tester.pump(const Duration(seconds: 30)); // NFR-17
    await settle(tester);
    expect(find.text('לא הצלחנו להכין טיוטה כרגע — נסו שוב, או הכינו מתבנית'), findsOneWidget);

    await tester.tap(find.text('נסו שוב'));
    await settle(tester);
    expect(requests, hasLength(3));
    requests.last.answer.completeError(Exception('offline'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('fromTemplate')));
    await tester.pumpAndSettle();
    expect(requests, hasLength(3), reason: 'a template needs no request');
    expect(find.text('הוכן מתבנית במכשיר'), findsOneWidget);
    expect(find.textContaining('בדקו שכל דרישה'), findsOneWidget);

    // A template can still be replaced by an AI text, only when the user asks.
    await tester.tap(find.byKey(const Key('draftWithAi')));
    await settle(tester);
    requests.last.answer.complete(written);
    await tester.pumpAndSettle();
    expect(find.text('נכתב על ידי AI וייתכנו בו טעויות'), findsOneWidget);
  });

  testWidgets('NFR-9: a narrow phone with text at 200% shows the AI screens without overflow', (tester) async {
    await pumpApp(tester);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(tester);

    /// Large text makes the pages long, so the button is first looked for in the list of its [screen].
    Future<void> tapKey(String key, [Type? screen]) async {
      if (screen != null) {
        final list = find.descendant(of: find.byType(screen), matching: find.byType(Scrollable)).first;
        await tester.scrollUntilVisible(find.byKey(Key(key)), 150, scrollable: list);
      }
      await tester.ensureVisible(find.byKey(Key(key)));
      await settle(tester);
      await tester.tap(find.byKey(Key(key)));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'after $key');
    }

    await tester.tap(find.text('הגדרות'));
    await settle(tester);
    await tapKey('aiSwitch', SettingsScreen);
    await tapKey('aiAgree');
    await tester.tap(find.text('משימות'));
    await settle(tester);
    expect(find.text('ה-AI מסווג משימה אחת…'), findsOneWidget);

    requests.last.answer.completeError(Exception('offline'));
    await settle(tester);
    await tester.ensureVisible(find.text(title));
    await tester.tap(find.text(title));
    await settle(tester);
    expect(find.textContaining('ננסה שוב בסנכרון הבא'), findsOneWidget);
    await tapKey('prepare', TaskDetailsScreen);
    requests.last.answer.completeError(Exception('offline'));
    await settle(tester);
    await tapKey('fromTemplate', DraftScreen);
    await tapKey('draftWithAi', DraftScreen);
    requests.last.answer.complete(written);
    await settle(tester);
    expect(find.text('נכתב על ידי AI וייתכנו בו טעויות'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving S5 while the AI is writing is safe: the draft waits in the task', (tester) async {
    await pumpApp(tester, agreed: true);
    requests.single.answer.completeError(Exception('offline'));
    await openDraft(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    requests.last.answer.complete(written);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('prepare')));
    await tester.pumpAndSettle();
    expect(find.textContaining('מה זה עץ AVL'), findsOneWidget);
    expect(requests, hasLength(2));
  });
}
