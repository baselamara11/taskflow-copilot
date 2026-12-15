import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../data/source_repository.dart';
import '../logic/ics_parser.dart';
import '../logic/task_merger.dart';
import '../models/source.dart';
import 'task_store.dart';

/// A sync / import failure with a message the user can act on (NFR-14).
class SourceSyncException implements Exception {
  SourceSyncException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Connected sources and the import / sync flow (FR-3, FR-5 manual sync, FR-6, FR-24).
class SourceStore extends ChangeNotifier {
  SourceStore(this._repository, this._tasks, {http.Client? client}) : _client = client ?? http.Client();

  final SourceRepository _repository;
  final TaskStore _tasks;
  final http.Client _client;

  static const Duration timeout = Duration(seconds: 30); // NFR-17

  final Map<String, Source> _sources = {};

  List<Source> get sources => _sources.values.toList()..sort((a, b) => a.name.compareTo(b.name));

  Future<void> load() async {
    final loaded = await _repository.loadSources();
    _sources
      ..clear()
      ..addEntries(loaded.map((s) => MapEntry(s.id, s)));
    notifyListeners();
  }

  /// Imports an .ics file. Importing the same file name again updates the same source.
  Future<MergeResult> importFile(String fileName, Uint8List bytes) async {
    final text = utf8.decode(bytes, allowMalformed: true);
    final items = IcsParser.parse(text); // throws IcsFormatException
    final existing = _sources.values
        .where((s) => s.kind == SourceKind.icsFile && s.name == fileName)
        .firstOrNull;
    final source = existing ??
        Source(id: 's${DateTime.now().microsecondsSinceEpoch}', kind: SourceKind.icsFile, name: fileName);
    return _apply(source, items);
  }

  /// Adds a calendar subscription link and runs the first sync.
  Future<MergeResult> addLink(String rawUrl) async {
    final url = normalizeUrl(rawUrl);
    if (url == null) throw SourceSyncException('הקישור לא תקין — הדביקו קישור שמתחיל ב-https:// או webcal://');
    if (_sources.values.any((s) => s.url == url)) {
      throw SourceSyncException('הקישור הזה כבר מחובר');
    }
    final source = Source(
      id: 's${DateTime.now().microsecondsSinceEpoch}',
      kind: SourceKind.icsLink,
      name: Uri.parse(url).host,
      url: url,
    );
    return sync(source);
  }

  /// Downloads a link source again (manual sync).
  Future<MergeResult> sync(Source source) async {
    if (source.url == null) throw SourceSyncException('למקור הזה אין קישור לסנכרון — ייבאו את הקובץ מחדש');
    try {
      final res = await _client.get(Uri.parse(source.url!)).timeout(timeout);
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw SourceSyncException('אין הרשאה לקישור — צרו קישור חדש במערכת הלמידה');
      }
      if (res.statusCode != 200) {
        throw SourceSyncException('המקור לא זמין כרגע (קוד ${res.statusCode}) — נסו שוב מאוחר יותר');
      }
      final items = IcsParser.parse(utf8.decode(res.bodyBytes, allowMalformed: true));
      return await _apply(source, items);
    } on SourceSyncException catch (e) {
      await _markError(source, e.message);
      rethrow;
    } on IcsFormatException catch (e) {
      await _markError(source, e.message);
      throw SourceSyncException(e.message);
    } on TimeoutException {
      const msg = 'הסנכרון לקח יותר מ-30 שניות — בדקו את החיבור ונסו שוב';
      await _markError(source, msg);
      throw SourceSyncException(msg);
    } catch (_) {
      const msg = 'לא הצלחנו להוריד את לוח השנה — בדקו את הקישור ואת החיבור לאינטרנט';
      await _markError(source, msg);
      throw SourceSyncException(msg);
    }
  }

  /// Syncs every link source; failures are recorded on the source, not thrown.
  Future<void> syncAllLinks() async {
    for (final s in _sources.values.where((s) => s.kind == SourceKind.icsLink).toList()) {
      try {
        await sync(s);
      } on SourceSyncException {
        // shown as an error tag next to the source
      }
    }
  }

  /// FR-24: disconnect a source, optionally deleting its tasks.
  Future<void> remove(Source source, {required bool deleteTasks}) async {
    if (deleteTasks) {
      await _tasks.deleteTasks(_tasks.tasks.where((t) => t.sourceId == source.id).map((t) => t.id));
    }
    _sources.remove(source.id);
    notifyListeners();
    await _repository.deleteSource(source.id);
  }

  Future<MergeResult> _apply(Source source, List<IcsItem> items) async {
    final result = TaskMerger.merge(
      existing: _tasks.tasks,
      items: items,
      sourceId: source.id,
      sourceName: source.name,
    );
    await _tasks.saveImported(result.toSave);
    final updated = source.copyWith(lastSyncAt: DateTime.now(), lastError: null, itemCount: items.length);
    _sources[source.id] = updated;
    notifyListeners();
    await _repository.saveSource(updated);
    return result;
  }

  Future<void> _markError(Source source, String message) async {
    // A first sync that fails is not saved as a source.
    if (!_sources.containsKey(source.id)) return;
    final updated = source.copyWith(lastError: message);
    _sources[source.id] = updated;
    notifyListeners();
    await _repository.saveSource(updated);
  }

  /// webcal:// -> https://; returns null for anything that is not an http(s) link.
  static String? normalizeUrl(String raw) {
    var v = raw.trim();
    if (v.toLowerCase().startsWith('webcal://')) v = 'https://${v.substring(9)}';
    final uri = Uri.tryParse(v);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http')) || uri.host.isEmpty) return null;
    return uri.toString();
  }
}

class SourceStoreScope extends InheritedNotifier<SourceStore> {
  const SourceStoreScope({super.key, required SourceStore store, required super.child})
      : super(notifier: store);

  static SourceStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SourceStoreScope>();
    assert(scope != null, 'No SourceStoreScope above this widget');
    return scope!.notifier!;
  }
}
