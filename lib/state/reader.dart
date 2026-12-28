import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../app_flavor.dart';
import '../models/entry.dart';
import '../models/reader.dart';
import '../models/release_prediction.dart' show mergeReleaseDates;
import '../services/chapter_cache.dart';
import '../services/connectivity.dart';
import '../services/downloads.dart' show DownloadStore;
import '../services/extension_repo.dart' show Extension;
import '../services/mangadex.dart';
import '../services/series_tags.dart';
import '../services/sources/apk_source.dart';
import '../services/sources/mangadex_source.dart';
import '../services/sources/reader_source.dart';
import '../services/sources/site_source.dart';
import '../utils/tap_zones.dart';
import 'downloads.dart';
import 'extensions.dart';
import 'providers.dart';

// ---------------------------------------------------------------------------
// Sources
// ---------------------------------------------------------------------------

/// Every source Panel can read from right now.
class ReaderSourceRegistry {
  ReaderSourceRegistry({
    required this.mangadex,
    required this.installed,
    required this.available,
  })  : _byId = {
          for (final s in [...installed, ...available]) s.id: s,
        },
        _nativeByOrigin = {
          for (final s in installed)
            if (s is ApkSource && (s.baseUrl ?? '').isNotEmpty)
              SiteSource.origin(s.baseUrl!): s,
        };

  final MangaDexSource mangadex;

  /// Sources of the extensions installed on the phone: on Android, trusted
  /// extensions run natively ([ApkSource]); the rest are read as websites
  /// ([SiteSource]).
  final List<ReaderSource> installed;

  /// Other (non-18+) sites listed by your repos, not installed.
  final List<SiteSource> available;

  final Map<String, ReaderSource> _byId;

  /// Natively loaded extension sources by site origin, to spot old website
  /// links for a site whose extension now runs natively.
  final Map<String, ApkSource> _nativeByOrigin;

  /// Searched together when picking a source for a title.
  List<ReaderSource> get primary => [mangadex, ...installed];

  /// The source a title is linked to. Works even if the extension was
  /// uninstalled or the repos can't be reached: the link remembers the site.
  ReaderSource forLink(ReadingLink l) {
    if (l.sourceId == MangaDexSource.sourceId) return mangadex;
    if (AppFlavor.isPlay) {
      return UnavailableSource(
          name: l.sourceName, lang: l.sourceLang, reason: 'This source is not available in this build.');
    }
    final known = _byId[l.sourceId];
    if (known != null) return known;
    if (l.sourceId.startsWith(ApkSource.prefix)) {
      // Extension uninstalled or untrusted (or not on Android): explains itself.
      return ApkSource.missing(
          id: l.sourceId,
          name: l.sourceName,
          lang: l.sourceLang,
          baseUrl: l.sourceBaseUrl);
    }
    final base = l.sourceBaseUrl ?? l.sourceId.replaceFirst('site:', '');
    // Linked back when this extension was read as a website. Its series keys
    // are full web urls, which the native extension can't use, so the link
    // can't be moved silently — but the error should say how to fix it.
    final native = _nativeByOrigin[SiteSource.origin(base)];
    return SiteSource(
      name: l.sourceName,
      lang: l.sourceLang,
      baseUrl: base,
      unsupportedReason: native == null
          ? null
          : 'This title was linked to ${l.sourceName} as a website. Panel now '
              'runs the ${native.name} extension itself: tap "Change source" '
              'and pick ${native.name} again.',
    );
  }
}

/// Why an installed extension is being read as a plain website instead of
/// running natively, worded for the user. Null off Android (website reading
/// is the only option there, so the usual message fits).
String? _notNativeReason(ApkExtensions apk, Extension e) {
  if (!ApkBridge.supported) return null;
  final err = apk.errorFor(e.pkg);
  if (err != null && err.untrusted) {
    return "${e.name}'s extension is installed but not trusted yet. Trust it "
        'in Settings → Extension store to read it here.';
  }
  if (err != null) {
    final why = err.reason.trim();
    return "${e.name}'s extension couldn't be loaded"
        '${why.isEmpty ? '' : ' ($why)'}. Update or reinstall it, '
        'or pick another source.';
  }
  if (!apk.loaded) {
    return "${e.name}'s extension is still loading. Try again in a moment.";
  }
  return "${e.name}'s extension isn't running yet. Reload extensions in the "
      'Extension store, or pick another source.';
}

