/// The filter language of the Discover filter sheet. Pure (no storage, no
/// network), shared by normal Discover and Incognito: the same text gives
/// the same filter in both, and nothing here remembers what was typed.
library;

enum CompareOp {
  gt('>'),
  lt('<'),
  gte('>='),
  lte('<='),
  eq('=');

  const CompareOp(this.symbol);
  final String symbol;
}

/// A number test written like `>2024`, `<=20`, `=2020` or just `2020`.
class NumberFilter {
  const NumberFilter(this.op, this.value);
  final CompareOp op;
  final int value;

  /// Parses [raw]; null when empty or not understood. Spaces and
  /// parentheses are ignored, so `(>2024)` and `> 2024` work too.
  static NumberFilter? parse(String raw) {
    final s = raw.replaceAll(RegExp(r'[()\s]'), '');
    if (s.isEmpty) return null;
    final m = RegExp(r'^(>=|<=|=>|=<|>|<|=)?(\d{1,9})$').firstMatch(s);
    if (m == null) return null;
    final op = switch (m.group(1)) {
      '>' => CompareOp.gt,
      '<' => CompareOp.lt,
      '>=' || '=>' => CompareOp.gte,
      '<=' || '=<' => CompareOp.lte,
      _ => CompareOp.eq,
    };
    return NumberFilter(op, int.parse(m.group(2)!));
  }

  bool matches(num v) => switch (op) {
        CompareOp.gt => v > value,
        CompareOp.lt => v < value,
        CompareOp.gte => v >= value,
        CompareOp.lte => v <= value,
        CompareOp.eq => v == value,
      };

  /// `>2024`; `=` is left off for plain numbers.
  String get text => op == CompareOp.eq ? '$value' : '${op.symbol}$value';

  @override
  bool operator ==(Object other) =>
      other is NumberFilter && other.op == op && other.value == value;

  @override
  int get hashCode => Object.hash(op, value);
}

