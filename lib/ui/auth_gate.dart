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
        final failed = controller.failedSession;
        if (failed != null) {
          return _LoadFailed(isDemo: failed.isDemo, onRetry: controller.retry, onSignOut: controller.signOut);
        }
        if (controller.session == null) {
          return LoginScreen(auth: controller.auth, onTryDemo: controller.enterDemo);
        }
        return const HomeShell();
      },
    );
  }
}

/// Shown when the session's data could not be loaded: what happened and what to do (NFR-14, NFR-17).
class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.isDemo, required this.onRetry, required this.onSignOut});

  final bool isDemo;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Icon(Icons.cloud_off, size: 56, color: Colors.grey),
              const SizedBox(height: 12),
              const Text('לא הצלחנו לטעון את המשימות', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              const Text('בדקו את החיבור לאינטרנט ונסו שוב.', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('retryLoad'),
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('נסו שוב'),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('leaveFailedSession'),
                onPressed: onSignOut,
                child: Text(isDemo ? 'יציאה ממצב הדגמה' : 'התנתקות'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
