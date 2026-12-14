import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/app.dart';
import 'package:taskflow_copilot/services/auth_service.dart';
import 'package:taskflow_copilot/state/session_controller.dart';
import 'package:taskflow_copilot/ui/login_screen.dart';

void main() {
  group('validation', () {
    test('email', () {
      expect(validateEmail(''), isNotNull);
      expect(validateEmail('noa@'), isNotNull);
      expect(validateEmail('noa@student.ac.il'), isNull);
    });

    test('password needs at least 6 characters', () {
      expect(validatePassword(''), isNotNull);
      expect(validatePassword('12345'), isNotNull);
      expect(validatePassword('123456'), isNull);
    });
  });

  test('NFR-14: Firebase error codes become Hebrew messages without codes', () {
    for (final code in ['invalid-credential', 'email-already-in-use', 'network-request-failed', 'weird-code']) {
      final msg = AuthService.messageFor(code);
      expect(msg, isNot(contains(code)));
      expect(msg, isNotEmpty);
    }
    expect(AuthService.messageFor('email-already-in-use'), contains('כבר קיים חשבון'));
  });

  testWidgets('without Firebase: S1 offers demo mode, which opens the app and is remembered',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(TaskFlowApp(prefs: prefs));
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byKey(const Key('submitAuth')), findsNothing, reason: 'sign-in hidden without Firebase');

    await tester.tap(find.byKey(const Key('tryDemo')));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(prefs.getBool(SessionController.demoFlag), isTrue);

    // Leave demo mode from Settings -> back to S1.
    await tester.tap(find.text('הגדרות'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('signOut')));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(prefs.getBool(SessionController.demoFlag), isNull);
  });
}