final readerSourcesProvider = Provider<ReaderSourceRegistry>((ref) {
  final mangadex = MangaDexSource(ref.read(mangaDexProvider));
  if (AppFlavor.isPlay) {
    return ReaderSourceRegistry(
        mangadex: mangadex, installed: const [], available: const []);
  }
  // Only rebuild when repos or installed apps change (not on APK progress).
  ref.watch(extensionStoreProvider
      .select((s) => (s.repoUrls, s.repos, s.installed)));
  final store = ref.read(extensionStoreProvider);
  // Installed extensions Panel runs natively (Android, trusted).
  final apk = ref.watch(apkExtensionsProvider);
  final native = {for (final s in apk.sources) s.pkg};
  final seen = <String>{};
  final installed = <ReaderSource>[
    for (final s in apk.sources)
      // MangaDex is built in (through its API).
      if (!(s.baseUrl ?? '').contains('mangadex.org') && seen.add(s.id)) s,
  ];
  final available = <SiteSource>[];
  for (final e in store.extensions) {
    final isInstalled = store.isInstalled(e);
    if (!isInstalled && e.isNsfw) continue;
    // Runs natively: its own code replaces Panel's website reader.
    if (isInstalled && native.contains(e.pkg)) continue;
    // Installed but not running natively (untrusted, failed, or still
    // loading): still try the site as a website (common themes work), but
    // when that fails say why, not "uses its own site layout".
    final reason = isInstalled ? _notNativeReason(apk, e) : null;
    for (final s in e.sources) {
      // MangaDex is built in (through its API).
      if (s.baseUrl.contains('mangadex.org')) continue;
      final src = SiteSource.fromExt(s, unsupportedReason: reason);
      if (!seen.add(src.id)) continue;
      if (isInstalled) {
        installed.add(src);
      } else {
        available.add(src);
      }
    }
  }
  int rank(ReaderSource s) => switch (s.lang) { 'en' => 0, 'all' => 1, _ => 2 };
  int order(ReaderSource a, ReaderSource b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  installed.sort(order);
  available.sort(order);
  return ReaderSourceRegistry(
    mangadex: mangadex,
           installed: installed,
    available: available,
  );
});

// ---------------------------------------------------------------------------
// Per-title reading links (source, scanlators, where you stopped)
// ---------------------------------------------------------------------------

class ReadingLinksNotifier extends Notifier<Map<String, ReadingLink>> {
  static const _key = 'reading_links_v1';

  @override
  Map<String, ReadingLink> build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw == null) return const {};
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const {};
      return {
        for (final e in j.entries)
          if (ReadingLink.fromJson(e.value) case final l?) '${e.key}': l,
      };
    } catch (_) {
      return const {};
    }
  }

  void _put(String entryId, ReadingLink? link) {
    final next = {...state};
    if (link == null) {
      next.remove(entryId);
    } else {
      next[entryId] = link;
    }
    state = next;
    unawaited(ref.read(sharedPrefsProvider).setString(_key, jsonEncode({
      for (final e in next.entries)
        if (!isPreviewId(e.key)) e.key: e.value.toJson()
    })));
  }

  /// Reads [entryId] from [series] on [source] from now on. Keeps the chapter
  /// number you were on so Resume still lands in the right place.
  void choose(String entryId, ReaderSource source, SourceSeries series) {
    final old = state[entryId];
    final base = switch (source) {
      SiteSource s => s.base,
      ApkSource s => s.baseUrl,
      _ => null,
    };
    final link = old != null
        ? old.movedTo(
            sourceId: source.id,
            sourceName: source.name,
            sourceLang: source.lang,
            sourceBaseUrl: base,
            series: series)
        : ReadingLink(
            sourceId: source.id,
            sourceName: source.name,
            sourceLang: source.lang,
            sourceBaseUrl: base,
            seriesKey: series.key,
            seriesTitle: series.title,
            seriesUrl: series.url,
          );
    _put(entryId, link);
  }

  /// The chapter count of [entryId] went down to [chapter] (quick decrease,
  /// chapter list): a bookmark further on is dropped so Continue Reading
  /// follows the new count instead of the old, higher chapter. A bookmark
  /// at or just past [chapter] stays (your page in it is still right).
  void syncToChapter(String entryId, int chapter) {
    final l = state[entryId];
    if (l == null) return;
    if (chapter == 0 || l.bookmarkAheadOf(chapter)) {
      _put(entryId, l.withoutBookmark());
    }
  }

  void setScanlators(String entryId, Set<String> scanlators) {
    final l = state[entryId];
    if (l != null) _put(entryId, l.copyWith(scanlators: scanlators));
  }

  /// Where you are in the reader: chapter, page and how far down that page
  /// ([offset], 0..1). Saved on the phone per title, so it survives closing
  /// the app. [finished] = you reached the last page.
  ///
  /// Only the reader's bookmark changes here. The library's chapter count
  /// (chapters read) moves separately, when you actually finish a chapter.
  void saveProgress(String entryId, ChapterInfo chapter,
      {required int page,
      double offset = 0,
      int? pageCount,
      bool finished = false}) {
    final l = state[entryId];
    if (l == null) return;
    final sameChapter = l.lastChapterKey == chapter.key;
    final o = offset.isFinite ? offset.clamp(0.0, 1.0).toDouble() : 0.0;
    // Nothing moved: skip the write (the reader saves often).
    if (sameChapter &&
        l.lastPage == page &&
        (l.lastPageOffset - o).abs() < 0.01 &&
        l.lastPageCount == pageCount &&
        l.lastFinished == (finished || l.lastFinished)) {
      return;
    }
    _put(
      entryId,
      l.copyWith(
        lastChapterKey: chapter.key,
        lastChapterNumber: chapter.number,
        lastScanlator: chapter.scanlatorLabel,
        lastPage: page,
        lastPageOffset: o,
        lastPageCount: pageCount,
        // Once finished, scrolling back up doesn't un-finish a chapter.
        lastFinished: finished || (sameChapter && l.lastFinished),
        lastReadAt: DateTime.now(),
      ),
    );
  }

  void unlink(String entryId) => _put(entryId, null);

  /// Gives [from]'s link (and where you stopped) to [to], and drops [from]'s.
  void move(String from, String to) {
    final l = state[from];
    if (l == null) return;
    _put(to, l);
    _put(from, null);
  }
}

/// Titles read without a trace (see [incognitoSourceIdsProvider]): read
/// privately from Discover (not in your list), or read from an extension
/// marked Incognito. Their bookmark (where you stopped) is kept so you can
/// pick up again; nothing else is recorded.
bool isIncognitoEntry(Ref ref, String entryId) {
  if (entryId.startsWith(privateEntryPrefix)) return true;
  try {
    final link = ref.read(readingLinksProvider)[entryId];
    return link != null &&
        ref.read(incognitoSourceIdsProvider).contains(link.sourceId);
  } catch (_) {
    return false;
  }
}

/// Ids of titles opened with "Read privately" start with this.
const privateEntryPrefix = 'incognito:';

/// A series being previewed in Incognito: held in memory only (see
/// [PreviewEntryNotifier]), never written to disk. Still an Incognito id,
/// so history, Stats and update checks already skip it.
const previewEntryPrefix = '${privateEntryPrefix}preview:';

bool isPreviewId(String entryId) => entryId.startsWith(previewEntryPrefix);

String previewEntryId(String sourceId, String seriesKey) =>
    '$previewEntryPrefix${base64Url.encode(utf8.encode('$sourceId\n$seriesKey'))}';

/// The id a series read privately from [sourceId] gets: the same every
/// time, so its bookmark is found again next time you read it privately.
String privateEntryId(String sourceId, String seriesKey) =>
    '$privateEntryPrefix${base64Url.encode(utf8.encode('$sourceId\n$seriesKey'))}';

/// Series opened with "Read privately" or saved inside the Incognito tab.
/// Stored separately (`incognito_saved_v1`) so they never appear in your main
/// library, history, or Stats.
class PrivateEntriesNotifier extends Notifier<Map<String, Entry>> {
  static const _key = 'incognito_saved_v1';

