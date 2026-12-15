import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/source.dart';

abstract class SourceRepository {
  Future<List<Source>> loadSources();
  Future<void> saveSource(Source source);
  Future<void> deleteSource(String id);
}

/// Device-local source list (demo mode / offline).
class LocalSourceRepository implements SourceRepository {
  LocalSourceRepository(this._prefs, {String namespace = 'demo'}) : _key = 'sources_$namespace';

  final SharedPreferences _prefs;
  final String _key;

  Map<String, Source> _read() {
    final raw = _prefs.getString(_key);
    if (raw == null) return {};
    final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    return {for (final m in list) m['id'] as String: Source.fromJson(m)};
  }

  Future<void> _write(Map<String, Source> all) =>
      _prefs.setString(_key, jsonEncode(all.values.map((s) => s.toJson()).toList()));

  @override
  Future<List<Source>> loadSources() async => _read().values.toList();

  @override
  Future<void> saveSource(Source source) async {
    final all = _read()..[source.id] = source;
    await _write(all);
  }

  @override
  Future<void> deleteSource(String id) async {
    final all = _read()..remove(id);
    await _write(all);
  }
}
