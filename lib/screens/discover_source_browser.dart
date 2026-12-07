// ignore_for_file: unnecessary_underscores

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/entry.dart';
import '../models/reader.dart';
import '../services/cover_cache.dart';
import '../services/mangadex.dart';
import '../services/sources/mangadex_source.dart';
import '../services/browse_cache.dart';
import '../utils/metadata_filter.dart';
import '../widgets/metadata_filter_sheet.dart';
import '../services/sources/reader_source.dart';
import '../state/extensions.dart' show incognitoSourceIdsProvider;
import '../state/language_filter.dart';
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/motion.dart';
import '../utils/fuzzy.dart';
import '../utils/genre_index.dart';
import '../widgets/common.dart';
import '../widgets/entry_card.dart' show confirmRemoveFromList, deleteWithUndo;
import '../widgets/entry_sheet.dart' show confirm;
import 'chapters_screen.dart' show openChapters, openPreview;
import 'extension_store_screen.dart' show langName;

/// Names with repeats (same extension in several languages) listed once,
/// in first-seen order. Public for tests.
List<String> uniqueNames(Iterable<String> names) => [
      ...{for (final n in names) n.trim()}..remove('')
    ];

/// Whether [p] leaves a source out of a list filtered by [f]'s tags: tags
/// were asked for and it applied none of them. (A source that applied some
/// stays, with a note about the rest.) Public for tests.
bool dropsForTags(MetadataFilter f, BrowsePage p) =>
    (f.tags.isNotEmpty || f.excludeTags.isNotEmpty) && !p.genreApplied;

/// The text to search a source that can't filter by genre with: the first
/// included tag plus what was typed. Null when no tag was included (only
/// excluded ones can't be searched for). Public for tests.
String? genreNameQuery(MetadataFilter f, String q) => f.tags.isEmpty
    ? null
    : [f.tags.first, if (q.trim().isNotEmpty) q.trim()].join(' ');

/// The notes under Discover's heading. Sources hidden by the language
/// filter are named apart from sources that really can't filter by genre
/// ([noGenre]); every list is de-duplicated. [languageHidden] is only
/// mentioned while a tag filter is on, since that's when it matters.
/// Public for tests.
List<String> browseNotes({
  Iterable<String> noGenre = const [],
  Iterable<String> byName = const [],
  String? tag,
  Map<String, Set<String>> partial = const {},
  Iterable<String> failed = const [],
  Iterable<String> languageHidden = const [],
  String? language,
  bool wantsTags = false,
}) {
  final hidden = uniqueNames(languageHidden);
  final none = uniqueNames(noGenre);
  final bad = uniqueNames(failed);
  return [
    if (wantsTags && hidden.isNotEmpty)
      'Hidden by your language filter'
          '${language == null ? '' : ' (${langName(language)})'}: '
          '${hidden.join(', ')}.',
    if (none.isNotEmpty)
      '${none.join(', ')} can’t filter by genre, so '
          '${none.length == 1 ? 'it is' : 'they are'} left out of this list.',
    if (uniqueNames(byName).isNotEmpty)
      '${uniqueNames(byName).join(', ')} can’t filter by genre: showing '
          'their title matches for “${tag ?? 'the genre'}” instead.',
    for (final e in partial.entries)
      '${e.key} can’t filter by ${e.value.join(', ')}.',
    if (bad.isNotEmpty) 'Couldn’t load: ${bad.join(', ')}.',
  ];
}

/// One result in Discover, with the source it came from.
class BrowseHit {
  const BrowseHit(this.source, this.series);
  final ReaderSource source;
  final SourceSeries series;
}

/// Mixes the pages several sources returned into one list: one from each
/// source in turn, so no single source fills the top. Drops titles already
/// in [seen] (normalised titles), and adds the new ones to it. Public for
/// tests.
List<BrowseHit> interleaveHits(
    List<(ReaderSource, List<SourceSeries>)> pages, Set<String> seen) {
  final out = <BrowseHit>[];
  var i = 0;
  var added = true;
  while (added) {
    added = false;
    for (final (source, series) in pages) {
      if (i >= series.length) continue;
      added = true;
      final s = series[i];
      final key = normalizeTitle(s.title);
      if (seen.add(key.isEmpty ? '${source.id}\n${s.key}' : key)) {
        out.add(BrowseHit(source, s));
      }
    }
    i++;
  }
  return out;
}