  @override
  Map<String, Entry> build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const {};
      final map = <String, Entry>{};
      for (final item in list) {
        if (item is Map) {
          final e = Entry.fromJson(Map<String, dynamic>.from(item));
          map[e.id] = e;
        }
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  void _persist(Map<String, Entry> map) {
    unawaited(ref
        .read(sharedPrefsProvider)
        .setString(_key, jsonEncode([for (final e in map.values) e.toJson()])));
  }

  /// The private stand-in for [series] on [source], linked to it and saved
  /// in the Incognito store.
  Entry open(ReaderSource source, SourceSeries series, EntryType type) {
    final id = privateEntryId(source.id, series.key);
    final entry = state[id] ??
        Entry(
          id: id,
          title: series.title,
          type: type,
          status: EntryStatus.reading,
          chapter: 0,
          position: 0,
          coverUrl: series.coverUrl,
          author: series.subtitle,
          createdAt: DateTime.now(),
        );
    final next = {...state, id: entry};
    state = next;
    _persist(next);
    final link = ref.read(readingLinksProvider)[id];
    if (link == null || link.sourceId != source.id) {
      ref.read(readingLinksProvider.notifier).choose(id, source, series);
    }
    return entry;
  }

  /// Saves [entry] (a title from your list, read from [link]'s source) in
  /// Incognito with its progress and bookmark. The caller removes it from
  /// the list. Returns the Incognito copy.
  Entry adopt(Entry entry, ReadingLink link) {
    final id = privateEntryId(link.sourceId, link.seriesKey);
    final moved = Entry(
      id: id,
      title: entry.title,
      type: entry.type,
      status: entry.status,
      chapter: entry.chapter,
      reread: entry.reread,
      position: 0,
      createdAt: entry.createdAt ?? DateTime.now(),
      coverUrl: entry.coverUrl,
      author: entry.author,
      totalChapters: entry.totalChapters,
      readOnUrl: entry.readOnUrl,
      lastReadAt: entry.lastReadAt,
    );
    final next = {...state, id: moved};
    state = next;
    _persist(next);
    ref.read(readingLinksProvider.notifier).move(entry.id, id);
    return moved;
  }

  /// A check of an Incognito title's chapter list finished: remembers when
  /// chapters came out (for [Entry.nextRelease]), the newest chapter number
  /// and when it was checked. Stays in the Incognito store.
  void noteReleases(String id, List<ChapterInfo> chapters, {int? latest}) {
    final e = state[id];
    if (e == null) return;
    final now = DateTime.now();
    final next = {
      ...state,
      id: e.copyWith(
        releaseDates: mergeReleaseDates(
          e.releaseDates,
          [for (final c in chapters) if (c.uploadedAt != null) c.uploadedAt!],
          latest: latest,
          previousLatest: e.latestChapter,
          now: now,
        ),
        latestChapter: latest == null ? null : Nullable(latest),
        latestCheckedAt: Nullable(now),
      ),
    };
    state = next;
    _persist(next);
  }

  void remove(String id) {
    if (!state.containsKey(id)) return;
    final next = {...state}..remove(id);
    state = next;
    _persist(next);
  }

  /// Puts a removed entry back (Undo).
  void restore(Entry e) {
    if (state.containsKey(e.id)) return;
    final next = {...state, e.id: e};
    state = next;
    _persist(next);
  }

  Future<void> save(Entry oldEntry, Entry newEntry) async {
    if (!state.containsKey(oldEntry.id)) return;
    final next = {...state, oldEntry.id: newEntry};
    state = next;
    _persist(next);
  }

  Future<void> bumpChapter(Entry e, int by) async {
    final raw = e.chapter + by;
    final target = by > 0 ? (raw > e.chapter ? raw : e.chapter) : raw;
    await setChapter(e, target < 0 ? 0 : target, maxOverride: by > 0 ? target : null);
  }

  /// Adds a reread: the count goes up and the chapter starts over at 0.
  Future<void> addReread(Entry e) async {
    await save(
      e,
      e.copyWith(
        reread: e.reread + 1,
        chapter: 0,
        lastReadAt: DateTime.now(),
      ),
    );
    ref.read(readingLinksProvider.notifier).syncToChapter(e.id, 0);
  }

  Future<void> setChapter(Entry e, int next, {int? maxOverride}) async {
    final max = maxOverride ?? e.knownChapters;
    final effectiveMax = max == null ? next : (max > e.chapter ? max : e.chapter);
    if (next > effectiveMax) {
      next = effectiveMax;
    }
    if (next == e.chapter) return;
    var optimistic = e.copyWith(chapter: next, lastReadAt: DateTime.now());
    if (next == 0 && e.chapter > 0) {
      optimistic = optimistic.copyWith(reread: e.reread + 1);
    }
    await save(e, optimistic);
    if (next < e.chapter) {
      ref.read(readingLinksProvider.notifier).syncToChapter(e.id, next);
    }
  }

  Future<void> linkSource(Entry e, SourceManga m) async {
    int? latest;
    try {
      latest = await ref.read(mangaDexProvider).latestChapter(m.id);
    } catch (_) {}
    if (!ref.mounted) return;
    final cur = state[e.id];
    if (cur == null) return;
    final cover = m.coverUrl?.trim() ?? '';
    final now = DateTime.now();
    await save(
      cur,
      cur.copyWith(
        sourceId: Nullable(m.sourceId),
        latestChapter: Nullable(latest),
        latestCheckedAt: Nullable(now),
        coverUrl: cover.isNotEmpty ? Nullable(cover) : null,
      ),
    );
  }

  Future<void> unlinkSource(Entry e) => save(
        e,
        e.copyWith(
          sourceId: const Nullable(noSourceFound),
          latestChapter: const Nullable(null),
        ),
      );

  Future<void> refreshLatest(Entry e) async {
    final id = MangaDexService.idFrom(e.sourceId);
    if (id == null) return;
    final latest = await ref.read(mangaDexProvider).latestChapter(id);
    if (!ref.mounted) return;
    final cur = state[e.id];
    if (cur == null) return;
    final now = DateTime.now();
    final newLatest = latest != null && (cur.latestChapter == null || latest > cur.latestChapter!)
        ? latest
        : cur.latestChapter;
    await save(
      cur,
      cur.copyWith(
        latestChapter: newLatest == null ? const Nullable(null) : Nullable(newLatest),
        latestCheckedAt: Nullable(now),
      ),
    );
  }
}

final privateEntriesProvider =
    NotifierProvider<PrivateEntriesNotifier, Map<String, Entry>>(
        PrivateEntriesNotifier.new);

/// The Incognito series being previewed, if any (one at a time). Memory
/// only: its entry lives here, its reading link (bookmark) in
/// [readingLinksProvider] state, and neither is ever persisted. [discard]
/// removes both; [save] is the one way to keep it.
class PreviewEntryNotifier extends Notifier<Entry?> {
  @override
  Entry? build() => null;

  /// Saving goes to the main list instead of Incognito (a preview started
  /// from Main Discover). Either way nothing is added until [save].
  bool _main = false;

