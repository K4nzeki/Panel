import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Genres / tags of a series, trimmed, de-duplicated (case-insensitive),
/// at most [max]. [raw] may hold comma-separated lists (Mihon `genre`).
List<String> cleanTags(Iterable<String> raw, {int max = 30}) {
  final seen = <String>{};
  return [
    for (final r in raw)
      for (final t in r.split(','))
        if (t.trim().isNotEmpty && seen.add(t.trim().toLowerCase())) t.trim(),
  ].take(max).toList();
}

/// Tags last seen per series (`sourceId\nseriesKey`), so a sheet shows them
/// at once and offline. Saved on the phone when given [prefs] (Main); memory
/// only without (Incognito leaves no trace of what you looked at).
class SeriesTagsStore {
  SeriesTagsStore([this._prefs]);
  static const _key = 'series_tags_v1';
  static const _max = 300;
  final SharedPreferences? _prefs;

  late final Map<String, List<String>> _m = _load();

  Map<String, List<String>> _load() {
    try {
      final j = jsonDecode(_prefs?.getString(_key) ?? '{}');
      return {
        if (j is Map)
          for (final e in j.entries)
            if (e.value is List) '${e.key}': cleanTags([...(e.value as List).whereType<String>()]),
      };
    } catch (_) {
      return {};
    }
  }

  List<String> get(String key) => _m[key] ?? const [];

  void put(String key, List<String> tags) {
    if (tags.isEmpty) return;
    _m.remove(key);
    _m[key] = tags;
    while (_m.length > _max) {
      _m.remove(_m.keys.first); // oldest first
    }
    _prefs?.setString(_key, jsonEncode(_m));
  }
}
