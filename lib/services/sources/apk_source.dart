import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../../app_flavor.dart';
import '../../models/reader.dart';
import '../mangadex.dart' show normalizeTitle;
import '../series_tags.dart';
import '../../utils/metadata_filter.dart';
import 'reader_source.dart';

/// A source from a Mihon / Tachiyomi extension installed on the phone, run
/// natively by Panel's Android side (android/app/src/main/kotlin). Android
/// only; on other platforms these sources simply don't exist.
///
/// A series' key is the extension's own manga url and a chapter's key its
/// chapter url (relative to the site, as Mihon stores them). Page "urls" are
/// tokens for [fetchImage], which loads them with the extension's own client.
class ApkSource
    implements
        ReaderSource,
        ImageFetcher,
        BrowsableSource,
        CoverSource,
        GenreSource,
        FilterableSource {
  ApkSource({
    required this.sourceId,
    required this.name,
    required this.lang,
    this.baseUrl,
    this.pkg = '',
    this.extName = '',
    this.version = '',
    this.supportsLatest = false,
    this.nsfw = false,
    Map<String, String> headers = const {},
  })  : _headers = headers,
        available = true;

  /// A saved link whose extension isn't loaded here (uninstalled, not
  /// trusted, or not on Android). Every call explains that.
  ApkSource.missing({
    required String id,
    required this.name,
    required this.lang,
    this.baseUrl,
  })  : sourceId = id.startsWith(prefix) ? id.substring(prefix.length) : id,
        pkg = '',
        extName = '',
        version = '',
        supportsLatest = false,
        nsfw = false,
        _headers = const {},
        available = false;

  static ApkSource? fromMap(Object? m) {
    if (m is! Map) return null;
    final id = m['id'], name = m['name'];
    if (id is! String || name is! String) return null;
    final headers = m['headers'];
    return ApkSource(
      sourceId: id,
      name: name,
      lang: '${m['lang'] ?? ''}',
      baseUrl: m['baseUrl'] as String?,
      pkg: '${m['pkg'] ?? ''}',
      extName: '${m['extName'] ?? ''}',
      version: '${m['version'] ?? ''}',
      supportsLatest: m['supportsLatest'] == true,
      nsfw: m['nsfw'] == true,
      headers: headers is Map
          ? {for (final e in headers.entries) '${e.key}': '${e.value}'}
          : const {},
    );
  }

  static const prefix = 'apk:';
  static String idFor(String sourceId) => '$prefix$sourceId';

  /// Mihon's 64-bit source id, as a string.
  final String sourceId;
  @override
  final String name;
  @override
  final String lang;
  final String? baseUrl;

  /// The extension app it comes from.
  final String pkg;
  final String extName;

  /// The extension app's version name.
  final String version;
  final bool supportsLatest;
  final bool nsfw;
  final bool available;
  final Map<String, String> _headers;

  @override
  String get id => idFor(sourceId);

  /// The extension's own request headers (User-Agent, Referer…).
  @override
  Map<String, String> get imageHeaders => _headers;

  // ---- Search ----

  @override
  Future<List<SourceSeries>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    return (await searchPage(q)).series;
  }

  /// One page of search results. [filters] are states for [filters()], in
  /// the same order (null = leave that filter as is).
  Future<ApkMangasPage> searchPage(String query,
          {int page = 1, List<Object?>? filters}) =>
      _page({
        'mode': 'search',
        'query': query,
        'page': page,
        if (filters != null) 'filters': filters,
      });

  Future<ApkMangasPage> popular({int page = 1}) =>
      _page({'mode': 'popular', 'page': page});

  Future<ApkMangasPage> latest({int page = 1}) =>
      _page({'mode': 'latest', 'page': page});

  /// The source's search filters, as plain maps (see FilterCodec.kt).
  Future<List<Map<Object?, Object?>>> filters() async {
    final raw = await _call('getFilterList', {'sourceId': sourceId});
    return [for (final f in (raw as List?) ?? const []) if (f is Map) f];
  }

  /// Filters per source, asked once per session.
  static final _filterCache = <String, List<Map<Object?, Object?>>>{};

  Future<List<Map<Object?, Object?>>> _cachedFilters() async {
    final hit = _filterCache[sourceId];
    if (hit != null) return hit;
    try {
      return _filterCache[sourceId] = await filters();
    } on SourceException catch (e) {
      if (e.offline) rethrow;
      return const []; // no filters: lists still work, unfiltered
    }
  }

  @override
  Future<List<String>> genres() async {
    try {
      return genreNames(await _cachedFilters());
    } catch (_) {
      return const [];
    }
  }

  static final _tagSelect = RegExp(r'genre|tag|theme|categor');
  static final _notGenreGroup =
      RegExp(r'status|sort|order|lang|year|rating|score|chapter|publication|translat');

  /// Every genre / tag a source's [filters] can pick: checkbox and tristate
  /// children of groups (nested too, bar status / sort-like groups), and the
  /// options of genre / tag / theme selects. Nothing is capped or dropped
  /// here. Public for tests.
  static List<String> genreNames(List<Map<Object?, Object?>> filters) {
    final out = <String>[];
    void walk(List children, {required bool inGroup}) {
      for (final c in children) {
        if (c is! Map) continue;
        final type = c['type'];
        final name = '${c['name'] ?? ''}';
        final key = genreKey(name);
        if (type == 'group') {
          if (_notGenreGroup.hasMatch(key)) continue;
          walk((c['filters'] as List?) ?? const [], inGroup: true);
        } else if ((type == 'checkbox' || type == 'tristate') && inGroup) {
          if (key.isNotEmpty) out.add(name.trim());
        } else if (type == 'select' && _tagSelect.hasMatch(key)) {
          for (final v in (c['values'] as List?) ?? const []) {
            final k = genreKey('$v');
            if (k.isEmpty || k == 'any' || k == 'all' || k == 'none') continue;
            out.add('$v'.trim());
          }
        }
      }
    }

    walk(filters, inGroup: false);
    return mergeGenres(const [], out);
  }

  /// The state list that ticks the child of [children] named [want] (a
  /// [genreKey]), looking in nested groups too; null if there is none.
  static List<Object?>? _groupState(List children, String want) {
    for (var j = 0; j < children.length; j++) {
      final c = children[j];
      if (c is! Map) continue;
      final type = c['type'];
      if ((type == 'checkbox' || type == 'tristate') &&
          genreKey('${c['name'] ?? ''}') == want) {
        final st = List<Object?>.filled(children.length, null);
        // Checkbox on, or tristate "include" (1).
        st[j] = type == 'checkbox' ? true : 1;
        return st;
      }
    }
    for (var j = 0; j < children.length; j++) {
      final c = children[j];
      if (c is Map && c['type'] == 'group') {
        final inner = _groupState((c['filters'] as List?) ?? const [], want);
        if (inner != null) {
          final st = List<Object?>.filled(children.length, null);
          st[j] = inner;
          return st;
        }
      }
    }
    return null;
  }

  @override
  Future<BrowsePage> browse({
    BrowseSort sort = BrowseSort.latest,
    String query = '',
    String? genre,
    int page = 1,
  }) async {
    final q = query.trim();
    // The extension's own lists, when nothing else is asked for.
    if (q.isEmpty && genre == null && sort != BrowseSort.top) {
      final p = (sort == BrowseSort.latest || sort == BrowseSort.trending) &&
              supportsLatest
          ? await latest(page: page)
          : await popular(page: page);
      return BrowsePage(p.series,
          hasNextPage: p.hasNextPage && p.series.isNotEmpty);
    }
    final st = filterStates(await _cachedFilters(), genre: genre, sort: sort);
    if (q.isEmpty && !st.genre && !st.sort) {
      // No filter to sort or pick a genre with: the popular list.
      final p = await popular(page: page);
      return BrowsePage(p.series,
          hasNextPage: p.hasNextPage && p.series.isNotEmpty,
          genreApplied: genre == null);
    }
    final p = await searchPage(q,
        page: page, filters: st.genre || st.sort ? st.states : null);
    return BrowsePage(p.series,
        hasNextPage: p.hasNextPage && p.series.isNotEmpty,
        genreApplied: genre == null || st.genre);
  }

  @override
  Future<BrowsePage> browseWith({
    BrowseSort sort = BrowseSort.latest,
    String query = '',
    required MetadataFilter filter,
    int page = 1,
  }) async {
    final q = query.trim();
    final wantsTags = filter.tags.isNotEmpty || filter.excludeTags.isNotEmpty;
    final r = metadataStates(await _cachedFilters(), filter, sort: sort);
    if (!r.applied && q.isEmpty) {
      // Nothing of the filter could be set: the plain popular list.
      final p = await popular(page: page);
      return BrowsePage(p.series,
          hasNextPage: p.hasNextPage && p.series.isNotEmpty,
          genreApplied: !wantsTags,
          unsupported: r.unsupported);
    }
    final p = await searchPage(q,
        page: page, filters: r.applied || r.sortApplied ? r.states : null);
    return BrowsePage(p.series,
        hasNextPage: p.hasNextPage && p.series.isNotEmpty,
        genreApplied: !wantsTags || r.applied,
        unsupported: r.unsupported);
  }

  /// Filter states that apply the filter sheet's [f] (and the order for
  /// [sort]) to a source's [filters]:
  ///
  /// - Tags: checkbox / tristate children of groups (nested too): included
  ///   ones on (tristate "include"), excluded ones as tristate "exclude";
  ///   a checkbox can't exclude, so that tag is unsupported. A tag select
  ///   takes the first included tag it has.
  /// - Types: a "type" select's option or checkbox children named for it.
  /// - Artists… Conventions, Uploaded, Pages: a text filter whose name fits
  ///   (artist / author, circle, character, collection / parody, scanlator /
  ///   group, convention / event, uploaded / year, page); the names are
  ///   joined with ", ".
  /// - Anything with no matching control is in [unsupported].
  ///
  /// [applied] says some field was set; [sortApplied] that the order was.
  /// Public for tests.
  static ({
    List<Object?> states,
    Set<String> unsupported,
    bool applied,
    bool sortApplied,
  }) metadataStates(List<Map<Object?, Object?>> filters, MetadataFilter f,
      {BrowseSort? sort}) {
    final base = filterStates(filters, sort: sort);
    final states = List<Object?>.of(base.states);
    final want = <String, int>{
      for (final t in f.tags) genreKey(t): 1,
      for (final t in f.excludeTags) genreKey(t): 2,
    };
    final typeWant = {for (final t in f.types) genreKey(t)};
    final done = <String>{};
    final doneTypes = <String>{};
    var applied = false;

    // Text-field criteria: label -> (name pattern, text to type, used).
    final texts = <(String, RegExp, String)>[
      if (f.artists.isNotEmpty)
        ('Artists', RegExp(r'artist|author|mangaka'), f.artists.join(', ')),
      if (f.circles.isNotEmpty)
        ('Circles', RegExp(r'circle|studio'), f.circles.join(', ')),
      if (f.characters.isNotEmpty)
        ('Characters', RegExp(r'character'), f.characters.join(', ')),
      if (f.collections.isNotEmpty)
        ('Collections', RegExp(r'collection|parody|series'), f.collections.join(', ')),
      if (f.scanlators.isNotEmpty)
        ('Scanlators', RegExp(r'scanlat|group|translat'), f.scanlators.join(', ')),
      if (f.conventions.isNotEmpty)
        ('Conventions', RegExp(r'convention|event'), f.conventions.join(', ')),
      if (f.uploaded != null)
        ('Uploaded', RegExp(r'upload|year|date'), f.uploaded!.text),
      if (f.pages != null) ('Pages', RegExp(r'page'), f.pages!.text),
    ];
    final textDone = <String>{};

    for (var i = 0; i < filters.length; i++) {
      final fl = filters[i];
      final type = fl['type'];
      final name = genreKey('${fl['name'] ?? ''}');
      if (type == 'group' && !_notGenreGroup.hasMatch(name)) {
        final st = _tickGroup((fl['filters'] as List?) ?? const [], want,
            typeWant, done, doneTypes);
        if (st != null) {
          states[i] = st;
          applied = true;
        }
      } else if (type == 'select') {
        final vs = [for (final v in (fl['values'] as List?) ?? const []) '$v'];
        if (typeWant.isNotEmpty && name.contains('type')) {
          final j = vs.indexWhere((v) => typeWant.contains(genreKey(v)));
          if (j >= 0) {
            states[i] = j;
            doneTypes.add(genreKey(vs[j]));
            applied = true;
            continue;
          }
        }
        if (_tagSelect.hasMatch(name)) {
          for (final t in f.tags) {
            final j = vs.indexWhere((v) => genreKey(v) == genreKey(t));
            if (j >= 0 && !done.contains(genreKey(t))) {
              states[i] = j;
              done.add(genreKey(t));
              applied = true;
              break;
            }
          }
        }
      } else if (type == 'text') {
        for (final (label, pattern, text) in texts) {
          if (textDone.contains(label) || !pattern.hasMatch(name)) continue;
          states[i] = text;
          textDone.add(label);
          applied = true;
          break;
        }
      }
    }

    // Tag-only sources (a "Tags" text box, no checkboxes): type the included
    // tags there. Excludes stay unsupported: no way to know the syntax.
    final left = [for (final t in f.tags) if (!done.contains(genreKey(t))) t];
    if (left.isNotEmpty) {
      final i = tagTextIndex(filters, states);
      if (i >= 0) {
        states[i] = left.join(', ');
        done.addAll(left.map(genreKey));
        applied = true;
      }
    }

    final unsupported = <String>{
      if (f.tags.any((t) => !done.contains(genreKey(t))) ||
          f.excludeTags.any((t) => !done.contains(genreKey(t))))
        'Tags',
      if (typeWant.isNotEmpty && doneTypes.isEmpty) 'Types',
      for (final (label, _, _) in texts)
        if (!textDone.contains(label)) label,
    };
    return (
      states: states,
      unsupported: unsupported,
      applied: applied,
      sortApplied: base.sort,
    );
  }

  /// [_groupState] for many tags at once: ticks every child of [children]
  /// (nested groups too) that is in [want] (genre key -> 1 include, 2
  /// exclude) or [types]; keys found go into [done] / [doneTypes].
  static List<Object?>? _tickGroup(List children, Map<String, int> want,
      Set<String> types, Set<String> done, Set<String> doneTypes) {
    List<Object?>? st;
    List<Object?> make() => st ??= List<Object?>.filled(children.length, null);
    for (var j = 0; j < children.length; j++) {
      final c = children[j];
      if (c is! Map) continue;
      final t = c['type'];
      final k = genreKey('${c['name'] ?? ''}');
      if (t == 'checkbox' || t == 'tristate') {
        final mode = want[k];
        if (mode != null && !(t == 'checkbox' && mode == 2)) {
          make()[j] = t == 'checkbox' ? true : mode;
          done.add(k);
        } else if (types.contains(k)) {
          make()[j] = t == 'checkbox' ? true : 1;
          doneTypes.add(k);
        }
      } else if (t == 'group') {
        final inner = _tickGroup(
            (c['filters'] as List?) ?? const [], want, types, done, doneTypes);
        if (inner != null) make()[j] = inner;
      }
    }
    return st;
  }

  /// Filter states (see [searchPage]) that pick [genre] and the order for
  /// [sort], from a source's [filters]. [genre] / [sort] in the result say
  /// whether a filter for them was found. Public for tests.
  static ({List<Object?> states, bool genre, bool sort}) filterStates(
      List<Map<Object?, Object?>> filters,
      {String? genre,
      BrowseSort? sort}) {
    final states = List<Object?>.filled(filters.length, null);
    final want = genre == null ? null : genreKey(genre);
    var genreDone = want == null, sortDone = sort == null;
    List<String> values(Map f) =>
        [for (final v in (f['values'] as List?) ?? const []) '$v'];

    for (var i = 0; i < filters.length; i++) {
      final f = filters[i];
      final type = f['type'];
      final name = genreKey('${f['name'] ?? ''}');
      if (type == 'group' && !genreDone) {
        final child = _groupState((f['filters'] as List?) ?? const [], want!);
        if (child != null) {
          states[i] = child;
          genreDone = true;
        }
      } else if (type == 'select') {
        final vs = values(f);
        if (!genreDone && _tagSelect.hasMatch(name)) {
          final j = vs.indexWhere((v) => genreKey(v) == want);
          if (j >= 0) {
            states[i] = j;
            genreDone = true;
            continue;
          }
        }
        if (!sortDone && (name.contains('sort') || name.contains('order'))) {
          final j = sortIndex(vs, sort!);
          if (j >= 0) {
            states[i] = j;
            sortDone = true;
          }
        }
      } else if (type == 'sort' && !sortDone) {
        final j = sortIndex(values(f), sort!);
        if (j >= 0) {
          states[i] = {'index': j, 'ascending': false};
          sortDone = true;
        }
      }
    }
    if (!genreDone) {
      final i = tagTextIndex(filters, states);
      if (i >= 0) {
        states[i] = genre;
        genreDone = true;
      }
    }
    return (
      states: states,
      genre: genre != null && genreDone,
      sort: sort != null && sortDone,
    );
  }

  /// Index of the first free text filter that takes tags (named tag / genre /
  /// category...), or -1. [states] marks filters already in use.
  static int tagTextIndex(
      List<Map<Object?, Object?>> filters, List<Object?> states) {
    for (var i = 0; i < filters.length; i++) {
      if (filters[i]['type'] == 'text' &&
          states[i] == null &&
          _tagSelect.hasMatch(genreKey('${filters[i]['name'] ?? ''}'))) {
        return i;
      }
    }
    return -1;
  }

  /// The option in a sort filter's [values] that best fits [sort], or -1.
  static int sortIndex(List<String> values, BrowseSort sort) {
    final words = switch (sort) {
      BrowseSort.latest => const ['latest', 'update', 'new', 'recent'],
      BrowseSort.trending => const ['trend', 'hot', 'latest', 'update', 'new'],
      BrowseSort.popular => const ['popular', 'view', 'follow', 'read', 'bookmark'],
      BrowseSort.top => const ['rating', 'rated', 'score', 'top', 'rank', 'best'],
    };
    final lower = [for (final v in values) v.toLowerCase()];
    for (final w in words) {
      final i = lower.indexWhere((v) => v.contains(w));
      if (i >= 0) return i;
    }
    return -1;
  }

  @override
  Future<String?> seriesCover(String seriesKey, {String? title}) async {
    final t = title?.trim() ?? '';
    if (t.isEmpty) return null;
    final found = (await searchPage(t)).series;
    final k = normalizeTitle(t);
    final match = found.where((s) => s.key == seriesKey).firstOrNull ??
        (k.isEmpty
            ? null
            : found.where((s) => normalizeTitle(s.title) == k).firstOrNull);
    return match?.coverUrl;
  }

  Future<ApkMangasPage> _page(Map<String, Object?> args) async {
    final raw = await _call('searchManga', {'sourceId': sourceId, ...args});
    final m = raw is Map ? raw : const {};
    return ApkMangasPage(
      series: [
        for (final j in (m['mangas'] as List?) ?? const [])
          if (_series(j) case final s?) s,
      ],
      hasNextPage: m['hasNextPage'] == true,
    );
  }

  static SourceSeries? _series(Object? j) {
    if (j is! Map) return null;
    final url = j['url'], title = j['title'];
    if (url is! String || title is! String || title.trim().isEmpty) return null;
    final author = j['author'] as String?;
    return SourceSeries(
      key: url,
      title: title.trim(),
      coverUrl: (j['thumbnailUrl'] as String?)?.trim().nullIfEmpty,
      url: j['webUrl'] as String?,
      subtitle: author?.trim().nullIfEmpty,
      tags: cleanTags([if (j['genre'] case final String g) g]),
    );
  }

  // ---- Reading ----

  @override
  Future<List<ChapterInfo>> chapters(String seriesKey) async {
    final raw = await _call('getChapterList', {
      'sourceId': sourceId,
      'mangaUrl': seriesKey,
    });
    return [
      for (final j in (raw as List?) ?? const [])
        if (_chapter(j) case final c?) c,
    ];
  }

  ChapterInfo? _chapter(Object? j) {
    if (j is! Map) return null;
    final url = j['url'], name = j['name'];
    if (url is! String || name is! String) return null;
    final n = (j['chapterNumber'] as num?)?.toDouble();
    final date = (j['dateUpload'] as num?)?.toInt() ?? 0;
    final scanlator = (j['scanlator'] as String?)?.trim();
    return ChapterInfo(
      key: url,
      name: name.trim().isEmpty ? url : name.trim(),
      // Mihon uses -1 for "unknown"; floats like 12.1 come back as 12.100000381.
      number: (n != null && n >= 0)
          ? (n * 1000).round() / 1000
          : parseChapterNumber(name),
      // Like website sources: no group listed → the site itself.
      scanlator: (scanlator == null || scanlator.isEmpty) ? this.name : scanlator,
      uploadedAt: date > 0 ? DateTime.fromMillisecondsSinceEpoch(date) : null,
      url: j['webUrl'] as String?,
    );
  }

  @override
  Future<List<String>> pages(ChapterInfo chapter) async {
    final raw = await _call('getPageList', {
      'sourceId': sourceId,
      'chapterUrl': chapter.key,
      'chapterName': chapter.name,
    });
    return [
      for (final (i, p) in ((raw as List?) ?? const []).indexed)
        if (p is Map)
          _pageToken((p['index'] as num?)?.toInt() ?? i, '${p['url'] ?? ''}',
              p['imageUrl'] as String?),
    ];
  }

  static const _pagePrefix = 'apkpage:';

  /// Everything the extension needs to load one page again, in one string.
  static String _pageToken(int index, String url, String? imageUrl) =>
      _pagePrefix +
      base64Url.encode(utf8.encode(
          jsonEncode({'i': index, 'u': url, if (imageUrl != null) 'm': imageUrl})));

  @override
  Future<FetchedImage> fetchImage(String url) async {
    var args = <String, Object?>{'index': 0, 'url': '', 'imageUrl': url};
    if (url.startsWith(_pagePrefix)) {
      final j = jsonDecode(
          utf8.decode(base64Url.decode(url.substring(_pagePrefix.length))));
      if (j is Map) {
        args = {'index': j['i'] ?? 0, 'url': j['u'] ?? '', 'imageUrl': j['m']};
      }
    }
    final raw = await _call('fetchImage', {'sourceId': sourceId, ...args});
    final m = raw is Map ? raw : const {};
    final bytes = m['bytes'];
    if (bytes is! Uint8List || bytes.isEmpty) {
      throw SourceException('$name sent an empty page.');
    }
    return FetchedImage(bytes, contentType: m['contentType'] as String?);
  }

  // ---- Channel ----

  void _checkAvailable() {
    if (!available || !ApkBridge.supported) throw _notAvailable;
  }

  SourceException get _notAvailable => SourceException(
      "$name's extension isn't installed or trusted on this phone. "
      'Trust it in the Extension store, or pick another source.');

  Future<Object?> _call(String method, Map<String, Object?> args) async {
    _checkAvailable();
    try {
      return await ApkBridge.channel
          .invokeMethod<Object?>(method, args)
          // Native gives up after 60 s; this only catches a stuck channel.
          .timeout(const Duration(seconds: 75));
    } on TimeoutException {
      throw SourceException('$name is taking too long. Try again.');
    } on MissingPluginException {
      throw _notAvailable;
    } on PlatformException catch (e) {
      throw _error(e);
    }
  }

  SourceException _error(PlatformException e) {
    switch (e.code) {
      case 'offline':
        return const SourceException(
            "You're offline. Downloaded chapters still work.",
            offline: true);
      case 'timeout':
        return SourceException('$name is taking too long. Try again.');
      case 'cloudflare':
        return SourceException(
            '$name: ${e.message ?? "Couldn't pass the site's Cloudflare check"}. '
            'Try again in a minute, or pick another source.');
      case 'not_found':
        return _notAvailable;
      case 'http':
        final d = e.details;
        final code = d is Map ? d['httpCode'] : null;
        if (code == 403 || code == 503) {
          return SourceException('$name refused the request (error $code).');
        }
        return SourceException('$name answered with error ${code ?? '?'}.');
      default:
        // Older native code passed a bare network timeout through as-is.
        if ((e.message ?? '').trim().toLowerCase() == 'timeout') {
          return SourceException('$name is taking too long. Try again.');
        }
        return SourceException('$name: ${e.message ?? e.code}');
    }
  }
}

