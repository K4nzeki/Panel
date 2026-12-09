import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/entry.dart';
import '../models/reader.dart';
import '../services/cover_cache.dart';
import '../services/sources/reader_source.dart';
import '../state/extensions.dart' show incognitoSourceIdsProvider;
import '../state/language_filter.dart';
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'extension_store_screen.dart' show ExtensionStoreScreen, langName;

class PickedSource {
  const PickedSource(this.source, this.series);
  final ReaderSource source;
  final SourceSeries series;
}

/// Searches MangaDex and the sites of your installed extensions for a
/// title, side by side, so you can pick where to read it. Other sites from
/// your repos can be added to the search.
class SourcePickerScreen extends ConsumerStatefulWidget {
  const SourcePickerScreen({super.key, required this.entry});
  final Entry entry;

  @override
  ConsumerState<SourcePickerScreen> createState() => _SourcePickerScreenState();
}

class _SourcePickerScreenState extends ConsumerState<SourcePickerScreen> {
  late final _query = TextEditingController(text: widget.entry.title);
  final _moreFilter = TextEditingController();
  late List<ReaderSource> _sources;
  final Map<String, Future<List<SourceSeries>>> _searches = {};

  /// Set once a result was picked, so a double tap can't pop twice (which
  /// would also close the chapters screen underneath).
  bool _picked = false;

  @override
  void initState() {
    super.initState();
    final registry = ref.read(readerSourcesProvider);
    final lang = ref.read(contentLanguageProvider);
    // Only sources in your reading language (Extension store setting).
    // Incognito sources aren't searched (Settings → Privacy).
    final incognito = ref.read(incognitoSourceIdsProvider);
    _sources = [
      for (final s in registry.primary)
        if (matchesLanguage(lang, s.lang) && !incognito.contains(s.id)) s,
    ];
    // The current source (maybe one that's no longer installed) goes first.
    final link = ref.read(readingLinksProvider)[widget.entry.id];
    if (link != null) {
      try {
        final current = registry.forLink(link);
        _sources.removeWhere((s) => s.id == current.id);
        _sources.insert(0, current);
      } catch (_) {
        // A broken saved link must not stop you from picking a new source.
      }
    }
    // Native extensions finish loading after app start: add the ones that
    // show up while this screen is open instead of never searching them.
    ref.listenManual(readerSourcesProvider, (_, next) {
      if (!mounted) return;
      final lang = ref.read(contentLanguageProvider);
      final incognito = ref.read(incognitoSourceIdsProvider);
      final fresh = [
        for (final s in next.primary)
          if (matchesLanguage(lang, s.lang) &&
              !incognito.contains(s.id) &&
              !_sources.any((x) => x.id == s.id))
            s,
      ];
      if (fresh.isEmpty) return;
      setState(() {
        _sources.addAll(fresh);
        for (final s in fresh) {
          _searches[s.id] = _safeSearch(s, _query.text);
        }
      });
    });
    _runSearches();
  }

  @override
  void dispose() {
    _query.dispose();
    _moreFilter.dispose();
    super.dispose();
  }

  /// A source that throws straight away (instead of returning a failed
  /// future) shows its error in its row rather than breaking the screen.
  static Future<List<SourceSeries>> _safeSearch(ReaderSource s, String q) {
    try {
      return s.search(q).then((found) {
        // Covers from this source load with its headers (Referer…).
        CoverCache.useReaderSource(s, [for (final x in found) x.coverUrl]);
        return found;
      });
    } catch (e, st) {
      return Future.error(e, st);
    }
  }

  void _runSearches() {
    _searches.clear();
    for (final s in _sources) {
      _searches[s.id] = _safeSearch(s, _query.text);
    }
  }

  void _searchAll() => setState(_runSearches);

  void _add(ReaderSource s) => setState(() {
        if (!_sources.any((x) => x.id == s.id)) _sources.insert(0, s);
        _searches[s.id] = _safeSearch(s, _query.text);
      });

