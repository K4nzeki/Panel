import 'dart:collection';

import 'sources/reader_source.dart' show BrowsePage;

/// Recent Discover pages kept in memory, so going back to a list, sort or
/// search you just looked at shows at once while the fresh page loads.
///
/// Memory only (never saved), and Incognito has its own instance that is
/// emptied when Incognito locks, so nothing browsed there is mixed into or
/// left behind in the normal Discover cache.
class BrowseCache {
  BrowseCache({this.capacity = 24, this.ttl = const Duration(minutes: 10)});

  /// Normal Discover.
  static final standard = BrowseCache();

  /// Incognito Discover. Cleared on lock.
  static final incognito = BrowseCache();

  final int capacity;
  final Duration ttl;
  final _items = LinkedHashMap<String, (DateTime, BrowsePage)>();
  final _inFlight = <String, Future<BrowsePage>>{};

  static String key(String sourceId, String sort, String query, String? genre,
          int page, [String filters = '']) =>
      [sourceId, sort, query.trim().toLowerCase(), genre ?? '', '$page', filters]
          .join('\u0001');

  /// A page saved less than [ttl] ago, or null.
  BrowsePage? peek(String key, {DateTime? now}) {
    final hit = _items.remove(key);
    if (hit == null) return null;
    if ((now ?? DateTime.now()).difference(hit.$1) > ttl) return null;
    _items[key] = hit; // most recently used
    return hit.$2;
  }

  void put(String key, BrowsePage page, {DateTime? now}) {
    _items.remove(key);
    _items[key] = (now ?? DateTime.now(), page);
    while (_items.length > capacity) {
      _items.remove(_items.keys.first);
    }
  }

  /// One request per key at a time: asking again while it runs (a source
  /// opened twice, a quick re-run) shares it instead of fetching twice.
  Future<BrowsePage> dedupe(String key, Future<BrowsePage> Function() load) {
    final running = _inFlight[key];
    if (running != null) return running;
    final f = load();
    _inFlight[key] = f;
    f.whenComplete(() => _inFlight.remove(key)).ignore();
    return f;
  }

  int get length => _items.length;

  void clear() {
    _items.clear();
    _inFlight.clear();
  }
}
