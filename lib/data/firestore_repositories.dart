import 'package:cloud_firestore/cloud_firestore.dart' hide Source;

import '../models/source.dart';
import '../models/task.dart';
import 'source_repository.dart';
import 'task_repository.dart';

/// Firestore batches accept at most 500 writes.
const int _batchLimit = 450;

/// Firestore confirms a write only when the server has it, so without a network
/// the confirmation never comes. The write is already in the local copy and is
/// sent when the network returns, so the screens wait only this long (NFR-15).
const Duration _confirmLimit = Duration(seconds: 2);

Future<void> _saved(Future<void> write) => write.timeout(_confirmLimit, onTimeout: () {});

/// Cloud storage of tasks: users/{uid}/tasks/{taskId}.
/// Security rules (firestore.rules) let each user read and write only their
/// own documents (NFR-6). Firestore keeps an offline copy on the device (NFR-15).
class FirestoreTaskRepository implements TaskRepository {
  FirestoreTaskRepository(this._db, this._uid);

  final FirebaseFirestore _db;
  final String _uid;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('users').doc(_uid).collection('tasks');

  @override
  Future<List<Task>> loadTasks() async {
    final snap = await _col.get();
    // Without the server Firestore answers from the local copy. When that is empty
    // we cannot know if the user has tasks, so it is a failure and not "no tasks".
    if (snap.docs.isEmpty && snap.metadata.isFromCache) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    return snap.docs.map((d) => Task.fromJson(d.data())).toList();
  }

  @override
  Future<void> saveTask(Task task) => _saved(_col.doc(task.id).set(task.toJson()));

  @override
  Future<void> saveTasks(Iterable<Task> tasks) async {
    final list = tasks.toList();
    for (var i = 0; i < list.length; i += _batchLimit) {
      final batch = _db.batch();
      for (final t in list.skip(i).take(_batchLimit)) {
        batch.set(_col.doc(t.id), t.toJson());
      }
      await _saved(batch.commit());
    }
  }

  @override
  Future<void> deleteTasks(Iterable<String> ids) async {
    final list = ids.toList();
    for (var i = 0; i < list.length; i += _batchLimit) {
      final batch = _db.batch();
      for (final id in list.skip(i).take(_batchLimit)) {
        batch.delete(_col.doc(id));
      }
      await _saved(batch.commit());
    }
  }

  @override
  Future<void> clear() async {
    final snap = await _col.get();
    await deleteTasks(snap.docs.map((d) => d.id));
  }
}

/// Cloud storage of sources: users/{uid}/sources/{sourceId}.
class FirestoreSourceRepository implements SourceRepository {
  FirestoreSourceRepository(this._db, this._uid);

  final FirebaseFirestore _db;
  final String _uid;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('users').doc(_uid).collection('sources');

  @override
  Future<List<Source>> loadSources() async =>
      (await _col.get()).docs.map((d) => Source.fromJson(d.data())).toList();

  @override
  Future<void> saveSource(Source source) => _saved(_col.doc(source.id).set(source.toJson()));

  @override
  Future<void> deleteSource(String id) => _saved(_col.doc(id).delete());
}