  Entry start(ReaderSource source, SourceSeries series, EntryType type,
      {bool main = false}) {
    discard();
    _main = main;
    final e = Entry(
      id: previewEntryId(source.id, series.key),
      title: series.title,
      type: type,
      status: EntryStatus.reading,
      chapter: 0,
      position: 0,
      coverUrl: series.coverUrl,
      author: series.subtitle,
    );
    ref.read(readingLinksProvider.notifier).choose(e.id, source, series);
    state = e;
    return e;
  }

  /// Drops the preview and everything it held (a no-op when there is none).
  void discard() {
    final e = state;
    if (e == null) return;
    state = null;
    ref.read(readingLinksProvider.notifier).unlink(e.id);
    ref.read(readingModesProvider.notifier).set(e.id, null);
  }

  /// The user chose to keep it: added to the list it was previewed from
  /// (main or Incognito) with where they stopped, then the preview is
  /// dropped. Returns the saved entry, or null.
  Future<Entry?> save() async {
    final e = state;
    final link = e == null ? null : ref.read(readingLinksProvider)[e.id];
    if (e == null || link == null) return null;
    if (_main) {
      final entries = ref.read(entriesProvider.notifier);
      final dup = entries.findDuplicate(link.seriesTitle,
          sourceId: link.sourceId,
          seriesKey: link.seriesKey,
          url: link.seriesUrl);
      final added = dup ??
          await entries.add(
              title: link.seriesTitle,
              type: e.type,
              status: EntryStatus.reading,
              coverUrl: e.coverUrl,
              author: e.author);
      final links = ref.read(readingLinksProvider.notifier);
      // A title already in the list keeps its own source and progress.
      if (dup == null) {
        links.move(e.id, added.id);
      } else {
        links.unlink(e.id);
      }
      state = null;
      return added;
    }
    final saved = ref.read(privateEntriesProvider.notifier).open(
        ref.read(readerSourcesProvider).forLink(link),
        SourceSeries(
            key: link.seriesKey,
            title: link.seriesTitle,
            coverUrl: e.coverUrl,
            url: link.seriesUrl,
            subtitle: e.author),
        e.type);
    ref.read(readingLinksProvider.notifier).move(e.id, saved.id);
    state = null;
    return saved;
  }
}

/// Tags of series you looked at, saved on the phone (Main).
final seriesTagsStoreProvider = Provider<SeriesTagsStore>(
    (ref) => SeriesTagsStore(ref.read(sharedPrefsProvider)));

/// Same for Incognito: memory only, so nothing about what you browsed stays.
final incognitoTagsStoreProvider =
    Provider<SeriesTagsStore>((ref) => SeriesTagsStore());

/// Genres / tags of [entryId]'s series, from the source it's read on:
/// MangaDex's own, or what an extension lists. The last answer is kept
/// (see [SeriesTagsStore]) and shown while offline or when a source lists
/// none. Never throws.
final seriesTagsProvider =
    FutureProvider.family<List<String>, String>((ref, entryId) async {
  final link = ref.watch(readingLinksProvider.select((m) => m[entryId]));
  if (link == null) return const [];
  final incognito = entryId.startsWith(privateEntryPrefix) ||
      ref.read(incognitoSourceIdsProvider).contains(link.sourceId);
  final store = ref.read(
      incognito ? incognitoTagsStoreProvider : seriesTagsStoreProvider);
  final key = '${link.sourceId}\n${link.seriesKey}';
  final saved = store.get(key);
  try {
    final source = ref.read(readerSourcesProvider).forLink(link);
    final List<String> fresh;
    if (source is TagsSource) {
      fresh = await (source as TagsSource)
          .seriesTags(link.seriesKey, title: link.seriesTitle);
    } else {
      final hits = await source.search(link.seriesTitle);
      fresh = hits.where((s) => s.key == link.seriesKey).firstOrNull?.tags ??
          const [];
    }
    store.put(key, fresh);
    return fresh.isEmpty ? saved : fresh;
  } catch (_) {
    return saved;
  }
});

final previewEntryProvider =
    NotifierProvider<PreviewEntryNotifier, Entry?>(PreviewEntryNotifier.new);

/// [entryId] in your list, or a series being read privately.
Entry? findEntry(WidgetRef ref, String entryId, {bool watch = false}) {
  if (isPreviewId(entryId)) {
    final p = watch ? ref.watch(previewEntryProvider) : ref.read(previewEntryProvider);
    return p?.id == entryId ? p : null;
  }
  if (entryId.startsWith(privateEntryPrefix)) {
    return watch
        ? ref.watch(privateEntriesProvider.select((m) => m[entryId]))
        : ref.read(privateEntriesProvider)[entryId];
  }
  final list = watch
      ? ref.watch(entriesProvider).value
      : ref.read(entriesProvider).value;
  return (list ?? const <Entry>[]).where((e) => e.id == entryId).firstOrNull;
}

final readingLinksProvider =
    NotifierProvider<ReadingLinksNotifier, Map<String, ReadingLink>>(
        ReadingLinksNotifier.new);

// ---------------------------------------------------------------------------
// Chapters you finished in the reader
// ---------------------------------------------------------------------------

/// The chapters you read to the end in the reader, per title (by the
/// source's chapter key). Saved on the phone. This is what makes finishing
/// a chapter count exactly once: reaching the last page, scrolling past the
/// end and tapping "Next" all call [finish], and only the first call for a
/// chapter records anything.
class ReadChaptersNotifier extends Notifier<Map<String, Set<String>>> {
  static const _key = 'read_chapters_v1';

  /// Most recent keys kept per title; plenty for any series, and keeps the
  /// saved data small.
  static const maxPerTitle = 2000;