  void _pick(ReaderSource s, SourceSeries series) {
    if (_picked || !mounted) return;
    _picked = true;
    Navigator.of(context).pop(PickedSource(s, series));
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(readerSourcesProvider);
    final currentId = ref.watch(
        readingLinksProvider.select((m) => m[widget.entry.id]?.sourceId));
    final c = context.colors;
    final filter = _moreFilter.text.trim().toLowerCase();
    final lang = ref.watch(contentLanguageProvider);
    final more = [
      for (final s in registry.available)
        if (matchesLanguage(lang, s.lang) &&
            !_sources.any((x) => x.id == s.id) &&
            (filter.isEmpty || s.name.toLowerCase().contains(filter)))
          s,
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Choose a source')),
      body: ListView(
        // The Filter field in More sources must not hold the list back.
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _searchAll(),
              decoration: InputDecoration(
                hintText: 'Search title',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded),
                  onPressed: _searchAll,
                ),
              ),
            ),
          ),
          if (registry.installed.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                0,
                AppSpace.lg,
                AppSpace.sm,
              ),
              child: Card(
                child: ListTile(
                  leading: Icon(Icons.extension_outlined, color: c.primary),
                  title: const Text('Searching MangaDex'),
                  subtitle: const Text(
                    'Install extensions to search other sites too.',
                  ),
                  trailing: TextButton(
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ExtensionStoreScreen(),
                          ),
                        ),
                    child: const Text('Store'),
                  ),
                ),
              ),
            ),
          for (final s in _sources)
            _SourceResults(
              source: s,
              current: s.id == currentId,
              future: _searches[s.id],
              onRetry:
                  () => setState(() {
                    _searches[s.id] = _safeSearch(s, _query.text);
                  }),
              onPick: (series) => _pick(s, series),
            ),
          if (more.isNotEmpty || filter.isNotEmpty)
            ExpansionTile(
              leading: const Icon(Icons.add_circle_outline_rounded),
              title: const Text('More sources'),
              subtitle: Text(lang == null
                  ? '${more.length} other sites from your repos'
                  : '${more.length} other ${langName(lang)} sites from your repos'),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _moreFilter,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Filter sites',
                      prefixIcon: Icon(Icons.filter_list_rounded),
                    ),
                  ),
                ),
                for (final s in more.take(60))
                  ListTile(
                    dense: true,
                    title: Text(s.name),
                    subtitle: Text('${langName(s.lang)} · ${s.base}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.search_rounded),
                    onTap: () => _add(s),
                  ),
                if (more.length > 60)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Type to find more…',
                        style: context.text.bodySmall
                            ?.copyWith(color: c.onSurfaceVariant)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _SourceResults extends StatelessWidget {
  const _SourceResults({
    required this.source,
    required this.future,
    required this.onPick,
    required this.onRetry,
    this.current = false,
  });

  final ReaderSource source;
  final Future<List<SourceSeries>>? future;
  final void Function(SourceSeries) onPick;
  final VoidCallback onRetry;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    source.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall,
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                TagChip(langName(source.lang)),
                if (current) ...[
                  const SizedBox(width: 6),
                  const TagChip('Current', icon: Icons.check_rounded),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          FutureBuilder<List<SourceSeries>>(
            future: future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return SizedBox(
                  height: 204,
                  child: SkeletonGroup(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.lg,
                      ),
                      itemCount: 4,
                      separatorBuilder:
                          (_, _) => const SizedBox(width: 10),
                      itemBuilder:
                          (_, _) => const SizedBox(
                            width: 110,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SkeletonBox(
                                  width: 110,
                                  height: 156,
                                  radius: AppRadius.sm,
                                ),
                                SizedBox(height: 6),
                                SkeletonBox(
                                  width: 88,
                                  height: 12,
                                  radius: 6,
                                ),
                              ],
                            ),
                          ),
                    ),
                  ),
                );
              }
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.lg,
                    vertical: AppSpace.xs,
                  ),
                  child: PanelInlineError(
                    title: source.name,
                    message: friendlyError(snap.error!),
                    onRetry: onRetry,
                  ),
                );
              }
              final list = snap.data ?? const <SourceSeries>[];
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Text('No results',
                      style: context.text.bodySmall
                          ?.copyWith(color: c.onSurfaceVariant)),
                );
              }
              return SizedBox(
                height: 212,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, i) {
                    final s = list[i];
                    return SizedBox(
                      width: 110,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onPick(s),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CoverImage(
                                url: s.coverUrl,
                                title: s.title,
                                width: 110,
                                height: 156),
                            const SizedBox(height: 6),
                            Text(s.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.labelMedium),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
