import 'dart:async';
import 'dart:convert';

import '../app_flavor.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/entry.dart';
import '../models/reader.dart' show ChapterInfo, ReadingLink, SourceSeries;
import '../models/release_prediction.dart' show mergeReleaseDates;
import '../services/anilist.dart';
import '../services/background.dart';
import '../services/chapter_cache.dart';
import '../services/connectivity.dart';
import '../services/cover_cache.dart';
import '../services/extension_covers.dart';
import '../services/extension_repo.dart';
import '../services/local_store.dart';
import '../services/mangadex.dart';
import '../services/sources/mangadex_source.dart';
import '../services/sources/reader_source.dart';
import '../services/update_checker.dart';
import '../services/updater.dart';
import '../utils/fuzzy.dart';
import '../utils/import_merge.dart';
import 'downloads.dart';
import 'extensions.dart';
import 'inbox.dart';
import 'reader.dart';

// ---------------------------------------------------------------------------
// Core services
// ---------------------------------------------------------------------------

/// Loaded once in main() so settings are known before the first frame.
final sharedPrefsProvider = Provider<SharedPreferences>(
    (ref) => throw UnimplementedError('Override in main()'));

final aniListProvider = Provider<AniListService>((ref) => AniListService());

final mangaDexProvider = Provider<MangaDexService>((ref) => MangaDexService());

/// True while a new-chapter check is running in the app.
final updateCheckingProvider = StateProvider<bool>((ref) => false);

/// When the new-chapter check last ran (here or in the background job).
/// Invalidated after every in-app check.
final lastUpdateCheckProvider =
    FutureProvider<DateTime?>((ref) => UpdateChecker().lastCheck());