/// One page of results from an extension.
class ApkMangasPage {
  const ApkMangasPage({required this.series, required this.hasNextPage});
  final List<SourceSeries> series;
  final bool hasNextPage;
}

/// An installed extension Panel didn't load, and why.
class ApkLoadError {
  const ApkLoadError({
    required this.pkg,
    required this.name,
    required this.version,
    required this.reason,
    this.untrusted = false,
    this.signature,
  });

  final String pkg;
  final String name;
  final String version;
  final String reason;

  /// Waiting to be trusted; [signature] is its signing key (SHA-256).
  final bool untrusted;
  final String? signature;

  static ApkLoadError? fromMap(Object? m) {
    if (m is! Map) return null;
    final pkg = m['pkg'];
    if (pkg is! String) return null;
    return ApkLoadError(
      pkg: pkg,
      name: '${m['name'] ?? pkg}',
      version: '${m['version'] ?? ''}',
      reason: '${m['reason'] ?? ''}',
      untrusted: m['untrusted'] == true,
      signature: m['signature'] as String?,
    );
  }
}

/// What the Android side loaded.
class ApkExtensions {
  const ApkExtensions(
      {this.sources = const [], this.errors = const [], this.loaded = false});

  final List<ApkSource> sources;
  final List<ApkLoadError> errors;

