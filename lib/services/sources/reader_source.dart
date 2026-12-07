import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/painting.dart';

import '../../models/reader.dart';
import '../../utils/metadata_filter.dart';

/// Somewhere Panel can read chapters from.
///
/// Panel can't run Mihon / Tachiyomi extension code (those are Android
/// apps built for Mihon's runtime). Instead it has its own small readers:
/// MangaDex through its public API, and website sources (the sites listed
/// by your extension repos) read directly when they use one of the common
/// manga site themes (Madara, MangaThemesia). See [SiteSource].
abstract class ReaderSource {
  /// Stable id saved with each title: `mangadex`, or `site:<origin>`.
  String get id;
  String get name;
  String get lang;

  /// Headers images need (some sites refuse images without a Referer).
  Map<String, String> get imageHeaders;

  Future<List<SourceSeries>> search(String query);

  /// Newest first.
  Future<List<ChapterInfo>> chapters(String seriesKey);

  /// Image URLs, in reading order.
  Future<List<String>> pages(ChapterInfo chapter);
}

/// The quick lists every source can show in Discover.
enum BrowseSort {
  latest('Latest'),
  trending('Trending'),
  popular('Popular'),
  top('Top');

  const BrowseSort(this.label);
  final String label;
}

/// Genres offered as a Discover filter. Each source matches them against
/// its own genre / tag names (case and punctuation don't matter).
const browseGenres = [
  'Action',
  'Adventure',
  'Comedy',
  'Doujinshi',
  'Drama',
  'Fantasy',
  'Horror',
  'Isekai',
  'Martial Arts',
  'Mystery',
  'Psychological',
  'Romance',
  'School Life',
  'Sci-Fi',
  'Slice of Life',
  'Sports',
  'Supernatural',
  'Thriller',
  'Tragedy',
];

/// "Slice of Life" == "slice-of-life" == "Slice of life".
String genreKey(String s) => s.toLowerCase().replaceAll(_genreKeyChars, '');
final _genreKeyChars = RegExp(r'[^a-z0-9]');

/// Merges [extra] genre / tag names after [base], dropping repeats (same
/// [genreKey]) and blanks. [extra] is sorted A–Z; [base] keeps its order.
List<String> mergeGenres(Iterable<String> base, Iterable<String> extra) {
  final seen = <String>{};
  final out = <String>[];
  for (final g in base) {
    if (seen.add(genreKey(g))) out.add(g);
  }
  final more = <String>[];
  for (final g in extra) {
    final t = g.trim();
    if (t.isEmpty || !seen.add(genreKey(t))) continue;
    more.add(t);
  }
  more.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return out..addAll(more);
}

/// A source that can name the genres / tags it can filter by (including
/// adult ones its extension offers), so Discover isn't limited to
/// [browseGenres].
abstract interface class GenreSource {
  Future<List<String>> genres();
}

/// One page of a Discover list.
class BrowsePage {
  const BrowsePage(this.series,
      {this.hasNextPage = false,
      this.genreApplied = true,
      this.unsupported = const {}});

  final List<SourceSeries> series;
  final bool hasNextPage;

  /// False when a genre / tag was asked for but this source has no way to
  /// filter by any of it (the list is then unfiltered, and Discover leaves
  /// it out or, if asked, searches it by the genre's name). A source that
  /// applied some of the tags stays true; the rest is in [unsupported].
  final bool genreApplied;

  /// Filter-sheet fields (`Tags`, `Artists`, `Uploaded`…) this source has
  /// no way to apply; the list ignores them. Empty for a plain browse.
  final Set<String> unsupported;
}

/// A source Discover can list: [BrowseSort] lists, search, and a genre
/// filter, page by page ([page] starts at 1).
abstract interface class BrowsableSource {
  Future<BrowsePage> browse({
    BrowseSort sort = BrowseSort.latest,
    String query = '',
    String? genre,
    int page = 1,
  });
}

/// A source that can apply the filter sheet's fields itself (tags with
/// exclusions, artists…, as far as it has a way to). What it can't apply
/// comes back in [BrowsePage.unsupported].
abstract interface class FilterableSource {
  Future<BrowsePage> browseWith({
    BrowseSort sort = BrowseSort.latest,
    String query = '',
    required MetadataFilter filter,
    int page = 1,
  });
}

/// Browses [s] with [filter]: through [FilterableSource] when it can,
/// otherwise a plain [BrowsableSource] list narrowed by the first included
/// tag (its genre filter) and every other field reported unsupported.
Future<BrowsePage> browseFiltered(ReaderSource s,
    {required BrowseSort sort,
    required String query,
    required MetadataFilter filter,
    required int page}) async {
  if (s is FilterableSource) {
    return (s as FilterableSource)
        .browseWith(sort: sort, query: query, filter: filter, page: page);
  }
  final browsable = s as BrowsableSource;
  final first = filter.tags.isEmpty ? null : filter.tags.first;
  final p = await browsable.browse(
      sort: sort, query: query, genre: first, page: page);
  return BrowsePage(p.series,
      hasNextPage: p.hasNextPage,
      // Only excluded tags: a plain list can't honour them, so none applied.
      genreApplied: first != null ? p.genreApplied : filter.excludeTags.isEmpty,
      unsupported: unsupportedFields(filter, appliedFirstTag: first != null && p.genreApplied));
}

