import '../services/sources/reader_source.dart' show genreKey;
import 'fuzzy.dart';

/// Genres and tags for the pickers (Discover genre sheet, filter-sheet Tags
/// suggestions), in Normal and Incognito alike. Built once per tag list:
/// repeats dropped (same [genreKey]), sorted A–Z ignoring case, and the
/// lowercase / key forms worked out up front, so a keystroke is one cheap
/// pass. Holds nothing but the lists it was given.
class GenreIndex {
  GenreIndex([Iterable<String> extra = const []])
      : _extra = List.unmodifiable(extra) {
    final seen = <String>{};
    final items = <_Item>[];
    for (final g in [...FuzzySearch.knownTags, ..._extra]) {
      final t = g.trim();
      if (t.isNotEmpty && seen.add(genreKey(t))) items.add(_Item(t));
    }
    items.sort();
    _items = items;
    names = List.unmodifiable([for (final i in items) i.name]);
  }

  final List<String> _extra;
  late final List<_Item> _items;

  /// Every genre and tag, A–Z.
  late final List<String> names;

  /// True when [query] is already a name here (ignoring case, punctuation).
  bool has(String query) {
    final k = genreKey(query);
    return k.isNotEmpty && _items.any((i) => i.key == k);
  }

  /// Names matching [query], A–Z: a part of the name, the name without
  /// punctuation, all the words in any order ("life slice"), or a shorthand
  /// or typo of a built-in one ("shonen", "aciton"). Source tags match by
  /// name only, never by typo ("milk" is not "milf"). Everything when empty.
  List<String> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return names;
    final k = genreKey(q);
    final words = FuzzySearch.normalize(q).split(' ').where((w) => w.isNotEmpty);
    final alias = FuzzySearch.matchGenreTag(query, extra: _extra);
    return [
      for (final i in _items)
        if (i.lower.contains(q) ||
            (k.isNotEmpty && i.key.contains(k)) ||
            (words.isNotEmpty && words.every(i.words.contains)) ||
            i.name == alias)
          i.name,
    ];
  }
}

class _Item implements Comparable<_Item> {
  _Item(this.name)
      : lower = name.toLowerCase(),
        key = genreKey(name),
        words = FuzzySearch.normalize(name);
  final String name, lower, key, words;

  @override
  int compareTo(_Item o) {
    final c = lower.compareTo(o.lower);
    return c != 0 ? c : name.compareTo(o.name);
  }
}