/// Discover's lists for one reading source, or for all of them at once
/// ([allSources]): Trending / Popular / Top, search, and one Filters sheet (genres and tags
/// included).
/// Tap a title to add it (linked to its source) or open it; long-press one
/// that's in your list to remove it.
///
/// Loads more pages as you scroll ([loadMore], called by Discover's scroll
/// view). With several sources, each page asks every source at once and
/// mixes the results; sources that fail or can't filter by the chosen
/// genre are left out and named under the chips.
class SourceBrowser extends ConsumerStatefulWidget {
  const SourceBrowser({
    super.key,
    required this.sources,
    this.allSources = false,
    this.incognitoMode = false,
    this.languageHidden = const [],
  });

  final List<ReaderSource> sources;

  /// Sources left out of [sources] by the reading-language filter.
  final List<ReaderSource> languageHidden;
  final bool allSources;
  final bool incognitoMode;

  @override
  ConsumerState<SourceBrowser> createState() => SourceBrowserState();
}

class SourceBrowserState extends ConsumerState<SourceBrowser> {
  static const _timeout = Duration(seconds: 25);

  final _query = TextEditingController();
  final List<BrowseHit> _results = [];
  final Set<String> _seen = {};

  /// Sources with no more pages (or that failed, or can't do the genre).
  final Set<String> _done = {};
  final List<String> _failed = [];
  final Set<String> _failedIds = {};
  final List<String> _noGenre = [];

  /// Ids of the sources that can't filter by the current tags, so a
  /// re-run (and a switch to name search) knows them at once.
  final Set<String> _noGenreIds = {};

  /// The user chose to search those sources by the genre's name instead of
  /// leaving them out. Reset whenever the filter changes.
  bool _byName = false;
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;
  int _requestId = 0;

  BrowseSort _sort = BrowseSort.latest;

  /// The filter sheet's fields, genres and tags included. Held only here (never saved), so Incognito
  /// and normal Discover don't share or keep them.
  MetadataFilter _filter = MetadataFilter.empty;

  /// Fields a source couldn't apply, by source name (shown as a note).
  final Map<String, Set<String>> _partial = {};
  String? _matchedTagQuery;

  /// Genres / tags the sources themselves offer (extension filters,
  /// MangaDex tags), on top of the built-in list. Loaded once per set of
  /// sources.
  List<String> _sourceGenres = const [];
  Future<List<String>>? _sourceGenresLoad;

  /// What the list shows now: '' = the [_sort] list.
  String _shownQuery = '';

  List<ReaderSource> get _sources => widget.sources;

  static String _signature(List<ReaderSource> l) =>
      [for (final s in l) s.id].join('\n');

  @override
  void initState() {
    super.initState();
    _loadSourceGenres();
    _run('');
  }