/// Names of the filter-sheet fields in use that a source with only a
/// genre filter can't apply.
Set<String> unsupportedFields(MetadataFilter f, {bool appliedFirstTag = false}) => {
      if (f.excludeTags.isNotEmpty ||
          f.tags.length > (appliedFirstTag ? 1 : 0))
        'Tags',
      if (f.artists.isNotEmpty) 'Artists',
      if (f.circles.isNotEmpty) 'Circles',
      if (f.characters.isNotEmpty) 'Characters',
      if (f.collections.isNotEmpty) 'Collections',
      if (f.scanlators.isNotEmpty) 'Scanlators',
      if (f.conventions.isNotEmpty) 'Conventions',
      if (f.uploaded != null) 'Uploaded',
      if (f.pages != null) 'Pages',
      if (f.types.isNotEmpty) 'Types',
    };

/// A previously saved link that is intentionally unavailable in the Play build.
class UnavailableSource implements ReaderSource {
  UnavailableSource({
    required this.name,
    required this.lang,
    required this.reason,
  });

  @override
  final String name;
  @override
  final String lang;
  final String reason;

  @override
  String get id => 'unavailable:$name';

  @override
  Map<String, String> get imageHeaders => const {};

  @override
  Future<List<SourceSeries>> search(String query) =>
      Future.error(SourceException(reason));

  @override
  Future<List<ChapterInfo>> chapters(String seriesKey) =>
      Future.error(SourceException(reason));

  @override
  Future<List<String>> pages(ChapterInfo chapter) =>
      Future.error(SourceException(reason));
}

/// A source that can tell the cover of one of its series.
abstract interface class CoverSource {
  /// The cover of [seriesKey] (named [title] in your list), or null.
  Future<String?> seriesCover(String seriesKey, {String? title});
}

/// A source that can tell the genres / tags of one of its series.
abstract interface class TagsSource {
  Future<List<String>> seriesTags(String seriesKey, {String? title});
}

/// A friendly message about a source that didn't work.
class SourceException implements Exception {
  const SourceException(this.message, {this.offline = false});
  final String message;

  /// The phone has no connection (as opposed to the site misbehaving).
  final bool offline;

  @override
  String toString() => message;
}

/// Turns low-level errors (sockets, timeouts, HTTP/Cloudflare blocks) into a [SourceException].
SourceException sourceError(Object e, String sourceName) {
  if (e is SourceException) return e;
  final s = e.toString();
  final lower = s.toLowerCase();
  if (s.contains('SocketException') ||
      s.contains('Failed host lookup') ||
      s.contains('ClientException') ||
      s.contains('HandshakeException')) {
    return SourceException(
        "Couldn't reach $sourceName. Check your connection or try another source.",
        offline: true);
  }
  if (s.contains('TimeoutException') || lower.contains('timed out')) {
    return SourceException('$sourceName is taking too long. Try again or pick another source.');
  }
  if (lower.contains('cloudflare') || lower.contains('cf-ray') || lower.contains('just a moment')) {
    return SourceException('$sourceName is behind a Cloudflare check. Try another source.');
  }
  if (lower.contains('403') || lower.contains('forbidden')) {
    return SourceException('$sourceName blocked this request. Try another source.');
  }
  if (lower.contains('404') || lower.contains('not found')) {
    return SourceException("Couldn't find this on $sourceName. Try another source.");
  }
  if (lower.contains('429') || lower.contains('too many requests')) {
    return SourceException('$sourceName is busy right now. Wait a moment and try again.');
  }
  if (lower.contains('500') || lower.contains('502') || lower.contains('503') || lower.contains('504')) {
    return SourceException('$sourceName is temporarily unavailable. Try again or pick another source.');
  }
  return SourceException("$sourceName couldn't load right now. Try again or pick another source.");
}

/// A source that loads page images itself instead of a plain GET: Mihon
/// extensions, which need their own HTTP client (cookies, interceptors,
/// per-page headers). The reader and downloads check for this.
abstract interface class ImageFetcher {
  /// Same as [ReaderSource.id]; keys the image cache.
  String get id;

  /// [url] is one of the strings [ReaderSource.pages] returned.
  Future<FetchedImage> fetchImage(String url);
}

class FetchedImage {
  const FetchedImage(this.bytes, {this.contentType});
  final Uint8List bytes;

  /// e.g. `image/webp`, when the server said.
  final String? contentType;
}

/// Shows an image from an [ImageFetcher] (like NetworkImage does for URLs).
/// [attempt] is part of the key so "Retry" really loads it again.
class FetchedImageProvider extends ImageProvider<FetchedImageProvider> {
  const FetchedImageProvider(this.url, this.fetcher, {this.attempt = 0});

  final String url;
  final ImageFetcher fetcher;
  final int attempt;

  @override
  Future<FetchedImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<FetchedImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
          FetchedImageProvider key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _load(decode),
        scale: 1.0,
        debugLabel: 'FetchedImage',
      );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final image = await fetcher.fetchImage(url);
    if (image.bytes.isEmpty) throw const SourceException('Empty image');
    return decode(await ui.ImmutableBuffer.fromUint8List(image.bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is FetchedImageProvider &&
      other.url == url &&
      other.attempt == attempt &&
      other.fetcher.id == fetcher.id;

  @override
  int get hashCode => Object.hash(url, attempt, fetcher.id);
}
