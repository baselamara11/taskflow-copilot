import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/app.dart';
import 'package:taskflow_copilot/ui/draft_screen.dart';
import 'package:taskflow_copilot/ui/task_details_screen.dart';

/// End-to-end path through the whole app (PRD 9.2 main scenario, demo mode):
/// S1 -> S3 -> S4 -> S5 -> approve -> back -> mark done.
void main() {
  testWidgets('demo: open a task, open its draft, approve it, mark it done', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(TaskFlowApp(prefs: prefs));

    await tester.tap(find.byKey(const Key('tryDemo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('loadDemo')));
    await tester.pumpAndSettle();

    // Open the data-structures assignment (preparable -> has a draft).
    final card = find.text('מטלה 3 — מבני נתונים');
    await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(TaskDetailsScreen), findsOneWidget);
    expect(find.text('סיווג: ניתנת להכנה'), findsOneWidget);

    final prepare = find.byKey(const Key('prepare'));
    await tester.scrollUntilVisible(prepare, 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(prepare);
    await tester.pumpAndSettle();
    expect(find.byType(DraftScreen), findsOneWidget);

    final approve = find.byKey(const Key('approveDraft'));
    await tester.scrollUntilVisible(approve, 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(approve);
    await tester.pumpAndSettle();

    // Back on S4 the task can now be marked as done.
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.byType(TaskDetailsScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // let the "approved" snackbar close
    await tester.pumpAndSettle();
    final done = find.byKey(const Key('markDone'));
    await tester.scrollUntilVisible(done, 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(done);
    await tester.pumpAndSettle();
    // "Re-open" is shown only for a completed task.
    expect(find.text('פתח מחדש', skipOffstage: false), findsOneWidget);
  });
}
