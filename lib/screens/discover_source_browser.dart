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
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/fuzzy.dart';
import '../utils/genre_index.dart';
import '../widgets/common.dart';
import '../widgets/entry_card.dart' show confirmRemoveFromList, deleteWithUndo;
import '../widgets/entry_sheet.dart' show confirm;
import 'chapters_screen.dart' show openChapters;
import 'extension_store_screen.dart' show langName;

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
/// ([allSources]): Trending / Popular / Top, search, and a genre filter.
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
  });

  final List<ReaderSource> sources;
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
  final List<String> _noGenre = [];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;
  int _requestId = 0;

  BrowseSort _sort = BrowseSort.latest;
  String? _genre;

  /// The filter sheet's fields. Held only here (never saved), so Incognito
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
        _shownQuery.isNotEmpty && _genre == null
            ? FuzzySearch.matchGenreTag(_shownQuery, extra: _sourceGenres)
            : null;
    _results.clear();
    _seen.clear();
    _done.clear();
    _failed.clear();
    _noGenre.clear();
    _partial.clear();
    _page = 0;
    _error = null;
    _loading = false;
    _hasMore = true;
    if (mounted) setState(() {});
    loadMore();
  }

  /// Runs the current search (or list) again.
  void refresh() => _run(_shownQuery);

  Future<(ReaderSource, BrowsePage?, Object?)> _fetch(
      ReaderSource s, String q, int page) async {
    try {
      final effectiveGenre = _genre ?? _matchedTagQuery;
      final effectiveQuery =
          _genre == null && _matchedTagQuery != null ? '' : q;
      final cache =
          widget.incognitoMode ? BrowseCache.incognito : BrowseCache.standard;
      // The filter sheet in use (a picked genre counts as an included tag).
      final mf = _filter.isEmpty || _genre == null
          ? _filter
          : _filter.withTag(_genre!);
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
        if (widget.allSources) _failed.add(source.name);
        continue;
      }
      if (_filter.isNotEmpty) {
        final wantsTags =
            _filter.tags.isNotEmpty || _filter.excludeTags.isNotEmpty || _genre != null;
        if (wantsTags && result.unsupported.contains('Tags')) {
          _done.add(source.id);
          _noGenre.add(source.name);
          continue;
        }
        final rest = result.unsupported.difference({'Tags'});
        if (rest.isNotEmpty) _partial[source.name] = rest;
      }
      if (_filter.isEmpty && _genre != null && !result.genreApplied) {
        _done.add(source.id);
        _noGenre.add(source.name);
        continue;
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
    _run(_shownQuery);
  }

  Future<void> _pickGenre() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _GenreSheet(
        selected: _genre,
        extra: _loadSourceGenres(),
        note: widget.allSources
            ? 'Sources that can’t filter by genre are left out.'
            : 'Not every source can filter by every genre.',
      ),
    );
    if (picked == null || !mounted) return;
    final next = picked.isEmpty ? null : picked;
    if (next == _genre) return;
    _genre = next;
    _run(_shownQuery);
  }

  /// Opens a random title from what's loaded now (the current list, search
  /// and genre).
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
    final genre = _genre == null ? '' : ' · $_genre';
    if (_shownQuery.isNotEmpty) return 'Results for “$_shownQuery”$genre';
    return '${_sort.label}$genre $where';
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
    final notes = [
      if (_noGenre.isNotEmpty)
        'Can’t filter by genre, left out: ${_noGenre.join(', ')}.',
      for (final e in _partial.entries)
        '${e.key} can’t filter by ${e.value.join(', ')}.',
      if (_failed.isNotEmpty) 'Couldn’t load: ${_failed.join(', ')}.',
    ];

    return SliverMainAxisGroup(slivers: [
      SliverPersistentHeader(
        pinned: true,
        delegate: _PinnedDiscoverSearchHeader(
          child: Container(
            color: c.surface,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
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
                          tooltip: 'Clear',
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
        child: SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            children: [
              for (final s in BrowseSort.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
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
                avatar: const Icon(Icons.tune_rounded, size: 18),
                label: Text(_genre ?? 'Genre'),
                selected: _genre != null,
                showCheckmark: false,
                onSelected: (_) => _pickGenre(),
                onDeleted: _genre == null
                    ? null
                    : () {
                        _genre = null;
                        _run(_shownQuery);
                      },
              ),
              const SizedBox(width: 8),
              FilterChip(
                avatar: const Icon(Icons.filter_list_rounded, size: 18),
                label: Text(_filter.isEmpty
                    ? 'Filters'
                    : 'Filters · ${_filter.activeCount}'),
                selected: _filter.isNotEmpty,
                showCheckmark: false,
                onSelected: (_) => _openFilters(),
                onDeleted: _filter.isEmpty
                    ? null
                    : () {
                        _filter = MetadataFilter.empty;
                        _run(_shownQuery);
                      },
              ),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  _results.isEmpty
                      ? _heading()
                      : '${_heading()} · ${_results.length}${_hasMore ? '+' : ''}',
                  style: context.text.titleSmall),
              for (final n in notes)
                Text(n,
                    style: context.text.labelSmall
                        ?.copyWith(color: c.onSurfaceVariant)),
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
      else if (_results.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No results',
            message: _shownQuery.isEmpty
                ? 'Nothing to show here right now. Try another list or genre.'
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
              return GestureDetector(
                onTap: () => showSourceSeriesPreview(
                  context,
                  hit.source,
                  s,
                  incognitoOnly: widget.incognitoMode,
                ),
                onLongPress: widget.incognitoMode ? null : () => _longPress(hit),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                      aspectRatio: kCoverAspect,
                      child: Stack(fit: StackFit.expand, children: [
                        CoverImage(url: s.coverUrl, title: s.title, radius: 16),
                        if (saved)
                          Positioned(
                            top: 6,
                            left: 6,
                            child: _SavedPill(color: c.primary, on: c.onPrimary),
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
                                  onLongPress: () => copyTitle(context, s.title),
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
                                      style: context.text.labelSmall?.copyWith(
                                          color: c.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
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
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.bookmark_rounded, size: 12, color: on),
          const SizedBox(width: 3),
          Text('Saved',
              style: context.text.labelSmall
                  ?.copyWith(color: on, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Genre / tag picker with a search box. Rows are built lazily and the
/// search runs 120 ms after the last keystroke, so a few thousand source
/// tags stay smooth. Pops with the genre, or '' for "Any genre". Typing a
/// name that isn't listed offers it as it is.
class _GenreSheet extends StatefulWidget {
  const _GenreSheet(
      {required this.selected, required this.note, required this.extra});
  final String? selected;
  final Future<List<String>> extra;
  final String note;

  @override
  State<_GenreSheet> createState() => _GenreSheetState();
}

class _GenreSheetState extends State<_GenreSheet> {
  final _q = TextEditingController();
  GenreIndex _index = GenreIndex();
  late final _shown = ValueNotifier<List<String>>(_index.names);
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    // The built-in genres show at once; the sources' own tags join them.
    widget.extra.then((tags) {
      if (!mounted) return;
      _index = GenreIndex(tags);
      _search();
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    _shown.dispose();
    super.dispose();
  }

  void _search() => _shown.value = _index.search(_q.text);

  void _onChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), _search);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final h = MediaQuery.sizeOf(context).height;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + inset),
        // The list needs a fixed height to build rows lazily; shrink it
        // when the keyboard is up.
        child: SizedBox(
          height: math.min(h * 0.6, h - inset - 160),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Genre', style: context.text.titleMedium),
              const SizedBox(height: 4),
              Text(widget.note,
                  style: context.text.bodySmall
                      ?.copyWith(color: c.onSurfaceVariant)),
              const SizedBox(height: 12),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _q,
                builder: (_, v, __) => TextField(
                  controller: _q,
                  onChanged: _onChanged,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    hintText: 'Search genres and tags',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: v.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _q.clear();
                              _search();
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ValueListenableBuilder<List<String>>(
                  valueListenable: _shown,
                  builder: (_, shown, __) {
                    final query = _q.text.trim();
                    final any = query.isEmpty;
                    final custom = !any && !_index.has(query);
                    final lead = any || custom ? 1 : 0;
                    return ListView.builder(
                      itemExtent: 48,
                      itemCount: shown.length + lead,
                      itemBuilder: (_, i) {
                        if (lead == 1 && i == 0) {
                          return any
                              ? ListTile(
                                  dense: true,
                                  title: const Text('Any genre'),
                                  trailing: widget.selected == null
                                      ? const Icon(Icons.check_rounded)
                                      : null,
                                  onTap: () => Navigator.pop(context, ''),
                                )
                              : ListTile(
                                  dense: true,
                                  leading: const Icon(Icons.add_rounded),
                                  title: Text('Use “$query”'),
                                  onTap: () => Navigator.pop(context, query),
                                );
                        }
                        final g = shown[i - lead];
                        return ListTile(
                          dense: true,
                          title: Text(g),
                          trailing: widget.selected == g
                              ? const Icon(Icons.check_rounded)
                              : null,
                          onTap: () => Navigator.pop(context, g),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Genres and tags that match [query], A–Z (see [GenreIndex.search]).
/// Everything when [query] is empty. Public for tests.
/// [extra]: tags the sources offer on top of the built-in ones.
List<String> filterGenres(String query, {Iterable<String> extra = const []}) =>
    GenreIndex(extra).search(query);

class _PinnedDiscoverSearchHeader extends SliverPersistentHeaderDelegate {
  const _PinnedDiscoverSearchHeader({required this.child});
  final Widget child;

  @override
  double get minExtent => 60;

  @override
  double get maxExtent => 60;

  @override
  Widget build(
          BuildContext context, double shrinkOffset, bool overlapsContent) =>
      child;

  @override
  bool shouldRebuild(covariant _PinnedDiscoverSearchHeader oldDelegate) => true;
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
          showSnack(context, 'Added “${series.title}” · reads on ${source.name}');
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
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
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
          const SizedBox(height: 20),
          if (existing != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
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
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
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
            ] else
            FilledButton.icon(
              onPressed: readPrivately,
              icon: const Icon(Icons.visibility_off_outlined),
              label: const Text('Save & read in Incognito'),
            ),
            const SizedBox(height: 6),
            Text(
              'Saved only in Incognito — hidden from your main library and history.',
              textAlign: TextAlign.center,
              style: ctx.text.labelSmall?.copyWith(color: c.onSurfaceVariant),
            ),
          ] else ...[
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
