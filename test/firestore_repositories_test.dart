// The Firestore classes are marked @sealed, but a fake is the only way to test without a server.
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' hide Source;
import 'package:flutter_test/flutter_test.dart';
import 'package:taskflow_copilot/data/firestore_repositories.dart';
import 'package:taskflow_copilot/models/source.dart';
import 'package:taskflow_copilot/models/task.dart';

/// A Firestore that answers every write with [onWrite] and every read with [stored].
class _FakeDb extends Fake implements FirebaseFirestore {
  Future<void> Function() onWrite = () async {};
  List<Map<String, dynamic>> stored = [];
  bool fromCache = false;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => _FakeCollection(this);

  @override
  WriteBatch batch() => _FakeBatch(this);
}

class _FakeCollection extends Fake implements CollectionReference<Map<String, dynamic>> {
  _FakeCollection(this._db);
  final _FakeDb _db;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) => _FakeDocument(_db);

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async => _FakeSnapshot(_db);
}

class _FakeDocument extends Fake implements DocumentReference<Map<String, dynamic>> {
  _FakeDocument(this._db);
  final _FakeDb _db;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => _FakeCollection(_db);

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) => _db.onWrite();

  @override
  Future<void> delete() => _db.onWrite();
}

class _FakeBatch extends Fake implements WriteBatch {
  _FakeBatch(this._db);
  final _FakeDb _db;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {}

  @override
  void delete(DocumentReference document) {}

  @override
  Future<void> commit() => _db.onWrite();
}

class _FakeSnapshot extends Fake implements QuerySnapshot<Map<String, dynamic>> {
  _FakeSnapshot(this._db);
  final _FakeDb _db;

  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => [for (final d in _db.stored) _FakeStored(d)];

  @override
  SnapshotMetadata get metadata => _FakeMetadata(_db.fromCache);
}

class _FakeStored extends Fake implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeStored(this._data);
  final Map<String, dynamic> _data;

  @override
  Map<String, dynamic> data() => _data;
}

class _FakeMetadata extends Fake implements SnapshotMetadata {
  _FakeMetadata(this.isFromCache);

  @override
  final bool isFromCache;
}

void main() {
  final db = _FakeDb();
  final tasks = FirestoreTaskRepository(db, 'noa');
  final sources = FirestoreSourceRepository(db, 'noa');
  final task = Task(
    id: 't1',
    sourceId: 'manual',
    sourceType: SourceType.manual,
    sourceName: SourceType.manual.label,
    title: 'סיכום מאמר',
  );

  setUp(() {
    db
      ..onWrite = (() async {})
      ..stored = []
      ..fromCache = false;
  });

  group('NFR-15: cloud storage without a network', () {
    final writes = <String, Future<void> Function()>{
      'saving a task': () => tasks.saveTask(task),
      'saving several tasks': () => tasks.saveTasks([task]),
      'deleting tasks': () => tasks.deleteTasks(['t1']),
      'saving a source': () => sources.saveSource(Source(id: 's1', kind: SourceKind.icsFile, name: 'לוח.ics')),
      'deleting a source': () => sources.deleteSource('s1'),
    };

    writes.forEach((name, write) {
      testWidgets('$name does not wait for a server that never answers', (tester) async {
        db.onWrite = () => Completer<void>().future;
        var done = false;
        unawaited(write().then((_) => done = true));
        await tester.pump(const Duration(seconds: 3));
        expect(done, isTrue);
      });

      test('$name still reports an error from the server', () async {
        db.onWrite = () async => throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
        await expectLater(write(), throwsA(isA<FirebaseException>()));
      });
    });

    test('tasks in the local copy are loaded', () async {
      db
        ..fromCache = true
        ..stored = [task.toJson()];
      expect((await tasks.loadTasks()).single.title, 'סיכום מאמר');
    });

    test('an empty local copy is a failure, not "you have no tasks"', () async {
      db.fromCache = true;
      await expectLater(tasks.loadTasks(), throwsA(isA<FirebaseException>()));
    });
  });

  test('an empty answer from the server means the user has no tasks', () async {
    expect(await tasks.loadTasks(), isEmpty);
  });
}