  @override
  Map<String, Set<String>> build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw == null) return const {};
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const {};
      return {
        for (final e in j.entries)
          if (e.value is List)
            '${e.key}': {
              for (final k in e.value as List)
                if (k is String) k,
            },
      };
    } catch (_) {
      return const {};
    }
  }

  bool isRead(String entryId, String chapterKey) =>
      state[entryId]?.contains(chapterKey) ?? false;

  /// You finished [chapter] of [entryId]: remember it and move the
  /// library's chapter count forward (never back). Returns false, and does
  /// nothing, when this chapter was already recorded.
  bool finish(String entryId, ChapterInfo chapter) {
    // Incognito: only the "where you stopped" bookmark is kept, no history.
    if (isIncognitoEntry(ref, entryId)) return false;
    final had = state[entryId] ?? const <String>{};
    if (had.contains(chapter.key)) return false;
    // Insertion order = oldest first, so trimming drops the oldest.
    var keys = <String>{...had, chapter.key};
    if (keys.length > maxPerTitle) {
      keys = keys.skip(keys.length - maxPerTitle).toSet();
    }
    state = {...state, entryId: keys};
    unawaited(ref.read(sharedPrefsProvider).setString(_key,
        jsonEncode({for (final e in state.entries) e.key: e.value.toList()})));
    final n = chapter.number;
    if (n != null) {
      unawaited(
          ref.read(entriesProvider.notifier).markReadUpTo(entryId, n.floor()));
    }
    return true;
  }

  /// Takes [chapters] back out of the finished set (Mark as unread).
  /// Doesn't touch the library's chapter number: the caller lowers that.
  void unfinish(String entryId, Iterable<ChapterInfo> chapters) {
    final had = state[entryId];
    if (had == null || had.isEmpty) return;
    final keys = {...had}..removeAll([for (final c in chapters) c.key]);
    if (keys.length == had.length) return;
    state = {...state, entryId: keys};
    unawaited(ref.read(sharedPrefsProvider).setString(_key,
        jsonEncode({for (final e in state.entries) e.key: e.value.toList()})));
  }

  /// Forgets a title's finished chapters (e.g. it was removed).
  void clear(String entryId) {
    if (!state.containsKey(entryId)) return;
    state = {...state}..remove(entryId);
    unawaited(ref.read(sharedPrefsProvider).setString(_key,
        jsonEncode({for (final e in state.entries) e.key: e.value.toList()})));
  }
}

final readChaptersProvider =
    NotifierProvider<ReadChaptersNotifier, Map<String, Set<String>>>(
        ReadChaptersNotifier.new);

// ---------------------------------------------------------------------------
// Favorite chapters
// ---------------------------------------------------------------------------

/// Chapters you starred, per title (by the source's chapter key). Saved on
/// the phone. Kept when the title is deleted (Undo brings it back as it
/// was); a key that a new source doesn't use simply stops matching.
class FavoriteChaptersNotifier extends Notifier<Map<String, Set<String>>> {
  static const _key = 'favorite_chapters_v1';

  @override
  Map<String, Set<String>> build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw == null) return const {};
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const {};
      return {
        for (final e in j.entries)
          if (e.value is List)
            '${e.key}': {
              for (final k in e.value as List)
                if (k is String) k,
            },
      };
    } catch (_) {
      return const {};
    }
  }

  bool isFavorite(String entryId, String chapterKey) =>
      state[entryId]?.contains(chapterKey) ?? false;

  /// Stars or un-stars [chapterKey]. Returns whether it's a favorite now.
  bool toggle(String entryId, String chapterKey) {
    final next = {...state};
    final keys = {...?next[entryId]};
    final on = keys.add(chapterKey);
    if (!on) keys.remove(chapterKey);
    if (keys.isEmpty) {
      next.remove(entryId);
    } else {
      next[entryId] = keys;
    }
    state = next;
    unawaited(ref.read(sharedPrefsProvider).setString(_key,
        jsonEncode({for (final e in next.entries) e.key: e.value.toList()})));
    return on;
  }
}

final favoriteChaptersProvider =
    NotifierProvider<FavoriteChaptersNotifier, Map<String, Set<String>>>(
        FavoriteChaptersNotifier.new);

/// Chapter keys ticked in a title's chapter list (multi-select). Empty =
/// not selecting. Memory only; dropped when the list closes.
final selectedChaptersProvider =
    StateProvider.autoDispose.family<Set<String>, String>((ref, entryId) => {});

/// The chapter list of a title shows only its favorites (for this session;
/// the app opens on the full list).
final favoritesOnlyProvider =
    StateProvider.family<bool, String>((ref, entryId) => false);

// ---------------------------------------------------------------------------
// Reading mode (paged right-to-left / left-to-right, long strip)
// ---------------------------------------------------------------------------

/// Reading modes you picked by hand, per title. Kept apart from the reading
/// link so the choice survives switching or unlinking the source.
class ReadingModesNotifier extends Notifier<Map<String, ReadingMode>> {
  static const _key = 'reading_modes_v1';

  @override
  Map<String, ReadingMode> build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw == null) return const {};
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const {};
      return {
        for (final e in j.entries)
          if (ReadingMode.fromKey(e.value) case final m?) '${e.key}': m,
      };
    } catch (_) {
      return const {};
    }
  }

  /// [mode] = null goes back to the default for the title's type.
  void set(String entryId, ReadingMode? mode) {
    if (state[entryId] == mode) return;
    final next = {...state};
    if (mode == null) {
      next.remove(entryId);
    } else {
      next[entryId] = mode;
    }
    state = next;
    unawaited(ref.read(sharedPrefsProvider).setString(_key, jsonEncode({
      for (final e in next.entries)
        if (!isPreviewId(e.key)) e.key: e.value.key
    })));
  }
}

final readingModesProvider =
    NotifierProvider<ReadingModesNotifier, Map<String, ReadingMode>>(
        ReadingModesNotifier.new);

/// The mode a title reads in: the one you picked for it, otherwise the
/// default for its type ([defaultReadingMode]).
final readingModeProvider =
    Provider.family<ReadingMode, String>((ref, entryId) {
  final picked = ref.watch(readingModesProvider.select((m) => m[entryId]));
  if (picked != null) return picked;
  final Entry? entry = isPreviewId(entryId)
      ? ref.watch(previewEntryProvider)
      : entryId.startsWith(privateEntryPrefix)
      ? ref.watch(privateEntriesProvider.select((m) => m[entryId]))
      : ref.watch(entriesProvider.select((s) => (s.value ?? const [])
          .where((e) => e.id == entryId)
          .firstOrNull));
  final link = ref.watch(readingLinksProvider.select((m) => m[entryId]));
  return defaultReadingMode(
    entry?.type.label,
    title: entry?.title,
    sourceName: link?.sourceName,
  );
});

// ---------------------------------------------------------------------------
// Continuous scrolling (long strip)
// ---------------------------------------------------------------------------

/// In the long strip, scrolling past the end of a chapter carries straight
/// on into the next one (and scrolling up past the top into the previous
/// one). On by default; can be turned off in the reader's settings, which
/// brings back one chapter at a time with a "Next" button at the end.
class ContinuousScrollNotifier extends Notifier<bool> {
  static const _key = 'reader_continuous_v1';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_key) ?? true;

  void set(bool on) {
    if (state == on) return;
    state = on;
    unawaited(ref.read(sharedPrefsProvider).setBool(_key, on));
  }
}

