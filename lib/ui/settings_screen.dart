import 'package:flutter/material.dart';

import 'auth_gate.dart';

/// S8 — account and privacy. Language, reminder levels and quiet hours
/// (FR-20, FR-26) arrive together with the reminder engine in a later sprint.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SessionScope.of(context);
    final session = scope.session;

    return Scaffold(
      appBar: AppBar(title: const Text('הגדרות')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: Icon(session.isDemo ? Icons.science_outlined : Icons.account_circle_outlined),
              title: Text(session.isDemo ? 'מצב הדגמה' : 'מחובר/ת'),
              subtitle: Text(
                session.isDemo ? 'הנתונים נשמרים במכשיר הזה בלבד' : session.email ?? '',
                textDirection: session.isDemo ? null : TextDirection.ltr,
                textAlign: TextAlign.start,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Card(
            child: ListTile(
              leading: Icon(Icons.privacy_tip_outlined),
              title: Text('פרטיות'),
              subtitle: Text(
                'כל משתמש רואה רק את המשימות שלו. האפליקציה קוראת מהמקורות בלבד, '
                'ולא שומרת סיסמאות של מערכות אחרות.',
              ),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            key: const Key('signOut'),
            onPressed: scope.signOut,
            icon: const Icon(Icons.logout),
            label: Text(session.isDemo ? 'יציאה ממצב הדגמה' : 'התנתקות'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          ),
        ],
      ),
    );
  }
}
