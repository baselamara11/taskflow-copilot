import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// A signed-in user, or the local demo user.
class AppSession {
  const AppSession.cloud({required String this.uid, required String this.email}) : isDemo = false;
  const AppSession.demo()
      : uid = null,
        email = null,
        isDemo = true;

  final String? uid;
  final String? email;
  final bool isDemo;
}

/// Thrown with a Hebrew message that says what happened and what to do (NFR-14).
class AuthFailure implements Exception {
  AuthFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Email + password authentication with Firebase (FR-1).
class AuthService {
  AuthService({FirebaseAuth? auth, FirebaseFirestore? db})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = db ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  /// Emits the cloud session whenever the user signs in or out (null = signed out).
  Stream<AppSession?> sessions() => _auth.authStateChanges().map(
        (u) => u == null ? null : AppSession.cloud(uid: u.uid, email: u.email ?? ''),
      );

  Future<void> signIn(String email, String password) =>
      _guard(() => _auth.signInWithEmailAndPassword(email: email.trim(), password: password));

  Future<void> register(String email, String password) => _guard(() async {
        final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
        // User profile document (PRD 11.1 "User").
        await _db.collection('users').doc(cred.user!.uid).set({
          'email': email.trim(),
          'locale': 'he',
          'timezone': DateTime.now().timeZoneName,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });

  Future<void> sendPasswordReset(String email) =>
      _guard(() => _auth.sendPasswordResetEmail(email: email.trim()));

  Future<void> signOut() => _auth.signOut();

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(messageFor(e.code));
    } on FirebaseException catch (e) {
      throw AuthFailure(messageFor(e.code));
    }
  }

  /// Maps Firebase error codes to messages without technical codes (NFR-14).
  static String messageFor(String code) => switch (code) {
        'invalid-email' => 'כתובת המייל לא תקינה',
        'user-not-found' || 'wrong-password' || 'invalid-credential' => 'המייל או הסיסמה שגויים — נסו שוב או אפסו סיסמה',
        'email-already-in-use' => 'כבר קיים חשבון עם המייל הזה — נסו להתחבר',
        'weak-password' => 'הסיסמה חלשה מדי — לפחות 6 תווים',
        'user-disabled' => 'החשבון הושבת — פנו לתמיכה',
        'too-many-requests' => 'יותר מדי ניסיונות — נסו שוב בעוד כמה דקות',
        'network-request-failed' || 'unavailable' => 'אין חיבור לאינטרנט — בדקו את החיבור ונסו שוב',
        'operation-not-allowed' => 'התחברות במייל וסיסמה עדיין לא הופעלה בפרויקט',
        _ => 'משהו השתבש — נסו שוב בעוד רגע',
      };
}