final continuousScrollProvider =
    NotifierProvider<ContinuousScrollNotifier, bool>(
        ContinuousScrollNotifier.new);

// ---------------------------------------------------------------------------
// Taps and zoom (reader settings, for every title)
// ---------------------------------------------------------------------------

/// Where taps turn pages (see [TapZones]).
class TapZonesNotifier extends Notifier<TapZones> {
  static const _key = 'reader_tap_zones_v1';

  @override
  TapZones build() =>
      TapZones.fromKey(ref.read(sharedPrefsProvider).getString(_key));

  void set(TapZones zones) {
    if (state == zones) return;
    state = zones;
    unawaited(ref.read(sharedPrefsProvider).setString(_key, zones.key));
  }
}

final tapZonesProvider =
    NotifierProvider<TapZonesNotifier, TapZones>(TapZonesNotifier.new);

/// Double tap zooms in (and back out). On by default. Off, single taps
/// act at once instead of waiting a moment to see if a second one follows.
class DoubleTapZoomNotifier extends Notifier<bool> {
  static const _key = 'reader_double_tap_zoom_v1';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_key) ?? true;

  void set(bool on) {
    if (state == on) return;
    state = on;
    unawaited(ref.read(sharedPrefsProvider).setBool(_key, on));
  }
}

final doubleTapZoomProvider =
    NotifierProvider<DoubleTapZoomNotifier, bool>(DoubleTapZoomNotifier.new);

/// Thin page-progress line along the bottom of the reader. On by default.
class ReaderProgressBarNotifier extends Notifier<bool> {
  static const _key = 'reader_progress_bar_v1';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_key) ?? true;

  void set(bool on) {
    if (state == on) return;
    state = on;
    unawaited(ref.read(sharedPrefsProvider).setBool(_key, on));
  }
}

final readerProgressBarProvider =
    NotifierProvider<ReaderProgressBarNotifier, bool>(
        ReaderProgressBarNotifier.new);

/// Frosted-glass reader bars. Off by default: a live backdrop blur costs GPU
/// time and memory, which low-end phones don't have to spare.
class BlurChromeNotifier extends Notifier<bool> {
  static const _key = 'blur_chrome_v1';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_key) ?? false;

  void set(bool on) {
    if (state == on) return;
    state = on;
    unawaited(ref.read(sharedPrefsProvider).setBool(_key, on));
  }
}

final blurChromeProvider =
    NotifierProvider<BlurChromeNotifier, bool>(BlurChromeNotifier.new);

// ---------------------------------------------------------------------------
// Chapter lists (offline first)
// ---------------------------------------------------------------------------

class ChapterList {
  const ChapterList({
    this.chapters = const [],
    this.fetchedAt,
    this.loading = false,
    this.error,
    this.downloadedOnly = false,
  });

  /// Newest first, as the source lists them.
  final List<ChapterInfo> chapters;
  final DateTime? fetchedAt;

  /// Asking the source right now.
  final bool loading;

  /// The last try failed (the saved list, if any, is still shown).
  final SourceException? error;

  /// Offline with no saved list: only downloaded chapters are known.
  final bool downloadedOnly;

  ChapterList copyWith({bool? loading, SourceException? error, bool clearError = false}) =>
      ChapterList(
        chapters: chapters,
        fetchedAt: fetchedAt,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        downloadedOnly: downloadedOnly,
      );
}

/// The chapter list of one title on its chosen source. Shows the copy saved
/// on the phone straight away, then asks the source for a fresh one when
/// there's a connection. Never throws: errors are kept in [ChapterList.error].
class ChaptersNotifier extends Notifier<ChapterList> {
  ChaptersNotifier(this.entryId);
  final String entryId;

  int _gen = 0;

  @override
  ChapterList build() {
    final key = ref.watch(readingLinksProvider.select((m) {
      final l = m[entryId];
      return l == null ? null : '${l.sourceId}\n${l.seriesKey}';
    }));
    final gen = ++_gen;
    if (key == null) return const ChapterList();
    unawaited(Future<void>.delayed(Duration.zero, () => _load(gen)));
    return const ChapterList(loading: true);
  }

  bool _live(int gen) => ref.mounted && gen == _gen;

  Future<void> _load(int gen) async {
    final link = ref.read(readingLinksProvider)[entryId];
    if (link == null || !_live(gen)) return;
    // A preview never touches the disk cache.
    final cached = isPreviewId(entryId)
        ? null
        : await ChapterCache.read(link.sourceId, link.seriesKey);
    if (!_live(gen)) return;
    if (cached != null && cached.chapters.isNotEmpty) {
      state = ChapterList(
          chapters: cached.chapters, fetchedAt: cached.fetchedAt, loading: true);
      double? newest;
      for (final c in cached.chapters) {
        final n = c.number;
        if (n != null && (newest == null || n > newest)) newest = n;
      }
      if (newest != null && !entryId.startsWith(privateEntryPrefix)) {
        unawaited(ref
            .read(entriesProvider.notifier)
            .noteLatestFromReader(entryId, newest.floor()));
      }
      if (entryId.startsWith(privateEntryPrefix)) {
        ref
            .read(privateEntriesProvider.notifier)
            .noteReleases(entryId, cached.chapters, latest: newest?.floor());
      } else {
        unawaited(ref
            .read(entriesProvider.notifier)
            .noteReleaseDates(entryId, cached.chapters));
      }
    }
    await _fetch(gen);
  }

  /// Asks the source again (pull to refresh).
  Future<void> refresh() => _fetch(_gen);

  Future<void>? _inFlight;
  int _inFlightGen = -1;

  /// One request per title: a pull-to-refresh, the 5-hour check, Smart
  /// Update and the first load share the fetch already running.
  Future<void> _fetch(int gen) {
    final running = _inFlight;
    if (running != null && _inFlightGen == gen) return running;
    _inFlightGen = gen;
    final f = _fetchNow(gen);
    _inFlight = f;
    return f.whenComplete(() {
      if (identical(_inFlight, f)) _inFlight = null;
    });
  }