  /// The Android side has answered at least once. Until then an installed
  /// extension missing from [sources] is still loading, not broken.
  final bool loaded;

  /// Why the installed extension [pkg] isn't running natively, if Panel
  /// knows (untrusted, or failed to load).
  ApkLoadError? errorFor(String pkg) {
    for (final e in errors) {
      if (e.pkg == pkg) return e;
    }
    return null;
  }

  /// Extensions waiting to be trusted, by package.
  Map<String, ApkLoadError> get untrusted => {
        for (final e in errors)
          if (e.untrusted) e.pkg: e,
      };
}

/// Calls to the extension runtime that aren't about one source.
abstract final class ApkBridge {
  static const channel = MethodChannel('com.readlist.panel/extensions');

  static bool get supported =>
      AppFlavor.isSideload && !kIsWeb && Platform.isAndroid;

  static Future<ApkExtensions> load({bool reload = false}) async {
    if (!supported) return const ApkExtensions();
    final sources = await channel
        .invokeListMethod<Object?>('getInstalledSources', {'reload': reload});
    final errors = await channel.invokeListMethod<Object?>('getLoadErrors');
    return ApkExtensions(
      sources: [
        for (final m in sources ?? const [])
          if (ApkSource.fromMap(m) case final s?) s,
      ],
      errors: [
        for (final m in errors ?? const [])
          if (ApkLoadError.fromMap(m) case final e?) e,
      ],
      loaded: true,
    );
  }

  /// The signing fingerprints of your repos: their extensions are trusted.
  static Future<void> setTrustedKeys(Iterable<String> keys) async {
    if (!supported) return;
    await channel.invokeMethod('setTrustedKeys', {'keys': keys.toList()});
  }

  static Future<void> trust(String pkg, String signature) async {
    if (!supported) return;
    await channel
        .invokeMethod('trustExtension', {'pkg': pkg, 'signature': signature});
  }

  static Future<void> untrust(String pkg) async {
    if (!supported) return;
    await channel.invokeMethod('untrustExtension', {'pkg': pkg});
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
