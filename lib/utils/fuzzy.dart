import 'dart:math' show min;

import '../services/sources/reader_source.dart';

/// Typo-tolerant, case-insensitive fuzzy matching and genre/tag resolution
/// for library search, Discover search, and source filtering.
class FuzzySearch {
  FuzzySearch._();

  static final _nonAlnum = RegExp(r'[^a-z0-9]+');
  static final _spaces = RegExp(r'\s+');

  /// Common aliases & shorthand for genres/tags.
  static const Map<String, String> _genreAliases = {
    'sol': 'Slice of Life',
    'sliceoflife': 'Slice of Life',
    'martial': 'Martial Arts',
    'martialarts': 'Martial Arts',
    'scifi': 'Sci-Fi',
    'sf': 'Sci-Fi',
    'school': 'School Life',
    'schoollife': 'School Life',
    'psych': 'Psychological',
    'romcom': 'Romance',
    'doujin': 'Doujinshi',
    'doujinshi': 'Doujinshi',
    'bl': "Boys' Love",
    'yaoi': "Boys' Love",
    'gl': "Girls' Love",
    'yuri': "Girls' Love",
    'shounen': 'Shounen',
    'shonen': 'Shounen',
    'seinen': 'Seinen',
    'shoujo': 'Shoujo',
    'shojo': 'Shoujo',
    'josei': 'Josei',
    'ecchi': 'Ecchi',
    'harem': 'Harem',
    'mecha': 'Mecha',
    'historical': 'Historical',
    'webtoon': 'Webtoon',
    'oneshot': 'Oneshot',
  };

  /// All known genres and tags that can be matched from a search query.
  static final List<String> knownTags = [
    ...browseGenres,
    "Boys' Love",
    "Girls' Love",
    'Shounen',
    'Seinen',
    'Shoujo',
    'Josei',
    'Ecchi',
    'Harem',
    'Mecha',
    'Historical',
    'Webtoon',
    'Oneshot',
  ];

  static String normalize(String s) =>
      s.toLowerCase().replaceAll(_nonAlnum, ' ').replaceAll(_spaces, ' ').trim();

  static String compact(String s) => s.toLowerCase().replaceAll(_nonAlnum, '');

  /// Damerau-Levenshtein distance (supports adjacent transpositions like
  /// `aciton` -> `action` as edit distance 1).
  static int editDistance(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    final m = a.length;
    final n = b.length;
    final d = List.generate(m + 1, (_) => List<int>.filled(n + 1, 0));
    for (var i = 0; i <= m; i++) {
      d[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      d[0][j] = j;
    }
    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var val = min(
          min(d[i - 1][j] + 1, d[i][j - 1] + 1),
          d[i - 1][j - 1] + cost,
        );
        if (i > 1 &&
            j > 1 &&
            a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          val = min(val, d[i - 2][j - 2] + cost);
        }
        d[i][j] = val;
      }
    }
    return d[m][n];
  }

  /// Maximum allowed typos for a token of length [len].
  static int maxTyposForLength(int len) {
    if (len <= 2) return 0;
    if (len <= 5) return 1;
    return 2;
  }

  /// Returns a match score in `[0.0, 1.0]` for [query] against [candidate].
  /// `0.0` means no match.
  static double score(String query, String candidate) {
    final q = normalize(query);
    if (q.isEmpty) return 1.0;
    final c = normalize(candidate);
    if (c.isEmpty) return 0.0;

    if (c == q) return 1.0;
    if (c.startsWith(q)) return 0.95;
    if (c.contains(q)) return 0.88;

    final qCompact = compact(query);
    final cCompact = compact(candidate);
    if (qCompact.isNotEmpty && cCompact.contains(qCompact)) return 0.85;

    final qTokens = q.split(' ').where((t) => t.isNotEmpty).toList();
    final cTokens = c.split(' ').where((t) => t.isNotEmpty).toList();
    if (qTokens.isEmpty || cTokens.isEmpty) return 0.0;

    var totalScore = 0.0;
    for (final qt in qTokens) {
      var bestToken = 0.0;
      final allowed = maxTyposForLength(qt.length);
      for (final ct in cTokens) {
        if (ct == qt) {
          bestToken = 1.0;
          break;
        }
        if (ct.startsWith(qt)) {
          bestToken = bestToken < 0.9 ? 0.9 : bestToken;
          continue;
        }
        if (ct.contains(qt)) {
          bestToken = bestToken < 0.82 ? 0.82 : bestToken;
          continue;
        }
        if (allowed > 0 && (ct.length - qt.length).abs() <= allowed) {
          final dist = editDistance(qt, ct);
          if (dist <= allowed) {
            final s = 1.0 - (dist / (qt.length + 1));
            if (s > bestToken) bestToken = s;
          }
        }
      }
      if (bestToken == 0.0) {
        // Fallback: check compact whole-string edit distance for single-token queries
        // like "onepiece" vs "One Piece" or "bersrk" vs "Berserk".
        if (qTokens.length == 1 && qCompact.length >= 4) {
          final allowedWhole = maxTyposForLength(qCompact.length);
          if ((cCompact.length - qCompact.length).abs() <= allowedWhole + 2) {
            final dist = editDistance(qCompact, cCompact);
            if (dist <= allowedWhole) {
              return (0.75 - dist * 0.1).clamp(0.4, 0.75);
            }
          }
        }
        return 0.0;
      }
      totalScore += bestToken;
    }

    return (totalScore / qTokens.length).clamp(0.0, 0.99);
  }

  /// True when [query] matches any of [fields] with typo tolerance.
  static bool matchesAny(String query, Iterable<String> fields) {
    final q = query.trim();
    if (q.isEmpty) return true;
    for (final f in fields) {
      if (score(q, f) >= 0.45) return true;
    }
    return false;
  }

  /// Resolves [query] to a known genre or tag (even with typos or shorthand),
  /// or returns null if [query] does not look like a genre/tag.
  /// [extra]: tags a source offers on top of [knownTags]; matched exactly
  /// only (no typo tolerance: "milk" must not become "milf").
  static String? matchGenreTag(String query, {Iterable<String> extra = const []}) {
    final q = normalize(query);
    if (q.isEmpty) return null;
    final comp = compact(query);
    final alias = _genreAliases[comp];
    if (alias != null) return alias;
    for (final tag in extra) {
      if (compact(tag) == comp) return tag;
    }

    String? bestTag;
    var bestScore = 0.0;
    for (final tag in knownTags) {
      final tNorm = normalize(tag);
      final tComp = compact(tag);
      if (tNorm == q || tComp == comp) return tag;
      final allowed = maxTyposForLength(comp.length);
      if (allowed > 0 && (tComp.length - comp.length).abs() <= allowed) {
        final dist = editDistance(comp, tComp);
        if (dist <= allowed) {
          final s = 1.0 - (dist / (tComp.length + 1));
          if (s > bestScore) {
            bestScore = s;
            bestTag = tag;
          }
        }
      }
    }
    return bestScore >= 0.6 ? bestTag : null;
  }
}