  Future<void> _fetchNow(int gen) async {
    final link = ref.read(readingLinksProvider)[entryId];
    if (link == null || !_live(gen)) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final source = ref.read(readerSourcesProvider).forLink(link);
      final list = await source.chapters(link.seriesKey);
      if (!_live(gen)) return;
      // What was known until now (the saved copy, or the last fetch): new
      // chapters are the ones it didn't have.
      final before = state.downloadedOnly ? const <ChapterInfo>[] : state.chapters;
      // An empty answer over a known list is a glitch, not a deletion.
      if (list.isEmpty && before.isNotEmpty) {
        state = state.copyWith(loading: false);
        return;
      }
      state = ChapterList(chapters: list, fetchedAt: DateTime.now());
      _autoDownload(before, list, link);
      ref.read(onlineProvider.notifier).state = true;
      if (!isPreviewId(entryId)) {
        unawaited(ChapterCache.write(link.sourceId, link.seriesKey, list));
      }
      // More chapters out than we knew: the library shows them as new.
      double? newest;
      for (final c in list) {
        final n = c.number;
        if (n != null && (newest == null || n > newest)) newest = n;
      }
      if (newest != null && !entryId.startsWith(privateEntryPrefix)) {
        unawaited(ref
            .read(entriesProvider.notifier)
            .noteLatestFromReader(entryId, newest.floor()));
      }
      // Release dates feed the next-chapter guess, for any title (no extra
      // request: the list was loaded anyway).
      if (entryId.startsWith(privateEntryPrefix)) {
        ref
            .read(privateEntriesProvider.notifier)
            .noteReleases(entryId, list, latest: newest?.floor());
      } else {
        unawaited(ref
            .read(entriesProvider.notifier)
            .noteReleaseDates(entryId, list));
      }
    } catch (e) {
      if (!_live(gen)) return;
      final err = sourceError(e, link.sourceName);
      // One site failing (down, blocked, slow) isn't the phone being
      // offline: only say so once a real connection check agrees.
      if (err.offline) unawaited(_confirmOffline());
      if (state.chapters.isNotEmpty && !state.downloadedOnly) {
        state = state.copyWith(loading: false, error: err);
      } else {
        // No saved list: offer whatever is downloaded.
        final downloaded = ref.read(downloadsProvider).forEntry(entryId)
          ..sort((a, b) => (b.chapter.number ?? 0).compareTo(a.chapter.number ?? 0));
        state = ChapterList(
          chapters: [for (final d in downloaded) d.chapter],
          error: err,
          downloadedOnly: downloaded.isNotEmpty,
        );
      }
    }
  }

  /// Auto-download on for this title: queues the chapters that just
  /// appeared and you haven't read (see [chaptersToAutoDownload]).
  void _autoDownload(
      List<ChapterInfo> before, List<ChapterInfo> now, ReadingLink link) {
    try {
      if (!DownloadStore.supported) return;
      if (!ref.read(autoDownloadProvider).contains(entryId)) return;
      final entry = (ref.read(entriesProvider).value ?? const <Entry>[])
          .where((e) => e.id == entryId)
          .firstOrNull;
      if (entry == null) return;
      final fresh = chaptersToAutoDownload(
        before: before,
        now: now,
        readUpTo: entry.chapter,
        scanlators: link.scanlators,
      );
      if (fresh.isEmpty) return;
      ref.read(downloadsProvider.notifier).enqueue(entry, link, fresh);
    } catch (_) {
      // Downloads not ready (or not possible here): the next check retries.
    }
  }

  Future<void> _confirmOffline() async {
    final online = await ConnectivityService.isOnline(force: true);
    if (!ref.mounted) return;
    if (online) {
      ConnectivityService.markOnline();
    } else {
      ref.read(onlineProvider.notifier).state = false;
    }
  }

  /// Waits until the current load is over (a fresh list or an error).
  Future<ChapterList> settled() async {
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (ref.mounted && DateTime.now().isBefore(end)) {
      if (!state.loading) return state;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return state;
  }

  /// Waits until there's a list to work with: the saved copy, a fresh one,
  /// or an error.
  Future<ChapterList> ready() async {
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (ref.mounted && DateTime.now().isBefore(end)) {
      final s = state;
      if (s.chapters.isNotEmpty || !s.loading) return s;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    return state;
  }
}

final chaptersProvider =
    NotifierProvider.family<ChaptersNotifier, ChapterList, String>(
        ChaptersNotifier.new);

// ---------------------------------------------------------------------------
// Resume
// ---------------------------------------------------------------------------

class ResumeTarget {
  const ResumeTarget(this.order, this.index, this.page,
      {this.offset = 0, this.caughtUp = false});

  /// Oldest-first chapters the reader moves through (scanlator filter
  /// applied, one release per chapter number).
  final List<ChapterInfo> order;
  final int index;

  /// 0-based page to open at, and how far down it (0..1).
  final int page;
  final double offset;

  /// Every chapter is read; [index] is the last one.
  final bool caughtUp;

  ChapterInfo get chapter => order[index];
}

class FilteredChaptersInfo {
  const FilteredChaptersInfo({
    required this.allChapters,
    required this.filteredChapters,
    required this.readingOrderList,
    required this.activeScanlators,
    required this.unfilteredTotal,
    required this.filteredTotal,
    required this.latestFilteredChapter,
    required this.unfilteredLatest,
    required this.isFiltered,
  });

  final List<ChapterInfo> allChapters;
  final List<ChapterInfo> filteredChapters;
  final List<ChapterInfo> readingOrderList;
  final Set<String> activeScanlators;
  final int unfilteredTotal;
  final int filteredTotal;
  final double? latestFilteredChapter;
  final int? unfilteredLatest;
  final bool isFiltered;

  bool get isEmpty => filteredTotal == 0;

  int get count => filteredTotal;
  double? get firstNumber => readingOrderList.isNotEmpty ? readingOrderList.first.number : null;
  double? get maxNumber => latestFilteredChapter;

  String get subtitleLabel {
    if (!isFiltered) {
      return unfilteredTotal > 0 ? '$unfilteredTotal chapters · tap to jump' : 'tap to jump';
    }
    final groupDesc = activeScanlators.length == 1
        ? activeScanlators.first.toLowerCase()
        : '${activeScanlators.length} groups';
    return '$filteredTotal chapters · $groupDesc · tap to jump';
  }

  int findCurrentIndex(int currentChapterNum) {
    if (readingOrderList.isEmpty) return -1;
    int bestIdx = -1;
    double bestDiff = double.infinity;
    for (var i = 0; i < readingOrderList.length; i++) {
      final n = readingOrderList[i].number;
      if (n != null) {
        final diff = (n - currentChapterNum).abs();
        if (diff < bestDiff) {
          bestDiff = diff;
          bestIdx = i;
        }
      }
    }
    if (bestIdx < 0) {
      bestIdx = (currentChapterNum - 1).clamp(0, readingOrderList.length - 1);
    }
    return bestIdx;
  }
}

FilteredChaptersInfo getFilteredChaptersInfo(
    Entry entry, ReadingLink? link, List<ChapterInfo> allChapters) {
  final counts = <String, int>{};
  for (final ch in allChapters) {
    counts[ch.scanlatorLabel] = (counts[ch.scanlatorLabel] ?? 0) + 1;
  }
  final isFiltered = link != null && link.scanlators.isNotEmpty;
  final active = link?.scanlators.where(counts.containsKey).toSet() ?? const {};
  final shown = isFiltered && active.isEmpty
      ? const <ChapterInfo>[]
      : filterByScanlator(allChapters, active);
  final order = readingOrder(shown, preferred: link?.lastScanlator);

  double? latestNum;
  if (order.isNotEmpty) {
    for (final c in order) {
      if (c.number != null) {
        if (latestNum == null || c.number! > latestNum) {
          latestNum = c.number;
        }
      }
    }
  }

  double? maxAllNum;
  for (final c in allChapters) {
    if (c.number != null) {
      if (maxAllNum == null || c.number! > maxAllNum) {
        maxAllNum = c.number;
      }
    }
  }
  final latestCh = entry.latestChapter;
  final effectiveLatest = (latestCh != null && maxAllNum != null)
      ? (latestCh > maxAllNum.floor() ? latestCh : maxAllNum.floor())
      : (latestCh ?? maxAllNum?.floor());

  return FilteredChaptersInfo(
    allChapters: allChapters,
    filteredChapters: shown,
    readingOrderList: order,
    activeScanlators: active,
    unfilteredTotal: entry.knownChapters ?? allChapters.length,
    filteredTotal: order.length,
    latestFilteredChapter: latestNum,
    unfilteredLatest: effectiveLatest,
    isFiltered: isFiltered,
  );
}

final filteredChaptersProvider =
    Provider.family<FilteredChaptersInfo, String>((ref, entryId) {
  final entry = ref.watch(entriesProvider).value?.where((e) => e.id == entryId).firstOrNull;
  final link = ref.watch(readingLinksProvider)[entryId];
  final chapterList = ref.watch(chaptersProvider(entryId));
  if (entry == null) {
    return const FilteredChaptersInfo(
      allChapters: [],
      filteredChapters: [],
      readingOrderList: [],
      activeScanlators: {},
      unfilteredTotal: 0,
      filteredTotal: 0,
      latestFilteredChapter: null,
      unfilteredLatest: null,
      isFiltered: false,
    );
  }
  return getFilteredChaptersInfo(entry, link, chapterList.chapters);
});

/// Where Resume opens: the chapter and page you stopped at; the next
/// chapter if you finished it; otherwise the first chapter after the one
/// your library says you're on (or the very first, if you haven't started).
ResumeTarget? resolveResume(Entry e, ReadingLink link, List<ChapterInfo> all) {
  final info = getFilteredChaptersInfo(e, link, all);
  final order = info.readingOrderList;
  if (order.isEmpty) return null;

  final lastN = link.lastChapterNumber;
  // You moved the chapter forward by hand past where the reader stopped.
  final aheadOfReader = lastN != null && e.chapter > lastN.floor();
  if (link.hasProgress && !aheadOfReader) {
    var i = link.lastChapterKey == null
        ? -1
        : order.indexWhere((c) => c.key == link.lastChapterKey);
    if (i < 0 && lastN != null) i = order.indexWhere((c) => c.number == lastN);
    if (i >= 0) {
      if (!link.lastFinished) {
        return ResumeTarget(order, i, link.lastPage,
            offset: link.lastPageOffset);
      }
      if (i + 1 < order.length) return ResumeTarget(order, i + 1, 0);
      return ResumeTarget(order, i, 0, caughtUp: true);
    }
  }
  if (e.chapter <= 0) return ResumeTarget(order, 0, 0);
  final next = order.indexWhere((c) => c.number != null && c.number! > e.chapter);
  if (next >= 0) return ResumeTarget(order, next, 0);

  // Fallback if current chapter / last-read chapter is filtered out or past filtered set:
  if (lastN != null) {
    int bestIdx = 0;
    double bestDiff = double.infinity;
    for (var i = 0; i < order.length; i++) {
      final n = order[i].number;
      if (n != null) {
        final diff = (n - lastN).abs();
        if (diff < bestDiff) {
          bestDiff = diff;
          bestIdx = i;
        }
      }
    }
    return ResumeTarget(order, bestIdx, 0);
  }

  return ResumeTarget(order, order.length - 1, 0, caughtUp: true);
}

// ---------------------------------------------------------------------------
// The main read button
// ---------------------------------------------------------------------------

/// "Ch. 12", "Ch. 12.5", or the chapter's name when it has no number.
String chapterButtonLabel(ChapterInfo c) {
  final n = c.number;
  if (n == null) return c.name;
  return n == n.roundToDouble() ? 'Ch. ${n.toInt()}' : 'Ch. $n';
}

String _num(double n) => n == n.roundToDouble() ? '${n.toInt()}' : '$n';

/// What the main read button says: "Start Reading" for a title you haven't
/// started, otherwise "Continue Reading: Ch. 12, Page 4" — exactly where
/// Resume will open. Uses [chapters] (the title's chapter list, if loaded)
/// to work out the next chapter after a finished one; without it, falls
/// back to the saved bookmark.
String readButtonLabel(
    Entry e, ReadingLink? link, List<ChapterInfo> chapters) {
  final started = (link?.hasProgress ?? false) || e.chapter > 0;
  if (!started) return 'Start Reading';

  if (link != null && chapters.isNotEmpty) {
    final t = resolveResume(e, link, chapters);
    if (t != null) {
      if (t.caughtUp) return 'Caught up · ${chapterButtonLabel(t.chapter)}';
      return 'Continue Reading: ${chapterButtonLabel(t.chapter)}, '
          'Page ${t.page + 1}';
    }
  }

  // No chapter list yet: go by the bookmark alone.
  final n = link?.lastChapterNumber;
  final aheadOfReader = n != null && e.chapter > n.floor();
  if (link != null && link.hasProgress && !aheadOfReader) {
    if (!link.lastFinished && n != null) {
      return 'Continue Reading: Ch. ${_num(n)}, Page ${link.lastPage + 1}';
    }
    if (n != null) return 'Continue Reading: after Ch. ${_num(n)}';
    return 'Continue Reading';
  }
  return 'Continue Reading: Ch. ${e.chapter + 1}';
}
