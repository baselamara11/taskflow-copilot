import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../state/session_controller.dart';
import 'home_shell.dart';
import 'login_screen.dart';

/// Gives screens access to the current session and to sign-out.
class SessionScope extends InheritedWidget {
  const SessionScope({super.key, required this.session, required this.signOut, required super.child});

  final AppSession session;
  final Future<void> Function() signOut;

  static SessionScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SessionScope>();
    assert(scope != null, 'No SessionScope above this widget');
    return scope!;
  }

  @override
  bool updateShouldNotify(SessionScope old) => old.session != session;
}

/// Home route: S1 (sign in / demo) when there is no session, otherwise the app.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.controller});

  final SessionController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.isOpening) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (controller.session == null) {
          return LoginScreen(auth: controller.auth, onTryDemo: controller.enterDemo);
        }
        return const HomeShell();
      },
    );
  }
}