  @override
  void didUpdateWidget(SourceBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_signature(oldWidget.sources) != _signature(widget.sources)) {
      _query.clear();
      _sourceGenres = const [];
      _sourceGenresLoad = null;
      _loadSourceGenres();
      _run('');
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// Asks every source that can (see [GenreSource]) for its tags. A source
  /// that fails or is slow just adds none.
  Future<List<String>> _loadSourceGenres() {
    final sources = List<ReaderSource>.of(_sources);
    return _sourceGenresLoad ??= () async {
      final all = <String>[];
      await Future.wait([
        for (final src in sources)
          if (src is GenreSource)
            (src as GenreSource)
                .genres()
                .timeout(const Duration(seconds: 12))
                .then(all.addAll, onError: (Object _) {}),
      ]);
      final merged = mergeGenres(const [], all);
      if (mounted && _signature(sources) == _signature(_sources)) {
        _sourceGenres = merged;
      }
      return merged;
    }();
  }

  void _run(String q) {
    _requestId++;
    _shownQuery = q.trim();
    _matchedTagQuery =
        _shownQuery.isNotEmpty && _filter.isEmpty
            ? FuzzySearch.matchGenreTag(_shownQuery, extra: _sourceGenres)
            : null;
    _results.clear();
    _seen.clear();
    _done.clear();
    _failed.clear();
    _failedIds.clear();
    _noGenre.clear();
    _partial.clear();
    _page = 0;
    _error = null;
    _loading = false;
    _hasMore = true;
    if (mounted) setState(() {});
    loadMore();
  }

  /// Retries only the sources that failed during the current browse/search.
  Future<void> _retryFailed() async {
    if (_failedIds.isEmpty || _loading) return;
    final retrySources = [
      for (final s in _sources)
        if (_failedIds.contains(s.id) && s is BrowsableSource) s,
    ];
    if (retrySources.isEmpty) return;
    final id = _requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    final answers = await Future.wait([
      for (final s in retrySources) _fetch(s, _shownQuery, 1),
    ]);
    if (!mounted || id != _requestId) return;
    final pages = <(ReaderSource, List<SourceSeries>)>[];
    for (final (source, result, _) in answers) {
      if (result == null) continue;
      _failedIds.remove(source.id);
      _failed.remove(source.name);
      _done.remove(source.id);
      if (!result.hasNextPage || result.series.isEmpty) _done.add(source.id);
      pages.add((source, result.series));
    }
    final found = interleaveHits(pages, _seen);
    setState(() {
      _results.addAll(found);
      _loading = false;
      _hasMore = _sources.any((s) => s is BrowsableSource && !_done.contains(s.id));
    });
  }

  void _resetGenreFallback() {
    _noGenreIds.clear();
    _byName = false;
  }

  /// Left-out sources: search them by the genre's name instead, or leave
  /// them out again.
  void _setByName(bool on) {
    _byName = on;
    _run(_shownQuery);
  }

  void _clearGenre() {
    _filter = _filter.copyWith(tags: const [], excludeTags: const []);
    _resetGenreFallback();
    _run(_shownQuery);
  }

  /// Runs the current search (or list) again.
  void refresh() => _run(_shownQuery);

  Future<(ReaderSource, BrowsePage?, Object?)> _fetch(
      ReaderSource s, String q, int page) async {
    try {
      final effectiveGenre = _matchedTagQuery;
      final effectiveQuery = _matchedTagQuery != null ? '' : q;
      final cache =
          widget.incognitoMode ? BrowseCache.incognito : BrowseCache.standard;
      final mf = _filter;
      final nameQ = _byName && _noGenreIds.contains(s.id)
          ? genreNameQuery(mf, q)
          : null;
      if (nameQ != null) {
        // A source with no genre filter: its title matches for the genre.
        final nkey = BrowseCache.key(s.id, _sort.name, nameQ, null, page, 'N');
        final np = cache.peek(nkey) ??
            await cache
                .dedupe(
                    nkey,
                    () => (s as BrowsableSource)
                        .browse(sort: _sort, query: nameQ, page: page))
                .timeout(_timeout);
        cache.put(nkey, np);
        CoverCache.useReaderSource(s, [for (final x in np.series) x.coverUrl]);
        return (s, np, null);
      }
      if (mf.isNotEmpty) {
        final fkey = BrowseCache.key(s.id, _sort.name, q, null, page,
            'F${mf.signature}');
        final fp = cache.peek(fkey) ??
            await cache
                .dedupe(
                    fkey,
                    () => browseFiltered(s,
                        sort: _sort, query: q, filter: mf, page: page))
                .timeout(_timeout);
        cache.put(fkey, fp);
        CoverCache.useReaderSource(s, [for (final x in fp.series) x.coverUrl]);
        return (s, fp, null);
      }
      final key = BrowseCache.key(
          s.id, _sort.name, effectiveQuery, effectiveGenre, page);
      // A page seen a moment ago shows at once (the request still runs
      // below only if there's none), and a repeat request is shared.
      final p = cache.peek(key) ??
          await cache
              .dedupe(
                  key,
                  () => (s as BrowsableSource).browse(
                      sort: _sort,
                      query: effectiveQuery,
                      genre: effectiveGenre,
                      page: page))
              .timeout(_timeout);
      cache.put(key, p);
      // Covers from this source load with its headers (Referer…).
      CoverCache.useReaderSource(s, [for (final x in p.series) x.coverUrl]);
      return (s, p, null);
    } on TimeoutException {
      return (s, null, SourceException('${s.name} is taking too long.'));
    } catch (e) {
      return (s, null, e);
    }
  }

  /// Loads the next page, if there is one. Safe to call often.
  Future<void> loadMore() async {
    if (_loading || !_hasMore) return;
    final q = _shownQuery;
    // Searching every source in normal Discover: ones marked Incognito stay out
    // (in incognitoMode, only incognito sources are passed in).
    final hidden = !widget.incognitoMode && widget.allSources && q.isNotEmpty
        ? ref.read(incognitoSourceIdsProvider)
        : const <String>{};
    final active = [
      for (final s in _sources)
        if (s is BrowsableSource &&
            !_done.contains(s.id) &&
            !hidden.contains(s.id))
          s,
    ];
    if (active.isEmpty) {
      setState(() => _hasMore = false);
      return;
    }
    final id = _requestId;
    final page = _page + 1;
    setState(() {
      _loading = true;
      _error = null;
    });
    final answers = await Future.wait([for (final s in active) _fetch(s, q, page)]);
    if (!mounted || id != _requestId) return;

    final pages = <(ReaderSource, List<SourceSeries>)>[];
    Object? firstError;
    for (final (source, result, err) in answers) {
      if (result == null) {
        firstError ??= err;
        _done.add(source.id);
        // A single source shows its error itself; with several, name it.
        if (widget.allSources) {
          _failed.add(source.name);
          _failedIds.add(source.id);
        }
        continue;
      }
      if (_byName && _noGenreIds.contains(source.id)) {
        // Name-search results: nothing is left to filter or note per field.
      } else if (_filter.isNotEmpty) {
        if (dropsForTags(_filter, result)) {
          _done.add(source.id);
          _noGenreIds.add(source.id);
          _noGenre.add(source.name);
          continue;
        }
        // Tags it applied only in part are noted; the rest as before.
        if (result.unsupported.isNotEmpty) {
          _partial[source.name] = result.unsupported;
        }
      }
      if (!result.hasNextPage || result.series.isEmpty) _done.add(source.id);
      pages.add((source, result.series));
    }
    final found = interleaveHits(pages, _seen);
    if (q.isNotEmpty && _matchedTagQuery == null && found.length > 1) {
      found.sort((a, b) => FuzzySearch.score(q, b.series.title)
          .compareTo(FuzzySearch.score(q, a.series.title)));
    }
    setState(() {
      _page = page;
      _results.addAll(found);
      _loading = false;
      _hasMore = _sources.any((s) => s is BrowsableSource && !_done.contains(s.id));
      if (pages.isEmpty && firstError != null && _results.isEmpty) {
        _error = friendlyError(firstError);
      } else if (firstError != null && !widget.allSources) {
        _error = friendlyError(firstError);
      }
    });
    // Everything on this page was a duplicate: try the next one.
    if (found.isEmpty && _hasMore && _error == null) unawaited(loadMore());
  }

  Future<void> _openFilters() async {
    final r = await showMetadataFilterSheet(context,
        filter: _filter,
        sort: _sort,
        tags: _loadSourceGenres());
    if (r == null || !mounted) return;
    _filter = r.filter;
    _sort = r.sort;
    _resetGenreFallback();
    _run(_shownQuery);
  }

  /// Opens a random title from what's loaded now (the current list, search
  /// and filters).
  void openRandom() {
    if (_results.isEmpty) {
      showSnack(context, 'Nothing loaded to pick from yet');
      return;
    }
    final hit = _results[math.Random().nextInt(_results.length)];
    showSourceSeriesPreview(context, hit.source, hit.series,
        incognitoOnly: widget.incognitoMode);
  }

  /// Long-press: remove a title that's in your list (after asking), or
  /// show the preview for one that isn't.
  Future<void> _longPress(BrowseHit hit) async {
    final entry = ref.read(entriesProvider.notifier).findDuplicate(
        hit.series.title,
        sourceId: hit.source.id,
        seriesKey: hit.series.key,
        url: hit.series.url);
    if (entry == null) {
      await showSourceSeriesPreview(context, hit.source, hit.series);
      return;
    }
    await confirmRemoveFromList(context, ref, entry);
  }

  String _heading() {
    final where = widget.allSources
        ? 'across ${_sources.length} source${_sources.length == 1 ? '' : 's'}'
        : 'on ${_sources.firstOrNull?.name ?? ''}';
    final genre = _filter.tags.isEmpty ? '' : ' · ${_filter.tags.join(', ')}';
    if (_shownQuery.isNotEmpty) return 'Results for “$_shownQuery”$genre';
    return '${_sort.label}$genre $where';
  }

  /// What to do about sources that can't filter by genre: search them by
  /// the genre's name (or leave them out again), or clear the genre.
  Widget _genreActions() {
    final canName = genreNameQuery(_filter, _shownQuery) != null;
    return Wrap(spacing: 8, children: [
      if (canName)
        TextButton(
          onPressed: () => _setByName(!_byName),
          child: Text(_byName ? 'Leave them out' : 'Search them by name'),
        ),
      TextButton(onPressed: _clearGenre, child: const Text('Clear genre')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final inList = ref.watch(libraryKeysProvider);
    // Incognito Discover: which results are already saved in Incognito.
    final savedKeys = widget.incognitoMode
        ? ref.watch(privateEntriesProvider.select((m) =>
            {for (final e in m.values) normalizeTitle(e.title)}))
        : const <String>{};
    final single = widget.allSources ? null : _sources.firstOrNull;
    final name = single?.name ?? 'all sources';
    final noGenre = _byName ? const <String>[] : _noGenre;
    final byName = _byName
        ? [
            for (final s in _sources)
              if (_noGenreIds.contains(s.id)) s.name
          ]
        : const <String>[];
    final notes = browseNotes(
      noGenre: noGenre,
      byName: byName,
      tag: _filter.tags.firstOrNull,
      partial: _partial,
      failed: _failed,
      languageHidden: [for (final s in widget.languageHidden) s.name],
      language: ref.watch(contentLanguageProvider),
      wantsTags: _filter.tags.isNotEmpty || _filter.excludeTags.isNotEmpty,
    );

    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    final searchExtent = math.max(60.0, 48.0 * scale + 12.0);

    return SliverMainAxisGroup(slivers: [
      SliverPersistentHeader(
        pinned: true,
        delegate: _PinnedDiscoverSearchHeader(
          extent: searchExtent,
          child: Container(
            color: c.surface,
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.xs,
              AppSpace.lg,
              AppSpace.xs,
            ),
            alignment: Alignment.center,
            // Only the field follows the text; typing must not rebuild the
            // results grid below.
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _query,
              builder: (_, v, __) => TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: _run,
                decoration: InputDecoration(
                  hintText: 'Search $name or genre/tag',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: v.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _query.clear();
                            _run('');
                          },
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.sm,
            AppSpace.lg,
            AppSpace.xs,
          ),
          child: Row(
            children: [
              for (final s in BrowseSort.values)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpace.sm),
                  child: ChoiceChip(
                    avatar: Icon(
                        switch (s) {
                          BrowseSort.latest => Icons.new_releases_outlined,
                          BrowseSort.trending =>
                            Icons.local_fire_department_outlined,
                          BrowseSort.popular => Icons.favorite_outline_rounded,
                          BrowseSort.top => Icons.star_outline_rounded,
                        },
                        size: 18),
                    label: Text(s.label),
                    selected: _sort == s,
                    onSelected: (_) {
                      if (_sort == s) return;
                      _sort = s;
                      _run(_shownQuery);
                    },
                  ),
                ),
              FilterChip(
                avatar: const Icon(Icons.filter_list_rounded, size: 18),
                label: Text(
                  _filter.isEmpty
                      ? 'Filters'
                      : 'Filters · ${_filter.activeCount}',
                  style: const TextStyle().tabular,
                ),
                selected: _filter.isNotEmpty,
                showCheckmark: false,
                onSelected: (_) => _openFilters(),
                onDeleted: _filter.isEmpty
                    ? null
                    : () {
                        _filter = MetadataFilter.empty;
                        _resetGenreFallback();
                        _run(_shownQuery);
                      },
              ),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.xs,
            AppSpace.lg,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  _results.isEmpty
                      ? _heading()
                      : '${_heading()} · ${_results.length}${_hasMore ? '+' : ''}',
                  style: context.text.titleSmall?.tabular),
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    n,
                    style: context.text.labelSmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
              if (_failedIds.isNotEmpty && _results.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.sm,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _loading ? null : _retryFailed,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(
                      'Retry ${_failed.length} failed source${_failed.length == 1 ? '' : 's'}',
                    ),
                  ),
                ),
              if (_noGenreIds.isNotEmpty) _genreActions(),
            ],
          ),
        ),
      ),
      if (_results.isEmpty && _loading)
        const SliverToBoxAdapter(child: SkeletonGrid())
      else if (_results.isEmpty && _error != null)
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.cloud_off_rounded,
            title: "Couldn't load ${single?.name ?? 'titles'}",
            message: _error!,
            action: FilledButton(
                onPressed: refresh, child: const Text('Try again')),
          ),
        )
      else if (_results.isEmpty && _noGenre.isNotEmpty && !_byName)
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.label_off_outlined,
            title: single == null
                ? 'No source here can filter by genre'
                : '${single.name} can’t filter by genre',
            message: single == null
                ? '${uniqueNames(_noGenre).join(', ')} can’t filter by '
                    'genre. Search them by the genre’s name, or clear it.'
                : 'Search it by the genre’s name, or clear the genre.',
            action: _genreActions(),
          ),
        )
      else if (_results.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No results',
            message: _shownQuery.isEmpty
                ? 'Nothing to show here right now. Try another list or filter.'
                : 'Nothing called “$_shownQuery” on $name.',
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: CoverGrid(
            maxExtent: 150,
            textHeight: 62,
            mainSpacing: 14,
            itemCount: _results.length,
            itemBuilder: (context, i) {
              final hit = _results[i];
              final s = hit.series;
              final key = normalizeTitle(s.title);
              final added = inList.contains(key);
              final saved = widget.incognitoMode &&
                  (savedKeys.contains(key) ||
                      ref
                          .read(privateEntriesProvider)
                          .containsKey(privateEntryId(hit.source.id, s.key)));
              final sub = widget.allSources ? hit.source.name : s.subtitle;
              return TactilePress(
                pressedScale: 0.97,
                child: GestureDetector(
                  onTap: () => showSourceSeriesPreview(
                    context,
                    hit.source,
                    s,
                    incognitoOnly: widget.incognitoMode,
                  ),
                  onLongPress:
                      widget.incognitoMode ? null : () => _longPress(hit),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: kCoverAspect,
                        child: Stack(fit: StackFit.expand, children: [
                          CoverImage(
                              url: s.coverUrl, title: s.title, radius: 16),
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: AppMotion.squircle(
                                  16,
                                  side: BorderSide(
                                    color: c.outlineVariant
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (saved)
                            Positioned(
                              top: 6,
                              left: 6,
                              child:
                                  _SavedPill(color: c.primary, on: c.onPrimary),
                            ),
                          if (added)
                            Positioned(
                              bottom: 6,
                              right: 6,
                              child: Tooltip(
                                message: 'In your list · long-press to remove',
                                child: CircleAvatar(
                                  radius: 13,
                                  backgroundColor: c.primary,
                                  child: Icon(Icons.check_rounded,
                                      size: 16, color: c.onPrimary),
                                ),
                              ),
                            ),
                        ]),
                      ),
                      Expanded(
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topLeft,
                            maxHeight: double.infinity,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  GestureDetector(
                                    onLongPress: () =>
                                        copyTitle(context, s.title),
                                    child: Text(s.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.text.labelLarge
                                            ?.copyWith(height: 1.2)),
                                  ),
                                  if (sub != null && sub.isNotEmpty)
                                    Text(sub,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.text.labelSmall
                                            ?.copyWith(
                                                color: c.onSurfaceVariant)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: _loading && _results.isNotEmpty
                ? const SkeletonBox(width: 120, height: 14, radius: 7)
                : _error != null && _results.isNotEmpty && !widget.allSources
                    ? TextButton(
                        onPressed: () {
                          // Let the failed source try this page again.
                          _done.remove(single?.id);
                          setState(() => _hasMore = true);
                          loadMore();
                        },
                        child: const Text('Couldn’t load more — retry'))
                    : !_loading && _hasMore && _results.isNotEmpty
                        ? OutlinedButton.icon(
                            onPressed: loadMore,
                            icon: const Icon(Icons.expand_more_rounded),
                            label: const Text('Load more'),
                          )
                        : const SizedBox.shrink(),
          ),
        ),
      ),
    ]);
  }
}

/// "Saved" tag on a cover that's already saved in Incognito.
class _SavedPill extends StatelessWidget {
  const _SavedPill({required this.color, required this.on});
  final Color color;
  final Color on;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: ShapeDecoration(
            color: color, shape: AppMotion.squircle(999)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.bookmark_rounded, size: 12, color: on),
            const SizedBox(width: 3),
            Text('Saved',
                style: context.text.labelSmall
                    ?.copyWith(color: on, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

/// Genres and tags that match [query], A–Z (see [GenreIndex.search]).
/// Everything when [query] is empty. Public for tests.
/// [extra]: tags the sources offer on top of the built-in ones.
List<String> filterGenres(String query, {Iterable<String> extra = const []}) =>
    GenreIndex(extra).search(query);

class _PinnedDiscoverSearchHeader extends SliverPersistentHeaderDelegate {
  const _PinnedDiscoverSearchHeader({required this.child, required this.extent});
  final Widget child;
  final double extent;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
          BuildContext context, double shrinkOffset, bool overlapsContent) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border(
            bottom: BorderSide(
              color: overlapsContent
                  ? context.colors.outlineVariant
                  : Colors.transparent,
            ),
          ),
        ),
        child: child,
      );

  @override
  bool shouldRebuild(covariant _PinnedDiscoverSearchHeader oldDelegate) =>
      oldDelegate.extent != extent || oldDelegate.child != child;
}

/// Manhwa for Korean sources, manhua for Chinese, otherwise manga. Only a
/// starting guess: it can be changed on the title.
EntryType _guessType(String lang) {
  final l = lang.toLowerCase();
  if (l.startsWith('ko')) return EntryType.manhwa;
  if (l.startsWith('zh')) return EntryType.manhua;
  return EntryType.manga;
}

/// A series found on [source]: add it to your list (linked to that source),
/// or, when it's already there, switch that title to read from here.
Future<void> showSourceSeriesPreview(
    BuildContext context, ReaderSource source, SourceSeries series,
    {bool incognitoOnly = false}) {
  return showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: AppMotion.sheet(context),
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => Consumer(builder: (ctx, ref, _) {
      final c = ctx.colors;
      final entries = ref.watch(entriesProvider).value ?? const <Entry>[];
      // The same series under another title, or read from another extension,
      // counts as already added.
      final existing = findDuplicateEntry(
          entries, ref.watch(readingLinksProvider),
          title: series.title,
          sourceId: source.id,
          seriesKey: series.key,
          url: series.url);
      final savedPrivately = ref.watch(privateEntriesProvider.select((m) =>
          m.containsKey(privateEntryId(source.id, series.key)) ||
          m.values.any((e) =>
              normalizeTitle(e.title) == normalizeTitle(series.title))));
      final link =
          existing == null ? null : ref.watch(readingLinksProvider)[existing.id];
      final linkedHere = link != null &&
          link.sourceId == source.id &&
          link.seriesKey == series.key;

      void linkTo(Entry entry) {
        ref.read(readingLinksProvider.notifier).choose(entry.id, source, series);
        // No cover yet (or a broken one): take the one from this source.
        unawaited(ref
            .read(entriesProvider.notifier)
            .fillCoverFromSource(entry.id, known: series.coverUrl)
            .catchError((_) {}));
        // Like the source picker: reading on MangaDex also turns on alerts.
        if (source.id == MangaDexSource.sourceId && !entry.isLinked) {
          unawaited(ref
              .read(entriesProvider.notifier)
              .linkSource(
                entry,
                SourceManga(
                    id: series.key,
                    title: series.title,
                    coverUrl: series.coverUrl),
                keepCover: entry.coverUrl != null && entry.coverUrl!.isNotEmpty,
              )
              .catchError((_) {}));
        }
      }

      /// [open]: go to the chapters afterwards. Off = quick add, you stay here.
      Future<void> add(EntryStatus status, {bool open = false}) async {
        try {
          final dup = ref.read(entriesProvider.notifier).findDuplicate(
              series.title,
              sourceId: source.id,
              seriesKey: series.key,
              url: series.url);
          if (dup != null) {
            if (context.mounted) {
              showSnack(context, '“${series.title}” is already in your list '
                  '(as “${dup.title}”)');
            }
            return;
          }
          final entry = await ref.read(entriesProvider.notifier).add(
                title: series.title,
                type: _guessType(source.lang),
                status: status,
                coverUrl: series.coverUrl,
                author: series.subtitle,
              );
          linkTo(entry);
          if (!sheetContext.mounted) return;
          Navigator.of(sheetContext).pop();
          if (!context.mounted) return;
          showSnack(
            context,
            'Added “${series.title}” to ${status == EntryStatus.toRead ? 'To Read' : 'Library'} · reads on ${source.name}',
          );
          if (open) await openChapters(context, entry.id);
        } catch (e) {
          if (context.mounted) showSnack(context, friendlyError(e), error: true);
        }
      }

      Future<void> removeExisting(Entry entry) async {
        final ok = await confirm(sheetContext,
            title: 'Remove “${entry.title}” from your list?',
            message: 'Its progress and the chapters it added to Stats are '
                'removed too. You can undo right after.',
            action: 'Remove',
            destructive: true);
        if (ok != true || !sheetContext.mounted) return;
        Navigator.of(sheetContext).pop();
        if (context.mounted) await deleteWithUndo(context, ref, entry);
      }

      final incognito =
          ref.watch(incognitoSourceIdsProvider).contains(source.id);

      /// Opens the series' chapters without adding it to your list.
      Future<void> readPrivately() async {
        final entry = ref
            .read(privateEntriesProvider.notifier)
            .open(source, series, _guessType(source.lang));
        Navigator.of(sheetContext).pop();
        if (context.mounted) await openChapters(context, entry.id);
      }

      /// Opens the chapters with nothing saved (memory only).
      Future<void> preview() async {
        Navigator.of(sheetContext).pop();
        if (context.mounted) {
          await openPreview(context, source, series, _guessType(source.lang),
              main: !incognitoOnly);
        }
      }

      Future<void> removePrivate() async {
        ref
            .read(privateEntriesProvider.notifier)
            .remove(privateEntryId(source.id, series.key));
        Navigator.of(sheetContext).pop();
        if (context.mounted) showSnack(context, 'Removed from Incognito');
      }

      Future<void> readHere(Entry entry) async {
        if (linkedHere) {
          // Already read from here: still fill in a missing / broken cover.
          unawaited(ref
              .read(entriesProvider.notifier)
              .fillCoverFromSource(entry.id, known: series.coverUrl)
              .catchError((_) {}));
        } else {
          linkTo(entry);
        }
        Navigator.of(sheetContext).pop();
        if (context.mounted) await openChapters(context, entry.id);
      }

      return ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, 24 + MediaQuery.paddingOf(ctx).bottom),
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CoverImage(
                url: series.coverUrl, title: series.title, width: 100, height: 150),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onLongPress: () => copyTitle(ctx, series.title),
                    child: Text(series.title,
                        style: ctx.text.titleLarge?.copyWith(height: 1.2)),
                  ),
                  if (series.subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(series.subtitle!,
                        style: ctx.text.bodyMedium
                            ?.copyWith(color: c.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    TagChip(source.name, icon: Icons.public_rounded),
                    TagChip(langName(source.lang)),
                  ]),
                ],
              ),
            ),
          ]),
          if (series.tags.isNotEmpty) ...[
            const SizedBox(height: 14),
            GenreChips(series.tags),
          ],
          const SizedBox(height: 20),
          if (existing != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(
                color: c.primary.withValues(alpha: 0.10),
                shape: AppMotion.squircle(
                  16,
                  side: BorderSide(color: c.primary.withValues(alpha: 0.28)),
                ),
              ),
              child: Row(children: [
                Icon(Icons.check_circle_rounded, color: c.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(normalizeTitle(existing.title) !=
                              normalizeTitle(series.title) && link == null
                      ? 'Already in your list as “${existing.title}”'
                      : linkedHere
                      ? 'In your list · reads on ${source.name}'
                      : link == null
                          ? 'In your list · ${existing.status.label}'
                          : 'In your list · reads on ${link.sourceName}'),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => readHere(existing),
              icon: const Icon(Icons.auto_stories_rounded),
              label: Text(linkedHere ? 'Open chapters' : 'Read it on ${source.name}'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: c.error,
                side: BorderSide(color: c.error.withValues(alpha: 0.4)),
              ),
              onPressed: () => removeExisting(existing),
              icon: const Icon(Icons.bookmark_remove_outlined),
              label: const Text('Remove from list'),
            ),
          ] else if (incognitoOnly) ...[
            if (savedPrivately) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: ShapeDecoration(
                  color: c.primary.withValues(alpha: 0.10),
                  shape: AppMotion.squircle(
                    16,
                    side: BorderSide(color: c.primary.withValues(alpha: 0.28)),
                  ),
                ),
                child: Row(children: [
                  Icon(Icons.bookmark_rounded, color: c.primary),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Saved in Incognito')),
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: readPrivately,
                icon: const Icon(Icons.auto_stories_rounded),
                label: const Text('Open chapters'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.error,
                  side: BorderSide(color: c.error.withValues(alpha: 0.4)),
                ),
                onPressed: removePrivate,
                icon: const Icon(Icons.bookmark_remove_outlined),
                label: const Text('Remove from Incognito'),
              ),
            ] else ...[
              FilledButton.tonalIcon(
                onPressed: preview,
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Preview'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: readPrivately,
                icon: const Icon(Icons.visibility_off_outlined),
                label: const Text('Save & read in Incognito'),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              'Preview keeps nothing, not even where you stop. Saving keeps it only in Incognito — hidden from your main library and history.',
              textAlign: TextAlign.center,
              style: ctx.text.labelSmall?.copyWith(color: c.onSurfaceVariant),
            ),
          ] else ...[
            // Look at the chapters first: nothing is added to your list.
            FilledButton.tonalIcon(
              onPressed: preview,
              icon: const Icon(Icons.visibility_outlined),
              label: const Text('Preview'),
            ),
            const SizedBox(height: 12),
            if (incognito) ...[
              FilledButton.tonalIcon(
                onPressed: readPrivately,
                icon: const Icon(Icons.visibility_off_outlined),
                label: const Text('Read privately'),
              ),
              const SizedBox(height: 12),
            ],
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => add(EntryStatus.toRead),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('To Read'),
                ),
              ),
              // No Quick add for Incognito extensions' titles.
              if (!incognito) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => add(EntryStatus.reading),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Quick add'),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () => add(EntryStatus.reading, open: true),
              icon: const Icon(Icons.auto_stories_rounded),
              label: const Text('Start reading'),
            ),
          ],
          if (series.url != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => launchUrl(Uri.parse(series.url!),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Open in browser'),
            ),
          ],
        ],
      );
    }),
  );
}