/// What a source tells about one series. A null field means the source
/// doesn't expose it (see [MetadataFilter.matches]).
class SeriesMeta {
  const SeriesMeta({
    this.tags,
    this.artists,
    this.circles,
    this.characters,
    this.collections,
    this.scanlators,
    this.conventions,
    this.uploadedYear,
    this.pages,
    this.type,
  });
  final Set<String>? tags,
      artists,
      circles,
      characters,
      collections,
      scanlators,
      conventions;
  final int? uploadedYear;
  final int? pages;
  final String? type;
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Splits `a, b ,, c` into trimmed, non-empty, de-duplicated (ignoring
/// case) tokens, keeping the first spelling and the order.
List<String> splitTokens(String raw) {
  final seen = <String>{};
  final out = <String>[];
  for (final part in raw.split(',')) {
    final t = part.trim();
    if (t.isNotEmpty && seen.add(t.toLowerCase())) out.add(t);
  }
  return out;
}

/// The tag being typed in the Tags field: after the last comma, trimmed,
/// without its leading `-`.
String activeTagToken(String text) {
  final t = text.substring(text.lastIndexOf(',') + 1).trim();
  return t.startsWith('-') ? t.substring(1).trim() : t;
}

/// [text] with the tag being typed replaced by [tag] (a leading `-` is
/// kept), ready for the next one: `action, -ec` + `Ecchi` -> `action, -Ecchi, `.
String completeTagToken(String text, String tag) {
  final i = text.lastIndexOf(',') + 1;
  final minus = text.substring(i).trimLeft().startsWith('-') ? '-' : '';
  return '${text.substring(0, i)}${i > 0 ? ' ' : ''}$minus$tag, ';
}

/// The criteria from the filter sheet.
///
/// - **Tags**: comma-separated. A token starting with `-` excludes it
///   (`action, -ecchi`). A lone `-` is ignored; a tag in both lists is only
///   excluded. The dash means exclusion for Tags only: in the other text
///   fields it is part of the text.
/// - **Artists, Circles, Characters, Collections, Scanlators, Conventions**:
///   comma-separated names.
/// - **Uploaded** (year) and **Pages**: see [NumberFilter].
/// - **Types**: Manga, Manhwa, Manhua, Comic (by label).
class MetadataFilter {
  const MetadataFilter({
    this.tags = const [],
    this.excludeTags = const [],
    this.artists = const [],
    this.circles = const [],
    this.characters = const [],
    this.collections = const [],
    this.scanlators = const [],
    this.conventions = const [],
    this.uploaded,
    this.pages,
    this.types = const [],
  });

  static const empty = MetadataFilter();

  final List<String> tags, excludeTags;
  final List<String> artists,
      circles,
      characters,
      collections,
      scanlators,
      conventions;
  final NumberFilter? uploaded, pages;
  final List<String> types;

  factory MetadataFilter.parse({
    String tags = '',
    String artists = '',
    String circles = '',
    String characters = '',
    String collections = '',
    String scanlators = '',
    String conventions = '',
    String uploaded = '',
    String pages = '',
    Iterable<String> types = const [],
  }) {
    final include = <String>[], exclude = <String>[];
    for (final t in splitTokens(tags)) {
      if (t.startsWith('-')) {
        final name = t.substring(1).trim();
        if (name.isNotEmpty) exclude.add(name);
      } else {
        include.add(t);
      }
    }
    final excludedKeys = {for (final e in exclude) _norm(e)};
    return MetadataFilter(
      tags: [for (final t in include) if (!excludedKeys.contains(_norm(t))) t],
      excludeTags: exclude,
      artists: splitTokens(artists),
      circles: splitTokens(circles),
      characters: splitTokens(characters),
      collections: splitTokens(collections),
      scanlators: splitTokens(scanlators),
      conventions: splitTokens(conventions),
      uploaded: NumberFilter.parse(uploaded),
      pages: NumberFilter.parse(pages),
      types: [...types],
    );
  }

  bool get isEmpty =>
      tags.isEmpty &&
      excludeTags.isEmpty &&
      artists.isEmpty &&
      circles.isEmpty &&
      characters.isEmpty &&
      collections.isEmpty &&
      scanlators.isEmpty &&
      conventions.isEmpty &&
      uploaded == null &&
      pages == null &&
      types.isEmpty;

  bool get isNotEmpty => !isEmpty;

  /// How many fields are in use (for a badge).
  int get activeCount => [
        tags.isNotEmpty || excludeTags.isNotEmpty,
        artists.isNotEmpty,
        circles.isNotEmpty,
        characters.isNotEmpty,
        collections.isNotEmpty,
        scanlators.isNotEmpty,
        conventions.isNotEmpty,
        uploaded != null,
        pages != null,
        types.isNotEmpty,
      ].where((x) => x).length;

  /// The Tags field as typed: `action, -ecchi`.
  String get tagsText => [...tags, for (final t in excludeTags) '-$t'].join(', ');

  /// The same filter with [tag] added to the included tags (no repeat).
  MetadataFilter withTag(String tag) {
    final k = _norm(tag);
    if (k.isEmpty ||
        tags.any((t) => _norm(t) == k) ||
        excludeTags.any((t) => _norm(t) == k)) {
      return this;
    }
    return copyWith(tags: [...tags, tag]);
  }

  MetadataFilter copyWith({List<String>? tags, List<String>? excludeTags}) =>
      MetadataFilter(
        tags: tags ?? this.tags,
        excludeTags: excludeTags ?? this.excludeTags,
        artists: artists,
        circles: circles,
        characters: characters,
        collections: collections,
        scanlators: scanlators,
        conventions: conventions,
        uploaded: uploaded,
        pages: pages,
        types: types,
      );

  /// A stable text for cache keys.
  String get signature => [
        tags.join(','),
        excludeTags.join(','),
        artists.join(','),
        circles.join(','),
        characters.join(','),
        collections.join(','),
        scanlators.join(','),
        conventions.join(','),
        uploaded?.text ?? '',
        pages?.text ?? '',
        types.join(','),
      ].join('|').toLowerCase();

  /// Whether a series with [m] passes. A criterion on something the source
  /// doesn't expose (a null field in [m]) can't be checked, so it doesn't
  /// hide the series: [matches] only rejects what it can see is wrong.
  ///
  /// Tags must all be present and none of [excludeTags]; the other name
  /// fields need one of the given names (matched anywhere in the name,
  /// ignoring case and punctuation); numbers use [NumberFilter].
  bool matches(SeriesMeta m) {
    final have = m.tags;
    if (have != null) {
      final keys = {for (final t in have) _norm(t)};
      for (final t in tags) {
        if (!keys.contains(_norm(t))) return false;
      }
      for (final t in excludeTags) {
        if (keys.contains(_norm(t))) return false;
      }
    }
    bool anyOf(List<String> wanted, Set<String>? values) {
      if (wanted.isEmpty || values == null) return true;
      final v = [for (final x in values) _norm(x)];
      return wanted.any((w) {
        final k = _norm(w);
        return k.isNotEmpty && v.any((x) => x.contains(k));
      });
    }

    if (!anyOf(artists, m.artists) ||
        !anyOf(circles, m.circles) ||
        !anyOf(characters, m.characters) ||
        !anyOf(collections, m.collections) ||
        !anyOf(scanlators, m.scanlators) ||
        !anyOf(conventions, m.conventions)) {
      return false;
    }
    final y = m.uploadedYear, pg = m.pages;
    if (uploaded != null && y != null && !uploaded!.matches(y)) return false;
    if (pages != null && pg != null && !pages!.matches(pg)) return false;
    final ty = m.type;
    if (types.isNotEmpty && ty != null) {
      if (!types.any((t) => _norm(t) == _norm(ty))) return false;
    }
    return true;
  }
}