// ---------------------------------------------------------------------------
// Theme
// ---------------------------------------------------------------------------

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _key = 'theme_mode';

  @override
  ThemeMode build() {
    final i = ref.read(sharedPrefsProvider).getInt(_key);
    if (i != null && i >= 0 && i < ThemeMode.values.length) {
      return ThemeMode.values[i];
    }
    return ThemeMode.system;
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(sharedPrefsProvider).setInt(_key, mode.index);
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

// ---------------------------------------------------------------------------
// The reader's list
// ---------------------------------------------------------------------------

/// False after an online job (new chapters, covers, chapter lists) found no
/// connection. Everything in the library keeps working (covers included,
/// from [CoverCache]); it's only shown — as a small header icon and a short
/// toast — so people know why new chapters / covers aren't updating.
final onlineProvider = StateProvider<bool>((ref) => true);

/// Progress of the background "find missing covers" job, or null when idle.
final coverFillProvider =
    StateProvider<({int done, int total})?>((ref) => null);

/// Whether a title's cover should be looked up (again):
/// - it has none, or
/// - the cover link turned out broken ([broken], from [CoverCache]), or
/// - it's linked to MangaDex series [mangaDexId] and its MangaDex cover
///   link can't be right (wrong series, no file name, malformed).
///
/// A cover from elsewhere (AniList, a site, one you picked) on a
/// MangaDex-linked title is left alone unless it's broken.
bool coverNeedsLookup(Entry e, {String? mangaDexId, bool broken = false}) {
  final u = e.coverUrl?.trim() ?? '';
  if (u.isEmpty || broken) return true;
  if (mangaDexId == null) return false;
  return MangaDexService.repairCoverUrl(u, mangaDexId) == null;
}

/// [e]'s MangaDex cover link fixed without asking MangaDex (old link forms,
/// a doubled size suffix…), or null when there's nothing to fix that way.
String? repairedMangaDexCover(Entry e, String mangaDexId) {
  final u = e.coverUrl?.trim() ?? '';
  if (u.isEmpty) return null;
  final fixed = MangaDexService.repairCoverUrl(u, mangaDexId);
  return (fixed == null || fixed == u) ? null : fixed;
}

/// The list, saved on the phone only (see [LocalStore]). Every change is
/// saved straight away and works with no connection. Online extras — new
/// chapter checks and missing covers — run when the app opens, when it
/// comes back to the foreground, and on pull-to-refresh, and quietly wait
/// for the next try when offline.
class EntriesNotifier extends AsyncNotifier<List<Entry>> {
  List<Entry> get _current => state.value ?? const [];

  AppLifecycleListener? _lifecycle;

  @override
  Future<List<Entry>> build() async {
    _lifecycle?.dispose();
    try {
      _lifecycle = AppLifecycleListener(
        onResume: () {
          _foreground = true;
          if (!ref.read(onlineProvider)) {
            _offlineAttempt = 0;
            _scheduleOfflineRetry();
          }
          unawaited(refresh());
        },
        // Leaving the app: write what's waiting now (the OS may kill it), and
        // stop looking for the connection until it's back on screen.
        onHide: () {
          _foreground = false;
          _offlineRetry?.cancel();
          _flushToDisk();
        },
        onPause: _flushToDisk,
        onDetach: _flushToDisk,
      );
    } catch (_) {}
    ref.onDispose(() {
      _lifecycle?.dispose();
      _offlineRetry?.cancel();
      _flushToDisk();
    });

    // Marked offline: check again now and then (5 s, 10 s, 20 s … at most
    // every minute) while the app is open, so the offline icon and toast
    // never stay stuck after the connection is back.
    ref.listen<bool>(onlineProvider, (_, online) {
      _offlineRetry?.cancel();
      if (online) {
        _offlineAttempt = 0;
      } else {
        _scheduleOfflineRetry();
      }
    });

    // Re-register extension cover headers/fetchers once native extensions load.
    ref.listen(readerSourcesProvider, (_, _) {
      if (state.hasValue) _rememberCoverSources(_current);
    });

    final prefs = ref.read(sharedPrefsProvider);
    // Fold in what the background job found while the app was closed. Uses
    // the settings main() just loaded: no extra round trip before the list
    // shows (patches written after that are picked up on the next resume).
    final startup = await LocalStore.loadForStartup(prefs);
    var saved = startup.entries;
    final repaired = _repairCoverLinks(saved);
    final restored = _restoreRememberedCovers(repaired);
    final mutated = startup.patched ||
        !identical(repaired, saved) ||
        !identical(restored, repaired);
    saved = restored;
    if (mutated) {
      unawaited(LocalStore.writeEntries(saved));
    }
    // A cover that turns out broken (removed from the site, wrong link) is
    // looked up again from the title's source.
    void onBroken(String url) {
      if (!ref.mounted) return;
      if (!_current.any((e) => e.coverUrl?.trim() == url)) return;
      _brokenTimer?.cancel();
      _brokenTimer = Timer(const Duration(seconds: 2), () {
        if (ref.mounted) unawaited(fillMissingCovers());
      });
    }

    CoverCache.onBroken = onBroken;
    ref.onDispose(() {
      _brokenTimer?.cancel();
      if (CoverCache.onBroken == onBroken) CoverCache.onBroken = null;
    });
    // After the first frames draw: save covers on disk and run background
    // update/cover checks without competing with launch rendering.
    unawaited(Future<void>.delayed(const Duration(milliseconds: 800), () async {
      if (!ref.mounted) return;
      _saveCovers(_current);
      await _runLibraryRepair();
      await refresh();
    }));
    return saved;
  }

  // ---- local state ----

  void _set(List<Entry> list) {
    state = AsyncData(list);
    // Coalesced: a burst of changes (reading, imports) is saved once.
    LocalStore.writeEntriesSoon(list);
    _saveCovers(list);
  }

  bool _foreground = true;
  Timer? _offlineRetry;
  int _offlineAttempt = 0;

  void _scheduleOfflineRetry() {
    _offlineRetry?.cancel();
    if (!_foreground) return;
    _offlineRetry =
        Timer(ConnectivityService.retryDelay(_offlineAttempt++), () async {
      if (!ref.mounted || !_foreground || ref.read(onlineProvider)) return;
      final online = await ConnectivityService.isOnline(force: true);
      if (!ref.mounted) return;
      if (online) {
        _setOnline(true);
        unawaited(refresh());
      } else {
        _scheduleOfflineRetry();
      }
    });
  }

  static void _flushToDisk() {
    unawaited(LocalStore.flushEntries());
    unawaited(CoverCache.flushIndex());
  }

  String _coverUrls = '';
  Timer? _brokenTimer;

  /// The reading links the cover headers were last worked out from.
  Map<String, Object?>? _linksSeen;

  Map<String, Object?>? _readLinks() {
    try {
      return ref.read(readingLinksProvider);
    } catch (_) {
      return null;
    }
  }

  /// Restores persisted cover URLs from [CoverCache]'s cover index if an
  /// entry lost its `coverUrl` across migration/re-login/import.
  List<Entry> _restoreRememberedCovers(List<Entry> list) {
    var changed = false;
    final out = <Entry>[];
    for (final e in list) {
      final cur = e.coverUrl?.trim() ?? '';
      if (cur.isEmpty) {
        final remembered = CoverCache.rememberedUrl(e.id);
        if (remembered != null && remembered.isNotEmpty) {
          changed = true;
          out.add(e.copyWith(coverUrl: Nullable(remembered)));
          continue;
        }
      }
      out.add(e);
    }
    return changed ? out : list;
  }

  /// Fixes MangaDex cover links that can be fixed without a lookup (forms
  /// older versions saved). Ones that can't are looked up by
  /// [fillMissingCovers].
  List<Entry> _repairCoverLinks(List<Entry> list) {
    var changed = false;
    final out = <Entry>[];
    for (final e in list) {
      final md = _mangaDexIdOf(e);
      final fixed = md == null ? null : repairedMangaDexCover(e, md);
      if (fixed == null) {
        out.add(e);
      } else {
        changed = true;
        out.add(e.copyWith(coverUrl: Nullable(fixed)));
      }
    }
    return changed ? out : list;
  }

  /// The MangaDex series [e] is linked to: as its reading source, or for
  /// new chapters. The reading link comes first: covers of titles read on MangaDex come
  /// from that series.
  String? _mangaDexIdOf(Entry e) {
    try {
      final link = ref.read(readingLinksProvider)[e.id];
      if (link != null && link.sourceId == MangaDexSource.sourceId) {
        final key = link.seriesKey.trim();
        if (key.isNotEmpty) return key;
      }
    } catch (_) {}
    final id = MangaDexService.idFrom(e.sourceId)?.trim() ?? '';
    return id.isEmpty ? null : id;
  }

  /// Tells [CoverCache] which headers the covers of titles read from a
  /// website or extension need (their Referer, the extension's client), so
  /// they download — and show — after a restart too.
  void _rememberCoverSources(List<Entry> list) {
    try {
      final links = ref.read(readingLinksProvider);
      if (links.isEmpty) return;
      _linksSeen = links;
      final registry = ref.read(readerSourcesProvider);
      for (final e in list) {
        final link = links[e.id];
        final url = e.coverUrl?.trim() ?? '';
        if (link == null || url.isEmpty) continue;
        if (link.sourceId == MangaDexSource.sourceId) continue;
        CoverCache.useReaderSource(registry.forLink(link), [url]);
      }
    } catch (_) {
      // Sources not ready yet: covers still load with the default headers.
    }
  }

  /// Saves the covers of every title in the list on the phone, so they show
  /// offline. Only runs when a cover was added or changed (or [force], e.g.
  /// to retry ones that failed while offline).
  void _saveCovers(List<Entry> list, {bool force = false}) {
    final urls = <String>[];
    for (final e in list) {
      final u = e.coverUrl?.trim() ?? '';
      urls.add(u);
      if (u.isNotEmpty) CoverCache.rememberEntryCover(e.id, e.title, u);
    }
    final key = urls.join('\n');
    final linksChanged = !identical(_linksSeen, _readLinks());
    if (force || key != _coverUrls || linksChanged) _rememberCoverSources(list);
    if (!force && key == _coverUrls) return;
    _coverUrls = key;
    unawaited(CoverCache.prefetch(urls));
  }

  void _setOnline(bool v) {
    if (v) ConnectivityService.markOnline();
    if (ref.read(onlineProvider) != v) {
      ref.read(onlineProvider.notifier).state = v;
    }
  }

  Future<void> _reportNetworkError(Object err) async {
    if (!isConnectionProblem(err)) return;
    final online = await ConnectivityService.isOnline(force: true);
    if (ref.mounted) _setOnline(online);
  }

  /// Applies a column patch (e.g. from the update check) to one title.
  /// New-chapter info only: reading progress is stripped, so new chapters
  /// coming out move `latest_chapter` and never `chapter`.
  Future<void> _patch(String id, Map<String, dynamic> patch) async {
    patch = LocalStore.withoutProgress(patch);
    if (patch.isEmpty) return;
    _set([
      for (final e in _current)
        e.id == id ? LocalStore.applyPatch(e, patch) : e,
    ]);
  }

  static bool isConnectionProblem(Object e) {
    final s = e.toString();
    return e is UpdateOffline ||
        s.contains('SocketException') ||
        s.contains('ClientException') ||
        s.contains('Failed host lookup') ||
        s.contains('TimeoutException') ||
        s.contains('HandshakeException');
  }

  /// Picks up the background job's findings, then looks up covers for any
  /// titles that don't have one yet and checks for new chapters. Both run
  /// in the background after the list is shown; [manual] (pull-to-refresh)
  /// checks chapters now instead of every 5 hours.
  Future<void> refresh({bool manual = false}) async {
    if (!state.hasValue) return;
    final patches = await LocalStore.takeBackgroundPatches();
    if (patches.isNotEmpty) _set(LocalStore.applyPatches(_current, patches));
    if (!ref.read(onlineProvider)) await _probe(force: manual);
    // Covers that couldn't be saved last time (offline then).
    if (ref.read(onlineProvider)) {
      _saveCovers(_current, force: true);
      if (ref.read(downloadsProvider).waitingForConnection) {
        ref.read(downloadsProvider.notifier).resume();
      }
    }
    unawaited(fillMissingCovers());
    if (manual) {
      await checkUpdates(force: true);
    } else {
      unawaited(checkUpdates());
    }
  }

  /// Checks whether the device has working internet access (never relying on
  /// a single host like MangaDex).
  Future<void> _probe({bool force = false}) async {
    final online = await ConnectivityService.isOnline(force: force);
    if (ref.mounted && online) _setOnline(true);
  }

  // ---- new chapters ----

  bool _checking = false;

  /// Checks titles you're reading for new chapters — at most every 5 hours
  /// unless [force] is set. The background job does the same while the app
  /// is closed; whichever runs first resets the 5-hour clock.
  Future<void> checkUpdates({bool force = false}) async {
    if (_checking) return;
    final checker = UpdateChecker(source: ref.read(mangaDexProvider));
    if (!force && !await checker.isDue()) return;
    _checking = true;
    ref.read(updateCheckingProvider.notifier).state = true;
    try {
      // Progress shows as a quiet notification, not a banner in the list.
      final updates = await checker.run(
        _current,
        _patch,
        onProgress: (done, total) => Notifications.showProgress(
            Notifications.chaptersProgressId, 'Checking for new chapters',
            done: done, total: total),
      );
      _setOnline(true);
      await Notifications.showUpdates(updates);
      if (updates.isNotEmpty) {
        await ref.read(inboxProvider.notifier).reload();
      }
      // Pull-to-refresh also reloads every chapter list; the 5-hour run only
      // those with auto-download on.
      unawaited(_refreshChapterLists(all: force));
    } catch (e) {
      // Confirm true connectivity before flagging the app offline.
      await _reportNetworkError(e);
    } finally {
      _checking = false;
      ref.read(updateCheckingProvider.notifier).state = false;
      ref.invalidate(lastUpdateCheckProvider);
      await Notifications.endProgress(Notifications.chaptersProgressId);
    }
  }

  /// Titles with auto-download on or in reading/toRead lists: loads their
  /// chapter lists to update total/latest chapters on MangaDex and extension
  /// sites alike.
  Future<void> _refreshChapterLists({bool all = false}) async {
    if (!ref.mounted) return;
    final links = ref.read(readingLinksProvider);
    final autoSet = ref.read(autoDownloadProvider);
    final targetIds = [
      for (final e in _current)
        if (!e.isPrivate &&
            (all ||
                autoSet.contains(e.id) ||
                links.containsKey(e.id) ||
                e.status == EntryStatus.reading ||
                e.status == EntryStatus.toRead))
          e.id
    ];
    if (targetIds.isEmpty) return;
    final incognito = ref.read(incognitoSourceIdsProvider);
    var first = true;
    for (final id in targetIds) {
      final link = links[id];
      if (link == null || incognito.contains(link.sourceId)) continue;
      if (!_current.any((e) => e.id == id)) continue;
      if (!first) await Future<void>.delayed(const Duration(milliseconds: 250));
      first = false;
      if (!ref.mounted || !ref.read(onlineProvider)) return;
      try {
        final provider = chaptersProvider(id);
        final notifier = ref.read(provider.notifier);
        if (ref.read(provider).loading) {
          // Just opened (or already loading): its own fetch is the one
          // request; wait for it.
          await notifier.settled();
        } else {
          await notifier.refresh();
        }
      } catch (_) {}
    }
  }

  /// Links [e] to a series picked by hand. Uses its cover (the accurate one
  /// from the source) unless [keepCover] is set, and reads its newest chapter.
  Future<void> linkSource(Entry e, SourceManga m, {bool keepCover = false}) async {
    int? latest;
    if (m.sourceId == MangaDexSource.sourceId || MangaDexService.idFrom(m.sourceId) != null) {
      try {
        latest = await ref.read(mangaDexProvider).latestChapter(m.id);
      } catch (_) {}
    }
    final cached = await ChapterCache.read(m.sourceId, m.id);
    int? cachedLatest;
    if (cached != null) {
      for (final c in cached.chapters) {
        final n = c.number;
        if (n != null && (cachedLatest == null || n > cachedLatest)) {
          cachedLatest = n.floor();
        }
      }
    }
    final resolvedLatest = (latest != null && cachedLatest != null)
        ? (latest > cachedLatest ? latest : cachedLatest)
        : (latest ?? cachedLatest);

    if (!ref.mounted) return;
    // The title may have changed while MangaDex answered (a cover found from
    // the reading source, a chapter read): build on what it is now, so
    // nothing found meanwhile is overwritten.
    final cur = _current.where((x) => x.id == e.id).firstOrNull;
    if (cur == null) return; // removed meanwhile
    final cover = m.coverUrl?.trim() ?? '';
    final hasCover = (cur.coverUrl?.trim() ?? '').isNotEmpty;
    // keepCover only keeps a cover that's there and fine.
    final useCover = cover.isNotEmpty &&
        (!keepCover || !hasCover || CoverCache.isBroken(cur.coverUrl));
    final now = DateTime.now();
    await save(
      cur,
      cur.copyWith(
        sourceId: Nullable(m.sourceId),
        latestChapter: resolvedLatest == null ? const Nullable(null) : Nullable(resolvedLatest),
        latestCheckedAt: Nullable(now),
        coverUrl: useCover ? Nullable(cover) : null,
      ),
      {
        'source_id': m.sourceId,
        'latest_chapter': resolvedLatest,
        'latest_checked_at': now.toUtc().toIso8601String(),
        if (useCover) 'cover_url': cover,
      },
    );
    // The search result had no cover: ask MangaDex for this series' cover.
    if (!useCover) await fillCoverFromSource(e.id);
  }

  /// Connects an added entry [e] to an installed extension/source.
  /// If [source] and [series] are provided, links directly.
  /// Otherwise, searches installed extension sources for an exact/best title match.
  /// If no installed extension matches, falls back to linking to MangaDex.
  Future<void> connectSource(
    Entry e, {
    ReaderSource? source,
    SourceSeries? series,
  }) async {
    if (source != null) {
      final s = series ?? SourceSeries(key: source.id, title: e.title);
      ref.read(readingLinksProvider.notifier).choose(e.id, source, s);
      await linkSource(
        e,
        SourceManga(
          id: s.key,
          title: s.title,
          coverUrl: s.coverUrl ?? e.coverUrl,
          sourceIdOverride: source.id,
        ),
        keepCover: true,
      );
      return;
    }

    final registry = ref.read(readerSourcesProvider);
    final installed = registry.installed;

    for (final s in installed) {
      try {
        final found = await s.search(e.title);
        final match = found.where((x) => x.title.trim().toLowerCase() == e.title.trim().toLowerCase()).firstOrNull
            ?? found.firstOrNull;
        if (match != null) {
          ref.read(readingLinksProvider.notifier).choose(e.id, s, match);
          await linkSource(
            e,
            SourceManga(
              id: match.key,
              title: match.title,
              coverUrl: match.coverUrl,
              sourceIdOverride: s.id,
            ),
            keepCover: true,
          );
          return;
        }
      } catch (_) {}
    }

    try {
      final md = await ref.read(mangaDexProvider).findExact(e.title);
      if (md != null) {
        final mangadex = registry.mangadex;
        final s = SourceSeries(key: md.id, title: md.title, coverUrl: md.coverUrl);
        ref.read(readingLinksProvider.notifier).choose(e.id, mangadex, s);
        await linkSource(e, md, keepCover: true);
      }
    } catch (_) {}
  }

  /// Stops checking [e] (and stops the background job linking it again).
  Future<void> unlinkSource(Entry e) => save(
        e,
        e.copyWith(
          sourceId: const Nullable(noSourceFound),
          latestChapter: const Nullable(null),
        ),
        {'source_id': noSourceFound, 'latest_chapter': null},
      );

  /// Re-reads the newest chapter of one linked title right now.
  Future<void> refreshLatest(Entry e) async {
    final id = MangaDexService.idFrom(e.sourceId);
    if (id == null) return;
    final latest = await ref.read(mangaDexProvider).latestChapter(id);
    if (!ref.mounted) return;
    final cur = _current.where((x) => x.id == e.id).firstOrNull;
    if (cur == null) return;
    final now = DateTime.now();
    final newLatest = latest != null && (cur.latestChapter == null || latest > cur.latestChapter!)
        ? latest
        : cur.latestChapter;
    final patch = <String, dynamic>{
      'latest_checked_at': now.toUtc().toIso8601String(),
      if (newLatest != cur.latestChapter && newLatest != null) 'latest_chapter': newLatest,
    };
    await save(
      cur,
      cur.copyWith(
          latestChapter: newLatest == null ? const Nullable(null) : Nullable(newLatest),
          latestCheckedAt: Nullable(now)),
      patch,
    );
  }

  /// The reading source's chapter list just loaded: if it has more chapters
  /// than we knew about, update the latest chapter and notify if unread.
  Future<void> noteLatestFromReader(String entryId, int latest) async {
    final e = _current.where((x) => x.id == entryId).firstOrNull;
    if (e == null || (e.latestChapter ?? -1) >= latest) return;
    await _patch(e.id, {
      'latest_chapter': latest,
      'latest_checked_at': DateTime.now().toUtc().toIso8601String(),
    });
    if (e.status == EntryStatus.reading && !e.isPrivate && latest > e.chapter) {
      await Notifications.showUpdates([SeriesUpdate(e, latest)]);
      if (ref.mounted) {
        await ref.read(inboxProvider.notifier).reload();
      }
    }
  }

  /// A chapter list of a main-list title loaded: keeps when its chapters
  /// came out, for the next-chapter guess. No request of its own.
  Future<void> noteReleaseDates(String entryId, List<ChapterInfo> chapters) async {
    final e = _current.where((x) => x.id == entryId).firstOrNull;
    if (e == null) return;
    final merged = mergeReleaseDates(e.releaseDates,
        [for (final c in chapters) if (c.uploadedAt != null) c.uploadedAt!]);
    if (merged.length == e.releaseDates.length &&
        (merged.isEmpty || merged.last == e.releaseDates.last)) {
      return;
    }
    await _patch(e.id, {
      'release_dates': [for (final d in merged) d.millisecondsSinceEpoch],
    });
  }

  // ---- changes ----

  int _topPosition() {
    final list = _current;
    if (list.isEmpty) return 0;
    return list.map((e) => e.position).reduce((a, b) => a < b ? a : b) - 1;
  }

  Future<Entry> add({
    required String title,
    required EntryType type,
    required EntryStatus status,
    int chapter = 0,
    String? coverUrl,
    String? author,
    int? totalChapters,
    String? readOnUrl,
  }) async {
    final entry = Entry(
      id: newUuid(),
      title: title,
      type: type,
      status: status,
      chapter: chapter,
      position: _topPosition(),
      createdAt: DateTime.now(),
      coverUrl: coverUrl,
      author: author,
      totalChapters: totalChapters,
      readOnUrl: readOnUrl,
    );
    _set([entry, ..._current]);
    return entry;
  }

  /// Whether a title with this name is already in the list.
  Entry? findByTitle(String title) {
    final t = title.trim().toLowerCase();
    for (final e in _current) {
      if (e.title.trim().toLowerCase() == t) return e;
    }
    return null;
  }

  /// The list entry that is the same series as this one, however it's
  /// named or wherever it's read: see [findDuplicateEntry].
  Entry? findDuplicate(String title,
          {String? sourceId,
          String? seriesKey,
          String? url,
          Iterable<String> altTitles = const []}) =>
      findDuplicateEntry(_current, ref.read(readingLinksProvider),
          title: title,
          sourceId: sourceId,
          seriesKey: seriesKey,
          url: url,
          altTitles: altTitles);

  /// Applies [optimistic] and saves it. [patch] lists the columns that
  /// changed (used for the Stats logs and to stamp "last read").
  Future<void> save(Entry before, Entry optimistic,
      Map<String, dynamic> patch) async {
    if (patch.isEmpty) return;
    var after = optimistic;
    if (patch.containsKey('chapter')) {
      after = after.copyWith(lastReadAt: DateTime.now());
    }
    // Rereads bank the chapters read so far, so Stats keeps them when the
    // chapter count is cleared to start over (see withChapterAccounting).
    if (patch.containsKey('chapter') || patch.containsKey('reread')) {
      final counted = withChapterAccounting(before, after);
      if (!identical(counted, after)) {
        after = counted;
        patch = {
          ...patch,
          'chapters_banked': after.chaptersBanked,
          'reread_overlap': after.rereadOverlap,
        };
      }
    }
    _set([
      for (final e in _current) e.id == before.id ? after : e,
    ]);
    if (before.status != EntryStatus.finished &&
        after.status == EntryStatus.finished) {
      unawaited(HapticFeedback.mediumImpact());
    }
    await LocalStore.recordActivity(before, after, patch);
    if (patch.containsKey('chapter') || patch.containsKey('reread')) {
      _refreshStats();
    }
  }

  Future<void> bumpChapter(Entry e, int by) async {
    final raw = e.chapter + by;
    final target = by > 0 ? (raw > e.chapter ? raw : e.chapter) : raw;
    await setChapter(e, target < 0 ? 0 : target, haptic: true, maxOverride: by > 0 ? target : null);
  }

  Future<void> bumpFilteredChapter(Entry e, int by) async {
    final link = ref.read(readingLinksProvider)[e.id];
    final chapterList = ref.read(chaptersProvider(e.id));
    final info = getFilteredChaptersInfo(e, link, chapterList.chapters);
    if (info.isEmpty || info.readingOrderList.isEmpty) return;

    final order = info.readingOrderList;
    final currentIndex = info.findCurrentIndex(e.chapter);
    final baseIndex = currentIndex < 0 ? 0 : currentIndex;

    final targetIndex = (baseIndex + by).clamp(0, order.length - 1);
    final targetChapter = order[targetIndex];

    await setChapterInFilter(e, targetChapter, haptic: true);
  }

  /// Sets progress from a filtered chapter item without clamping to [Entry.knownChapters].
  Future<void> setChapterInFilter(Entry e, ChapterInfo chapter, {bool haptic = false}) async {
    final n = chapter.number;
    final next = n != null ? n.round() : e.chapter;
    await setChapter(e, next, haptic: haptic, maxOverride: next);
  }

  /// Adds a reread: the count goes up and the chapter starts over at 0.
  /// One save, so [withChapterAccounting] banks the chapters read so far
  /// and Stats keeps them (see test/stats_accounting_test.dart).
  Future<void> addReread(Entry e) async {
    final patch = <String, dynamic>{
      'reread': e.reread + 1,
      'chapter': 0,
    };
    final optimistic = e.copyWith(
      reread: e.reread + 1,
      chapter: 0,
      lastReadAt: DateTime.now(),
    );
    await save(e, optimistic, patch);
    // Continue Reading must not stay on the old chapter.
    ref.read(readingLinksProvider.notifier).syncToChapter(e.id, 0);
  }

  /// Sets the chapter you're on. Reading anything of a To Read title moves
  /// it into the library automatically; resetting progress back to 0 from
  /// a started title automatically marks a reread.
  Future<void> setChapter(Entry e, int next, {bool haptic = false, int? maxOverride}) async {
    final max = maxOverride ?? e.knownChapters;
    final effectiveMax = max == null ? next : (max > e.chapter ? max : e.chapter);
    if (next > effectiveMax) {
      next = effectiveMax;
    }
    if (next == e.chapter) return;
    if (haptic) unawaited(HapticFeedback.selectionClick());
    final patch = <String, dynamic>{'chapter': next};
    var optimistic = e.copyWith(chapter: next, lastReadAt: DateTime.now());
    if (next > e.chapter && e.status == EntryStatus.toRead) {
      patch['status'] = EntryStatus.reading.label;
      optimistic = optimistic.copyWith(status: EntryStatus.reading);
    } else if (next == 0 && e.chapter > 0) {
      final nextReread = e.reread + 1;
      patch['reread'] = nextReread;
      optimistic = optimistic.copyWith(reread: nextReread);
      if (e.status == EntryStatus.finished) {
        patch['status'] = EntryStatus.reading.label;
        optimistic = optimistic.copyWith(status: EntryStatus.reading);
      }
    }
    await save(e, optimistic, patch);
    // Going back: Continue Reading must not stay on the higher chapter.
    if (next < e.chapter) {
      ref.read(readingLinksProvider.notifier).syncToChapter(e.id, next);
    }
  }

  Future<void> _runLibraryRepair() async {
    try {
      final prefs = ref.read(sharedPrefsProvider);
      const repairedKey = 'library_repaired_ids_v2';
      final repairedIds = {...?prefs.getStringList(repairedKey)};

      // 1. Repair main entries
      final entries = [..._current];
      for (final e in entries) {
        if (repairedIds.contains(e.id)) continue;
        try {
          final link = ref.read(readingLinksProvider)[e.id];
          final oldKnown = e.knownChapters;

          int? newest;
          if (link != null) {
            final cached = isPreviewId(e.id) ? null : await ChapterCache.read(link.sourceId, link.seriesKey);
            if (cached != null && cached.chapters.isNotEmpty) {
              for (final c in cached.chapters) {
                final n = c.number;
                if (n != null && (newest == null || n > newest)) newest = n.floor();
              }
            } else if (await ConnectivityService.isOnline()) {
              try {
                final source = ref.read(readerSourcesProvider).forLink(link);
                final list = await source.chapters(link.seriesKey);
                if (list.isNotEmpty) {
                  if (!isPreviewId(e.id)) {
                    unawaited(ChapterCache.write(link.sourceId, link.seriesKey, list));
                  }
                  for (final c in list) {
                    final n = c.number;
                    if (n != null && (newest == null || n > newest)) newest = n.floor();
                  }
                }
              } catch (_) {}
              await Future<void>.delayed(const Duration(milliseconds: 300));
            }
          }

          final newLatest = newest != null && newest > (e.latestChapter ?? 0) ? newest : e.latestChapter;
          var updated = e;
          if (newLatest != e.latestChapter && newLatest != null) {
            updated = updated.copyWith(latestChapter: Nullable(newLatest));
          }

          if (link != null && link.lastChapterNumber != null) {
            if (e.reread > 0) {
              ref.read(readingLinksProvider.notifier).syncToChapter(e.id, 0);
            } else {
              final bookmarkNum = link.lastChapterNumber!;
              final targetChapter = link.lastFinished
                  ? bookmarkNum.floor()
                  : (bookmarkNum.floor() - 1).clamp(0, 999999);
              if (bookmarkNum > updated.chapter &&
                  (oldKnown == null || updated.chapter >= oldKnown) &&
                  targetChapter > updated.chapter) {
                updated = updated.copyWith(chapter: targetChapter);
              }
            }
          }

          if (updated != e) {
            final index = _current.indexWhere((x) => x.id == e.id);
            if (index >= 0) {
              final nextList = [..._current];
              nextList[index] = updated;
              _set(nextList);
            }
          }

          repairedIds.add(e.id);
          await prefs.setStringList(repairedKey, repairedIds.toList());
        } catch (_) {}
      }

      // 2. Repair Incognito entries
      try {
        final incognitoNotifier = ref.read(privateEntriesProvider.notifier);
        final incognitoEntries = ref.read(privateEntriesProvider).values.toList();
        for (final e in incognitoEntries) {
          if (repairedIds.contains(e.id)) continue;
          try {
            final link = ref.read(readingLinksProvider)[e.id];
            final oldKnown = e.knownChapters;
            int? newest;
            if (link != null) {
              final cached = await ChapterCache.read(link.sourceId, link.seriesKey);
              if (cached != null && cached.chapters.isNotEmpty) {
                for (final c in cached.chapters) {
                  final n = c.number;
                  if (n != null && (newest == null || n > newest)) newest = n.floor();
                }
              }
            }
            final newLatest = newest != null && newest > (e.latestChapter ?? 0) ? newest : e.latestChapter;
            var updated = e;
            if (newLatest != e.latestChapter && newLatest != null) {
              updated = updated.copyWith(latestChapter: Nullable(newLatest));
            }
            if (link != null && link.lastChapterNumber != null && e.reread == 0) {
              final bookmarkNum = link.lastChapterNumber!;
              final targetChapter = link.lastFinished
                  ? bookmarkNum.floor()
                  : (bookmarkNum.floor() - 1).clamp(0, 999999);
              if (bookmarkNum > updated.chapter &&
                  (oldKnown == null || updated.chapter >= oldKnown) &&
                  targetChapter > updated.chapter) {
                updated = updated.copyWith(chapter: targetChapter);
              }
            }
            if (updated != e) {
              incognitoNotifier.save(e, updated);
            }
            repairedIds.add(e.id);
            await prefs.setStringList(repairedKey, repairedIds.toList());
          } catch (_) {}
        }
      } catch (_) {}
    } catch (_) {}
  }

  bool _isEntrySourceIncognito(String entryId) {
    try {
      final link = ref.read(readingLinksProvider)[entryId];
      if (link == null) return false;
      return ref.read(incognitoSourceIdsProvider).contains(link.sourceId);
    } catch (_) {
      return false;
    }
  }

  /// Called by the reader: you finished chapter [number] of [entryId].
  /// Only ever moves progress forward. Skips main-list updates for incognito
  /// extensions.
  Future<void> markReadUpTo(String entryId, int number) async {
    if (_isEntrySourceIncognito(entryId)) return;
    final e = _current.where((x) => x.id == entryId).firstOrNull;
    if (e == null || number <= e.chapter) return;
    await setChapter(e, number, maxOverride: number);
  }

  /// Opening the reader: stamps "last read", and a To Read title you start
  /// reading moves into your library (Reading) straight away, without
  /// waiting for the first finished chapter. Skips main-list/history updates
  /// when the title's extension is marked Incognito.
  Future<void> startReading(String entryId) async {
    if (_isEntrySourceIncognito(entryId)) return;
    final e = _current.where((x) => x.id == entryId).firstOrNull;
    if (e == null) return;
    if (e.status != EntryStatus.toRead) {
      touch(entryId);
      return;
    }
    await save(
      e,
      e.copyWith(status: EntryStatus.reading, lastReadAt: DateTime.now()),
      {'status': EntryStatus.reading.label},
    );
  }

  /// Just stamps "last read" (opening the reader counts as activity).
  void touch(String entryId) {
    _set([
      for (final e in _current)
        e.id == entryId ? e.copyWith(lastReadAt: DateTime.now()) : e,
    ]);
  }

  Future<void> setStatus(Entry e, EntryStatus status) async {
    if (status == e.status) return;
    final patch = <String, dynamic>{'status': status.label};
    var optimistic = e.copyWith(status: status);
    // Finishing a title with a known length jumps progress to the end.
    final total = e.totalChapters;
    if (status == EntryStatus.finished && total != null && e.chapter < total) {
      patch['chapter'] = total;
      optimistic = optimistic.copyWith(chapter: total);
    }
    await save(e, optimistic, patch);
  }

  /// What [remove] took off the Stats day counts, kept for "Undo".
  final Map<String, EntryLog> _removedLogs = {};

  /// Deletes [e] and returns it so the caller can offer "Undo". Its chapters
  /// come off Stats too (the totals and the days they were read on).
  Future<Entry> remove(Entry e) async {
    _set(_current.where((x) => x.id != e.id).toList());
    unawaited(HapticFeedback.lightImpact());
    try {
      final log = await LocalStore.forgetEntry(e.id);
      if (log != null) _removedLogs[e.id] = log;
    } catch (_) {}
    _refreshStats();
    return e;
  }

  /// Puts a deleted entry back exactly as it was (same id, so its reading
  /// source, progress, downloads and Stats still match).
  Future<void> restore(Entry e) async {
    if (_current.any((x) => x.id == e.id)) return;
    final list = [..._current, e]
      ..sort((a, b) => a.position.compareTo(b.position));
    _set(list);
    final log = _removedLogs.remove(e.id);
    if (log != null) {
      try {
        await LocalStore.restoreEntry(e.id, log);
      } catch (_) {}
    }
    _refreshStats();
  }

  /// The Stats charts read the day counts once; have them read again.
  void _refreshStats() {
    ref.invalidate(chaptersPerDayProvider);
  }

  /// Moves [moved] to sit where [target] is, in the custom ("My order") sort.
  Future<void> reorder(String movedId, String targetId) async {
    if (movedId == targetId) return;
    final ordered = [..._current]
      ..sort((a, b) => a.position.compareTo(b.position));
    final from = ordered.indexWhere((e) => e.id == movedId);
    final to = ordered.indexWhere((e) => e.id == targetId);
    if (from < 0 || to < 0) return;
    final moved = ordered.removeAt(from);
    ordered.insert(to, moved);

    var changed = false;
    final next = <Entry>[];
    for (var i = 0; i < ordered.length; i++) {
      final e = ordered[i];
      if (e.position != i) changed = true;
      next.add(e.position == i ? e : e.copyWith(position: i));
    }
    if (!changed) return;
    unawaited(HapticFeedback.selectionClick());
    _set(next);
  }

  /// Bulk import from a pasted list or an Excel / CSV file. Uses an
  /// [ImportPlan] (see [planImport]) so the same title is never added twice:
  /// new titles are added, titles where the import has more chapters are
  /// moved forward to that chapter, everything else is left alone.
  ///
  /// Covers are looked up afterwards in the background (same as refresh).
  Future<({int added, int updated})> applyImport(ImportPlan plan) async {
    if (plan.isEmpty) return (added: 0, updated: 0);
    var top = _topPosition();
    final now = DateTime.now();

    // Keep the file's order: first row ends up at the top of "My order".
    final added = <Entry>[
      for (final p in plan.toAdd.reversed)
        Entry(
          id: newUuid(),
          title: p.title,
          type: p.type,
          status: p.status,
          chapter: p.chapter,
          reread: p.reread,
          position: top--,
          createdAt: now,
        ),
    ].reversed.toList();

    final updates = <String, Entry>{};
    for (final u in plan.toUpdate) {
      final e = u.existing;
      final p = u.incoming;
      final reread = p.reread > e.reread ? p.reread : e.reread;
      // Re-import: restore any local cover remembered from earlier.
      final rememberedCover = CoverCache.rememberedUrl(e.id);
      updates[e.id] = e.copyWith(
        chapter: p.chapter,
        status: p.status,
        reread: reread,
        lastReadAt: now,
        coverUrl: (e.coverUrl?.trim() ?? '').isEmpty && rememberedCover != null
            ? Nullable(rememberedCover)
            : null,
      );
    }

    final list = [
      ...added,
      for (final e in _current) updates[e.id] ?? e,
    ]..sort((a, b) => a.position.compareTo(b.position));
    // No Stats logs here: catching up an old list shouldn't show up as
    // hundreds of chapters "read today".
    _set(list);
    unawaited(fillMissingCovers());
    return (added: added.length, updated: updates.length);
  }

  bool _filling = false;
  bool _fillAgain = false;

  /// Whether [e] is read from a source (a reading link, or linked to a
  /// MangaDex series for new chapters).
  bool _hasSource(Entry e) =>
      ref.read(readingLinksProvider).containsKey(e.id) ||
      MangaDexService.idFrom(e.sourceId) != null;

  /// Titles whose (broken or wrong) cover was already looked up again this
  /// session, so a cover the source keeps handing out isn't fetched in a loop.
  final Set<String> _coverRetried = {};

  /// Whether [e] needs its cover looked up: see [coverNeedsLookup].
  bool _coverMissing(Entry e) {
    final u = e.coverUrl?.trim() ?? '';
    if (u.isEmpty) return true;
    if (_coverRetried.contains(e.id)) return false;
    return coverNeedsLookup(e,
        mangaDexId: _mangaDexIdOf(e), broken: CoverCache.isBroken(u));
  }

  /// Fills in [entryId]'s cover with [url] if it still needs one. Returns
  /// whether it did. Never swaps a working cover for the same broken one.
  bool _setCover(String entryId, String url) {
    final u = url.trim();
    final now = _current.where((x) => x.id == entryId).firstOrNull;
    if (u.isEmpty || now == null || !_coverMissing(now)) return false;
    if (now.coverUrl?.trim() == u) return false;
    // Replacing a broken / wrong cover: once per session is enough.
    if ((now.coverUrl?.trim() ?? '').isNotEmpty) _coverRetried.add(entryId);
    _set([
      for (final x in _current)
        x.id == entryId ? x.copyWith(coverUrl: Nullable(u)) : x,
    ]);
    return true;
  }

  /// The cover of [e] on the source it's read from, or null.
  Future<String?> _coverFromCurrentSource(Entry e) async {
    try {
      final link = ref.read(readingLinksProvider)[e.id];
      if (link != null) {
        if (AppFlavor.isPlay && link.sourceId != MangaDexSource.sourceId) {
          return null;
        }
        final source = ref.read(readerSourcesProvider).forLink(link);
        final found = await SourceCovers.find(source, link.seriesKey, e.title);
        if (found != null) return found;
      }
      final md = _mangaDexIdOf(e);
      if (md != null && link?.sourceId != MangaDexSource.sourceId) {
        final url = (await ref.read(mangaDexProvider).manga(md))?.coverUrl;
        if (url != null && url.trim().isNotEmpty) return url.trim();
      }
    } catch (err) {
      if ((err is SourceException && err.offline) || isConnectionProblem(err)) {
        unawaited(_reportNetworkError(err));
      }
    }
    return null;
  }

  /// A title just got a reading source: if it has no cover yet (or a
  /// broken one), use the one from that source right away. [known] is the
  /// cover the source already showed for it (a search or Discover result),
  /// used without asking the source again.
  Future<void> fillCoverFromSource(String entryId, {String? known}) async {
    final e = _current.where((x) => x.id == entryId).firstOrNull;
    if (e == null || !_coverMissing(e)) return;
    final k = known?.trim() ?? '';
    if (k.isNotEmpty && !CoverCache.isBroken(k) && _setCover(entryId, k)) return;
    final cover = await _coverFromCurrentSource(e);
    if (cover == null || !ref.mounted) return;
    _setCover(entryId, cover);
  }

  /// A title already in the list was picked again from search (AniList):
  /// takes that result's cover when the title has none.
  void adoptCover(String entryId, String? url) {
    if (url != null && !CoverCache.isBroken(url)) _setCover(entryId, url);
  }

  /// Titles already looked up this session that AniList had no cover for,
  /// so every refresh doesn't search for them again.
  final Set<String> _noCoverFound = {};

  /// Signature of the extension sites the last cover search used.
  String? _extSignature;

  /// Looks up covers (plus author / chapter count if missing) on AniList,
  /// then MangaDex, then the sites of installed extensions, for titles that
  /// don't have a cover yet. Runs one title at a time in the background,
  /// saves each as it's found, and stops quietly when offline. Progress
  /// shows as a quiet notification. Comics only go to the extensions
  /// (AniList barely has any).
  Future<void> fillMissingCovers() async {
    if (_filling) {
      _fillAgain = true;
      return;
    }
    _filling = true;
    final ExtensionCoverFinder ext;
    try {
      ext = AppFlavor.isPlay
          ? ExtensionCoverFinder.empty
          : await ExtensionCoverFinder.load();
    } catch (_) {
      _filling = false;
      return;
    }
    if (_extSignature != ext.signature) {
      // Extensions changed: titles not found before may be found now.
      _extSignature = ext.signature;
      _noCoverFound.clear();
    }
    bool needsCover(Entry e) =>
        _coverMissing(e) &&
        (e.type != EntryType.comic || ext.isNotEmpty || _hasSource(e)) &&
        !_noCoverFound.contains(titleKey(e.title));

    final todo = _current.where(needsCover).map((e) => e.id).toList();
    if (todo.isEmpty) {
      _filling = false;
      if (_fillAgain) {
        _fillAgain = false;
        unawaited(fillMissingCovers());
      }
      return;
    }
    final progress = ref.read(coverFillProvider.notifier);
    progress.state = (done: 0, total: todo.length);
    unawaited(Notifications.showProgress(
        Notifications.coversProgressId, 'Finding covers',
        done: 0, total: todo.length));
    final anilist = ref.read(aniListProvider);
    try {
      var busyRetries = 0;
      for (var i = 0; i < todo.length; i++) {
        // Re-read: the title may have been edited or deleted meanwhile.
        final e = _current.where((x) => x.id == todo[i]).firstOrNull;
        if (e != null && needsCover(e)) {
          SearchResult? match;
          // First the source you read it from: it's the exact series.
          var cover = await _coverFromCurrentSource(e);
          if ((cover == null || cover.isEmpty) && e.type != EntryType.comic) {
            try {
              match = await anilist.lookup(e.title);
              busyRetries = 0;
            } on AniListException catch (err) {
              if (err.rateLimited && busyRetries < 2) {
                busyRetries++;
                await Future<void>.delayed(const Duration(seconds: 30));
                i--; // try this title again
                continue;
              }
              return; // AniList keeps refusing — try again next refresh
            } catch (err) {
              await _reportNetworkError(err);
              return; // offline — try again next refresh
            }
            _setOnline(true);
            cover = match?.coverUrl;
            if (cover == null || cover.isEmpty) {
              // Not on AniList (or no cover there): try MangaDex.
              try {
                cover = (await ref.read(mangaDexProvider).findExact(e.title))
                    ?.coverUrl;
              } catch (_) {}
            }
          }
          if ((cover == null || cover.isEmpty) && ext.isNotEmpty) {
            // Last try: the sites of the extensions you installed.
            cover = await ext.find(e.title);
          }
          // Look it up again in case it changed during the request.
          final now = _current.where((x) => x.id == e.id).firstOrNull;
          final hadCover = (e.coverUrl?.trim() ?? '').isNotEmpty;
          final target = (now != null && needsCover(now)) ? now : null;
          // A broken / wrong cover is looked up once per session.
          if (hadCover) _coverRetried.add(e.id);
          if (cover == null || cover.isEmpty) {
            if (!hadCover) _noCoverFound.add(titleKey(e.title));
          } else if (target != null && target.coverUrl?.trim() != cover.trim()) {
            var after = target.copyWith(coverUrl: Nullable(cover.trim()));
            if (target.author == null && match?.author != null) {
              after = after.copyWith(author: Nullable(match!.author));
            }
            if (target.totalChapters == null && match?.totalChapters != null) {
              after =
                  after.copyWith(totalChapters: Nullable(match!.totalChapters));
            }
            _set([for (final x in _current) x.id == target.id ? after : x]);
          }
          // Stay well under AniList's rate limit.
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
        progress.state = (done: i + 1, total: todo.length);
        unawaited(Notifications.showProgress(
            Notifications.coversProgressId, 'Finding covers',
            done: i + 1, total: todo.length));
      }
    } finally {
      _filling = false;
      progress.state = null;
      unawaited(Notifications.endProgress(Notifications.coversProgressId));
      if (_fillAgain) {
        _fillAgain = false;
        unawaited(fillMissingCovers());
      }
    }
  }
}

final entriesProvider =
    AsyncNotifierProvider<EntriesNotifier, List<Entry>>(EntriesNotifier.new);

/// The entry in [entries] that is the same series as [title] / [altTitles]
/// (compared by [normalizeTitle], so case, punctuation and spacing don't
/// matter) or the series at [sourceId] + [seriesKey] / [url]. It also
/// matches the titles of the series an entry is *read from* ([links]), so
/// a title added under another name or from another extension is caught
/// when either spelling is known. Public for tests.
Entry? findDuplicateEntry(
  Iterable<Entry> entries,
  Map<String, ReadingLink> links, {
  required String title,
  String? sourceId,
  String? seriesKey,
  String? url,
  Iterable<String> altTitles = const [],
}) {
  final keys = {
    for (final t in [title, ...altTitles])
      if (normalizeTitle(t).isNotEmpty) normalizeTitle(t),
  };
  for (final e in entries) {
    if (keys.contains(normalizeTitle(e.title))) return e;
    final l = links[e.id];
    if (l == null) continue;
    if (sourceId != null &&
        seriesKey != null &&
        l.sourceId == sourceId &&
        l.seriesKey == seriesKey) {
      return e;
    }
    if (url != null && url.isNotEmpty && l.seriesUrl == url) return e;
    if (keys.contains(normalizeTitle(l.seriesTitle))) return e;
  }
  return null;
}

/// [normalizeTitle] of every title in your list and of the series they are
/// read from, for Discover's "already in your list" check. Only changes
/// when those names do (not on reading progress).
final libraryKeysProvider = Provider<Set<String>>((ref) {
  final titles = ref.watch(entriesProvider.select((s) => [
        for (final e in s.value ?? const <Entry>[]) normalizeTitle(e.title)
      ].join('\n')));
  final linked = ref.watch(readingLinksProvider.select((m) => [
        for (final e in m.entries)
          if (!e.key.startsWith(privateEntryPrefix))
            normalizeTitle(e.value.seriesTitle)
      ].join('\n')));
  return {...titles.split('\n'), ...linked.split('\n')}..remove('');
});

/// Lower-cased titles in your list, for "already added" checks in Discover
/// and search. Only changes when a title is added, removed or renamed, not
/// on every progress update, so those grids don't rebuild while you read.
final libraryTitlesProvider = Provider<Set<String>>((ref) {
  final joined = ref.watch(entriesProvider.select((s) => [
        for (final e in s.value ?? const <Entry>[]) e.title.trim().toLowerCase()
      ].join('\n')));
  return joined.isEmpty ? const {} : joined.split('\n').toSet();
});

// ---------------------------------------------------------------------------
// Library filters & sorting (one set per tab, persisted across restarts)
// ---------------------------------------------------------------------------

enum ListTab { library, toRead }

enum SortOption {
  recent('Recent activity', Icons.history_rounded),
  added('Recently added', Icons.schedule_rounded),
  oldest('Oldest first', Icons.hourglass_bottom_rounded),
  title('Title A–Z', Icons.sort_by_alpha_rounded),
  progress('Most chapters', Icons.trending_up_rounded),
  unread('Most unread', Icons.mark_chat_unread_outlined),
  custom('My order', Icons.drag_indicator_rounded);

  const SortOption(this.label, this.icon);
  final String label;
  final IconData icon;

  /// The label for the flipped order (see [ListQuery.reversed]).
  String labelFor({required bool reversed}) => !reversed
      ? label
      : switch (this) {
          recent => 'Least recent activity',
          added => 'Added first',
          oldest => 'Newest first',
          title => 'Title Z–A',
          progress => 'Fewest chapters',
          unread => 'Fewest unread',
          custom => label,
        };

  static SortOption? tryParse(String? raw) {
    if (raw == null) return null;
    for (final s in values) {
      if (s.name == raw) return s;
    }
    return null;
  }
}

@immutable
class ListQuery {
  const ListQuery({
    this.search = '',
    this.type,
    this.status,
    this.sort = SortOption.recent,
    this.reversed = false,
    this.grid = false,
  });

  /// What a tab shows before you pick anything: To Read is a queue, so the
  /// title saved longest ago comes first.
  factory ListQuery.defaultsFor(ListTab tab) => ListQuery(
        sort: tab == ListTab.toRead ? SortOption.oldest : SortOption.recent,
      );

  final String search;
  final EntryType? type;
  final EntryStatus? status; // library tab only
  final SortOption sort;

  /// The opposite of what [sort]'s label says (tap the chosen sort again):
  /// e.g. "Unread count" reversed puts the fewest unread first.
  final bool reversed;
  final bool grid;

  bool get isFiltered => search.trim().isNotEmpty || type != null || status != null;

  /// Drag-to-reorder only makes sense on the full, unfiltered custom order.
  bool get canReorder =>
      sort == SortOption.custom && !reversed && !isFiltered && !grid;

  ListQuery copyWith({
    String? search,
    Nullable<EntryType>? type,
    Nullable<EntryStatus>? status,
    SortOption? sort,
    bool? reversed,
    bool? grid,
  }) =>
      ListQuery(
        search: search ?? this.search,
        type: type != null ? type.value : this.type,
        status: status != null ? status.value : this.status,
        sort: sort ?? this.sort,
        reversed: reversed ?? this.reversed,
        grid: grid ?? this.grid,
      );

  /// Saved across restarts: filters, sort and view. Not the search text.
  Map<String, dynamic> toJson() => {
        'type': type?.label,
        'status': status?.label,
        'sort': sort.name,
        'rev': reversed,
        'grid': grid,
      };

  /// [raw] from [toJson]. v1 saves (`asc`) had a direction flag that meant
  /// different things per sort, so it's dropped: they open in each sort's
  /// natural order.
  static ListQuery fromJson(Object? raw, ListTab tab) {
    final fallback = ListQuery.defaultsFor(tab);
    if (raw is! Map) return fallback;
    return ListQuery(
      type: EntryType.tryParse(raw['type'] as String?),
      status: tab == ListTab.library
          ? EntryStatus.tryParse(raw['status'] as String?)
          : null,
      sort: SortOption.tryParse(raw['sort'] as String?) ?? fallback.sort,
      reversed: raw['rev'] == true,
      grid: raw['grid'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ListQuery &&
      other.search == search &&
      other.type == type &&
      other.status == status &&
      other.sort == sort &&
      other.reversed == reversed &&
      other.grid == grid;

  @override
  int get hashCode => Object.hash(search, type, status, sort, reversed, grid);
}

class ListQueryNotifier extends Notifier<ListQuery> {
  ListQueryNotifier(this.tab);
  final ListTab tab;

  static String keyFor(ListTab tab) => 'list_query_v2_${tab.name}';
  static String _oldKeyFor(ListTab tab) => 'list_query_v1_${tab.name}';

  @override
  ListQuery build() {
    final prefs = ref.read(sharedPrefsProvider);
    final raw = prefs.getString(keyFor(tab)) ?? prefs.getString(_oldKeyFor(tab));
    if (raw == null) return ListQuery.defaultsFor(tab);
    try {
      return ListQuery.fromJson(jsonDecode(raw), tab);
    } catch (_) {
      return ListQuery.defaultsFor(tab);
    }
  }

  void update(ListQuery Function(ListQuery current) fn) {
    final next = fn(state);
    if (next == state) return;
    state = next;
    _save(next);
  }

  void setSearch(String search) {
    if (state.search == search) return;
    // Search text is only for now: it isn't saved across restarts.
    state = state.copyWith(search: search);
  }

  /// Picks [sort] in its natural order; picking the sort that's already on
  /// flips it (oldest ⇄ newest, most ⇄ fewest unread…). "My order" has one
  /// direction only.
  void setSort(SortOption sort) {
    final flip = sort == state.sort && sort != SortOption.custom;
    update((q) => q.copyWith(sort: sort, reversed: flip ? !q.reversed : false));
  }

  void toggleGrid() => update((q) => q.copyWith(grid: !q.grid));

  void setStatus(EntryStatus? status) =>
      update((q) => q.copyWith(status: Nullable(status)));

  void setType(EntryType? type) =>
      update((q) => q.copyWith(type: Nullable(type)));

  void clearFilters() => update((q) => ListQuery(
      search: '', sort: q.sort, reversed: q.reversed, grid: q.grid));

  void _save(ListQuery q) {
    unawaited(ref
        .read(sharedPrefsProvider)
        .setString(keyFor(tab), jsonEncode(q.toJson())));
  }
}

final listQueryProvider =
    NotifierProvider.family<ListQueryNotifier, ListQuery, ListTab>(
        ListQueryNotifier.new);

/// Chapters out that you haven't read: the new-chapter count, or what's
/// left of the known total.
int unreadForSort(Entry e) {
  if (e.unreadChapters > 0) return e.unreadChapters;
  final known = e.knownChapters;
  if (known != null && known > e.chapter) return known - e.chapter;
  return 0;
}

/// Sorts [list] in place by [sort] — in the order its label says, or the
/// opposite when [reversed]. Ties keep a stable, sensible order (most
/// recent activity first, then title). Public for tests.
void sortEntries(List<Entry> list, SortOption sort, {bool reversed = false}) {
  final epoch = DateTime(0);
  int natural(Entry a, Entry b) => switch (sort) {
        SortOption.recent => b.activityAt.compareTo(a.activityAt),
        SortOption.added =>
          (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch),
        SortOption.oldest =>
          (a.createdAt ?? epoch).compareTo(b.createdAt ?? epoch),
        SortOption.title =>
          a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        SortOption.progress => b.chapter.compareTo(a.chapter),
        SortOption.unread => unreadForSort(b).compareTo(unreadForSort(a)),
        SortOption.custom => a.position.compareTo(b.position),
      };
  int tie(Entry a, Entry b) {
    final t = b.activityAt.compareTo(a.activityAt);
    return t != 0 ? t : a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  final flip = reversed && sort != SortOption.custom;
  list.sort((a, b) {
    final n = flip ? natural(b, a) : natural(a, b);
    return n != 0 ? n : tie(a, b);
  });
}

/// Entries for a tab, after search / filters / sort.
final visibleEntriesProvider =
    Provider.family<List<Entry>, ListTab>((ref, tab) {
  final all = ref.watch(entriesProvider).value ?? const <Entry>[];
  final q = ref.watch(listQueryProvider(tab));
  final needle = q.search.trim().toLowerCase();

  final list = all.where((e) {
    if (tab == ListTab.toRead) {
      if (e.status != EntryStatus.toRead) return false;
    } else {
      if (e.status == EntryStatus.toRead) return false;
      if (q.status != null && e.status != q.status) return false;
    }
    if (q.type != null && e.type != q.type) return false;
    if (needle.isEmpty) return true;
    return FuzzySearch.matchesAny(needle, [
      e.title,
      if (e.author != null) e.author!,
      e.type.label,
      e.status.label,
    ]);
  }).toList();

  sortEntries(list, q.sort, reversed: q.reversed);
  return list;
});

/// Count of library titles per status (for the filter chips).
final statusCountsProvider = Provider<Map<EntryStatus, int>>((ref) {
  final all = ref.watch(entriesProvider).value ?? const <Entry>[];
  final counts = {for (final s in EntryStatus.values) s: 0};
  for (final e in all) {
    counts[e.status] = counts[e.status]! + 1;
  }
  return counts;
});

// ---------------------------------------------------------------------------
// Stats
// ---------------------------------------------------------------------------

final chaptersPerDayProvider =
    FutureProvider<List<({DateTime day, int chapters})>>(
        (ref) => LocalStore.chaptersPerDay(days: 14));

final readingDurationProvider = FutureProvider<Duration>(
    (ref) async => Duration(seconds: await LocalStore.readReadingSeconds()));

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Turns exceptions into plain-language copy fit for UI messages and snackbars.
String friendlyError(Object e) {
  if (e is AniListException) return e.message;
  if (e is MangaDexException) return e.message;
  if (e is SourceException) return e.message;
  if (e is ExtensionRepoException) return e.message;
  if (e is UpdateException) return e.message;
  if (e is TimeoutException) {
    return 'This took too long to respond. Try again or pick another source.';
  }
  if (e is FormatException) {
    return 'Received data Panel could not read. Try again later.';
  }
  if (EntriesNotifier.isConnectionProblem(e)) {
    return "You're offline. Your library still works; this needs a connection.";
  }
  final lower = e.toString().toLowerCase();
  if (lower.contains('cloudflare') || lower.contains('403')) {
    return 'Blocked by this site (Cloudflare or access check). Try another source.';
  }
  if (lower.contains('429') || lower.contains('rate limit')) {
    return 'Too many requests right now. Wait a moment and try again.';
  }
  if (lower.contains('timed out') || lower.contains('timeout')) {
    return 'This took too long to respond. Try again.';
  }
  final cleaned = e
      .toString()
      .replaceFirst(RegExp(r'^(Exception|StateError|PlatformException):\s*'), '')
      .trim();
  if (cleaned.isEmpty || cleaned.length > 140 || cleaned.contains('\n')) {
    return 'Something went wrong. Please try again.';
  }
  return cleaned;
}
