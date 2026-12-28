// The Firestore classes are marked @sealed, but a fake is the only way to test without a server.
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/app.dart';
import 'package:taskflow_copilot/services/auth_service.dart';
import 'package:taskflow_copilot/state/session_controller.dart';
import 'package:taskflow_copilot/ui/login_screen.dart';

/// Signs in and out without Firebase.
class _FakeAuth extends Fake implements AuthService {
  final _sessions = StreamController<AppSession?>();

  void signIn_() => _sessions.add(const AppSession.cloud(uid: 'noa', email: 'noa@student.ac.il'));

  @override
  Stream<AppSession?> sessions() => _sessions.stream;

  @override
  Future<void> signOut() async => _sessions.add(null);
}

/// An empty Firestore; every read first waits for [onRead].
class _FakeDb extends Fake implements FirebaseFirestore {
  Future<void> Function() onRead = () async {};

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => _FakeCollection(this);
}

class _FakeCollection extends Fake implements CollectionReference<Map<String, dynamic>> {
  _FakeCollection(this._db);
  final _FakeDb _db;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) => _FakeDocument(_db);

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    await _db.onRead();
    return _EmptySnapshot();
  }
}

class _FakeDocument extends Fake implements DocumentReference<Map<String, dynamic>> {
  _FakeDocument(this._db);
  final _FakeDb _db;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => _FakeCollection(_db);
}

class _EmptySnapshot extends Fake implements QuerySnapshot<Map<String, dynamic>> {
  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => const [];

  @override
  SnapshotMetadata get metadata => _FromServer();
}

class _FromServer extends Fake implements SnapshotMetadata {
  @override
  bool get isFromCache => false;
}

void main() {
  final failure = find.text('לא הצלחנו לטעון את המשימות');

  Future<SharedPreferences> pumpApp(
    WidgetTester tester, {
    _FakeAuth? auth,
    _FakeDb? db,
    Map<String, Object> saved = const {},
  }) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(TaskFlowApp(prefs: prefs, auth: auth, db: db));
    return prefs;
  }

  group('NFR-17: a signed-in user whose data does not load', () {
    late _FakeAuth auth;
    late _FakeDb db;

    setUp(() {
      auth = _FakeAuth();
      db = _FakeDb();
    });

    testWidgets('sees an error instead of an endless spinner, and "try again" opens the app', (tester) async {
      db.onRead = () async => throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
      await pumpApp(tester, auth: auth, db: db);
      auth.signIn_();
      await tester.pumpAndSettle();
      expect(failure, findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      db.onRead = () async {}; // the problem is solved
      await tester.tap(find.byKey(const Key('retryLoad')));
      await tester.pumpAndSettle();
      expect(failure, findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('sees the error after 30 seconds when the server never answers', (tester) async {
      db.onRead = () => Completer<void>().future;
      await pumpApp(tester, auth: auth, db: db);
      auth.signIn_();
      await tester.pump();
      await tester.pump(SessionController.loadTimeout - const Duration(seconds: 1));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(failure, findsNothing);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(failure, findsOneWidget);
    });

    testWidgets('can sign out from the error screen', (tester) async {
      db.onRead = () async => throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      await pumpApp(tester, auth: auth, db: db);
      auth.signIn_();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('leaveFailedSession')));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });

  testWidgets('demo mode with damaged saved data: the error screen lets the user leave demo mode', (tester) async {
    final prefs = await pumpApp(tester, saved: {SessionController.demoFlag: true, 'sources_demo': 'not json'});
    await tester.pumpAndSettle();
    expect(failure, findsOneWidget);

    await tester.tap(find.byKey(const Key('leaveFailedSession')));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(prefs.getBool(SessionController.demoFlag), isNull);
  });
}
