import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show kDoubleTapSlop, kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/entry.dart';
import '../models/reader.dart';
import '../services/chapter_cache.dart';
import '../services/connectivity.dart';
import '../services/downloads.dart';
import '../services/local_store.dart';
import '../services/page_cache.dart';
import '../services/page_prefetcher.dart';
import '../services/reading_clock.dart';
import '../services/sources/reader_source.dart';
import '../state/downloads.dart';
import '../state/extensions.dart' show incognitoSourceIdsProvider;
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/dir_prune.dart';
import '../utils/motion.dart';
import '../utils/tap_zones.dart';
import '../widgets/common.dart';
import '../widgets/reader_zoom.dart';
import '../widgets/tap_zone_overlay.dart';
import 'chapters_screen.dart' show ChaptersScreen, pickReadingSource;

/// One page: a downloaded file, or an image on the source.
class _Page {
  const _Page.file(String this.file) : url = null;
  const _Page.net(String this.url) : file = null;
  final String? file;
  final String? url;

  /// Same for the same image (remembered sizes are kept by this).
  String get id => file ?? url!;
}

/// One chapter loaded in the reader. In the long strip several follow one
/// another (continuous scrolling); paged modes show one at a time.
class _Segment {
  _Segment(this.index, this.chapter, this.pages, {required this.fromDownload})
      : keys = List.generate(pages.length, (_) => GlobalKey()),
        endKey = GlobalKey();

  /// Position in the reader's chapter order.
  final int index;
  final ChapterInfo chapter;
  final List<_Page> pages;

  /// One per page, to find where each page is on screen.
  final List<GlobalKey> keys;

  /// The marker after the last page (the break into the next chapter, or
  /// the end of the strip). Seeing it means the chapter was read to the end.
  final GlobalKey endKey;
  final bool fromDownload;

  /// Read to the end during this session (recorded once).
  bool finished = false;

  Iterable<String> get urls => [for (final p in pages) if (p.url != null) p.url!];
}

/// What one row of the long strip shows.
enum _RowKind { head, page, divider, tail }

class _Row {
  const _Row(this.kind, [this.seg, this.page = 0, this.next]);
  final _RowKind kind;
  final _Segment? seg;
  final int page;

  /// The chapter after [seg] (dividers only).
  final _Segment? next;
}

/// Reads a chapter in the title's [ReadingMode]: one page at a time (right
/// to left or left to right) or as one long strip top to bottom. Downloaded
/// chapters open from the phone with no connection. Remembers the page
/// you're on, marks the chapter read when you reach the end, and moves on
/// through [order] (oldest first, scanlator filter applied). Tap the middle
/// to show or hide the controls; in paged modes tap the sides (or use the
/// arrow keys) to turn pages.
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({
    super.key,
    required this.entryId,
    required this.order,
    required this.index,
    this.startPage = 0,
    this.startOffset = 0,
  });

  final String entryId;
  final List<ChapterInfo> order;
  final int index;
  final int startPage;

  /// How far down [startPage] to open, 0..1 (the saved spot on resume).
  final double startOffset;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  /// Most chapters kept loaded in the long strip at once (when the extra
  /// ones can be dropped without moving the screen, see [ChapterStrip]):
  /// the chapter you're in plus one on each side at most (the strip needs
  /// that to scroll across a chapter break without a jump). Only the
  /// current chapter keeps its pages downloading ahead ([_prefetchAhead]);
  /// its neighbours get a few edge pages, and decoded images more than one
  /// chapter away are freed ([_evictDecodedAway]).
  static const _maxStripChapters = 3;

  /// [_startPage] meaning "the last page": [_load] clamps it.
  static const _lastPage = 1 << 30;

  /// A strip this long (you kept reading chapter after chapter downwards,
  /// where nothing can be dropped) starts over on the chapter you're in.
  static const _restartStripAt = 20;

  /// Pages of the next / previous chapter loaded ahead of time — only once
  /// you're near that end of the chapter ([_nearEnd]).
  static const _edgePages = 1;

  /// Pages after the one you're on kept downloaded ahead (the rest of the
  /// chapter loads as you get to it, not all at once).
  ///
  /// Kept small on purpose: on a ~200 KB/s connection a page takes seconds,
  /// and a long queue only slows the page you're reading. Prefetch also
  /// loads one page at a time and waits while the page on screen loads
  /// ([PageCache.idle]).
  static const _prefetchAhead = 2;

  late int _index = widget.index.clamp(0, widget.order.length - 1);
  late int _startPage = widget.startPage;
  late double _startOffset = widget.startOffset;
  late final ReadingLinksNotifier _links;
  late final ReadChaptersNotifier _readChapters;
  late final DownloadsNotifier _downloads;
  AppLifecycleListener? _lifecycle;

  /// The app is hidden (home button, app switcher, screen off). A chapter
  /// that fails to load while away is almost always the phone cutting the
  /// network, not the chapter: it isn't shown as an error, it just loads
  /// again on return ([_reloadOnResume]).
  bool _inBackground = false;
  bool _reloadOnResume = false;

  /// Checks for the connection coming back while a "no connection" error
  /// is on screen, then opens the chapter again by itself.
  Timer? _reconnectTimer;
  int _reconnectTry = 0;

  /// Layout in use; follows [readingModeProvider] (your pick, or the
  /// title type's default).
  late ReadingMode _mode;

  /// Paged modes: the page view's controller (a new one per chapter / mode,
  /// so it opens on the right page).
  PageController? _pager;
  final _focus = FocusNode(debugLabel: 'reader');

  // keepScrollOffset: false — otherwise a new strip reopens at the old
  // strip's scroll offset (PageStorage), often right at the end, and the
  // first scroll marked a chapter you never read as finished.
  final _scroll = ScrollController(keepScrollOffset: false);

  /// The chapter you're reading (in the long strip: the one at the reading
  /// line, 40% down the screen). [_pages] and [_keys] are its pages.
  _Segment? _active;
  List<_Page>? _pages;
  List<GlobalKey> _keys = const [];

  /// Long strip: the chapters loaded one after another.
  final _strip = ChapterStrip<_Segment>(maxChapters: _maxStripChapters);

  /// A new number = a new strip (and a fresh scroll position).
  int _stripGen = 0;
  static const _centerKey = ValueKey<String>('strip-center');

  /// Loading / failure of the chapter after the strip's last one, and the
  /// one before its first. [_nextSkip] / [_prevSkip] skip chapters that
  /// failed ("Skip this chapter").
  bool _loadingNext = false, _loadingPrev = false;
  String? _nextError, _prevError;
  int _nextSkip = 0, _prevSkip = 0;

  /// Page lists of nearby chapters, fetched ahead of time.
  final _pageLists = ChapterPagesCache();

  /// The first pages of the next chapter and the last of the previous one,
  /// loading ahead of time (by chapter position).
  final _edgePrefetch = <int, PagePrefetcher>{};

  /// Height / width of pages already seen, so a page shown again (or still
  /// loading) keeps its real height instead of a guess: nothing jumps.
  final _aspects = <String, double>{};

  /// Top of the strip on screen (from the last scroll).
  double _viewportTop = 0;
  Map<String, String> _headers = const {};

  /// Set for extension sources: they load their own images.
  ImageFetcher? _fetcher;

  /// Page images of this reading session, downloaded once and shared by the
  /// page on screen and the background prefetch. Deleted when you leave.
  final _pageCache = PageCache(dir: _pageCacheDir());
  final _http = http.Client();

  /// Loads every page of the open chapter in the background.
  PagePrefetcher? _prefetch;

  /// Decoded pages ahead of the one you're on (the rest stay encoded, so a
  /// long chapter doesn't fill memory).
  static const _decodeAhead = 3;
  String? _error;
  bool _offline = false;
  bool _fromDownload = false;
  // _page and _ui live in notifiers: the HUD bars, scrubber and pill listen
  // to them, so a page turn or HUD toggle doesn't rebuild the whole reader.
  final _pageN = ValueNotifier<int>(0);
  final _uiN = ValueNotifier<bool>(true);
  int get _page => _pageN.value;
  set _page(int v) => _pageN.value = v;

  /// How far down [_page] you are, 0..1.
  double _pageOffset = 0;
  bool get _ui => _uiN.value;
  set _ui(bool v) => _uiN.value = v;
  bool _finished = false;
  bool _settling = false;
  // Notifiers, not setState: toggling these must not rebuild the whole reader.
  final _tapGuide = ValueNotifier<bool>(false);
  final _scrub = ValueNotifier<bool>(false);
  int _gen = 0;
  Timer? _saveTimer;
  Timer? _scrubTimer;
  static const _tapGuideSeenKey = 'tap_guide_seen_v1';

  /// The zoom over the whole reader, and what it's doing.
  final _zoom = GlobalKey<ReaderZoomState>();
  bool _zoomed = false, _pinching = false;

  /// Active reading time (Stats); see [ReadingClock].
  final _clock = ReadingClock();

  /// A first tap waiting to see whether a second one makes it a double tap.
  Timer? _tapTimer;
  Offset? _tapAt;

  /// Last position written, so tiny scrolls don't trigger writes.
  int _savedPage = -1;
  double _savedOffset = -1;
  DateTime _savedAt = DateTime.fromMillisecondsSinceEpoch(0);

  ChapterInfo get _chapter => widget.order[_index];
  bool get _hasNext => _index + 1 < widget.order.length;
  bool get _hasPrev => _index > 0;

  /// Long strip with continuous scrolling on.
  bool get _continuous => !_mode.paged && ref.read(continuousScrollProvider);

  @override
  void initState() {
    super.initState();
    // Kept for dispose(), where ref can't be used any more.
    _links = ref.read(readingLinksProvider.notifier);
    _readChapters = ref.read(readChaptersProvider.notifier);
    _downloads = ref.read(downloadsProvider.notifier);
    _mode = ref.read(readingModeProvider(widget.entryId));
    // Picked in reader settings (or the library loaded the title's type).
    ref.listenManual(readingModeProvider(widget.entryId),
        (_, next) => _applyMode(next));
    // Continuous scrolling turned on or off: rebuild the strip around the
    // chapter you're in.
    ref.listenManual(continuousScrollProvider, (_, _) {
      if (mounted && !_mode.paged && _active != null) _restartStrip();
    });
    // Leaving the app (home button, app switcher, screen off, being killed):
    // write the spot right away instead of waiting for the debounce.
    try {
      _lifecycle = AppLifecycleListener(
        onInactive: _flush,
        onHide: () {
          _inBackground = true;
          _flush();
          _stopClock();
        },
        onPause: () {
          _inBackground = true;
          _flush();
        },
        onDetach: _flush,
        onShow: () => _inBackground = false,
        onResume: () {
          _inBackground = false;
          _clock.activity();
          if (!mounted) return;
          // The network needs a moment after the app comes back: forget
          // the cached "offline" answer and retry a few times.
          ConnectivityService.invalidate();
          if (_error != null || _pages == null || _reloadOnResume) {
            _reloadOnResume = false;
            _load(patient: true);
          } else {
            // Neighbouring chapters that failed while away try again.
            final retryNext = _nextError != null;
            final retryPrev = _prevError != null;
            if (retryNext || retryPrev) {
              setState(() => _nextError = _prevError = null);
            }
            if (retryNext) _appendNext(patient: true);
            if (retryPrev) _prependPrev(patient: true);
            _extendIfNeeded(patient: true);
          }
        },
      );
    } catch (_) {}
    _clock.activity();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    // After the first frame: loading saves progress, which updates providers
    // (not allowed while the widget tree is being built).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _maybeShowInitialTapGuide();
    });
  }

  void _maybeShowInitialTapGuide() {
    if (!_mode.paged && ref.read(tapZonesProvider) == TapZones.auto) return;
    try {
      final prefs = ref.read(sharedPrefsProvider);
      if (prefs.getBool(_tapGuideSeenKey) == true) return;
      _tapGuide.value = true;
    } catch (_) {}
  }

  void _dismissTapGuide() {
    if (!_tapGuide.value) return;
    _tapGuide.value = false;
    try {
      unawaited(ref.read(sharedPrefsProvider).setBool(_tapGuideSeenKey, true));
    } catch (_) {}
  }

  void _showScrubFeedback() {
    _scrub.value = true;
    _scrubTimer?.cancel();
    _scrubTimer = Timer(const Duration(milliseconds: 1100), () {
      _scrub.value = false;
    });
  }

  void _hideUi() {
    if (!_ui) return;
    _ui = false;
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _reconnectTimer?.cancel();
    _saveTimer?.cancel();
    _scrubTimer?.cancel();
    _scrub.dispose();
    _tapGuide.dispose();
    _tapTimer?.cancel();
    _stopClock();
    // Providers can't change while the tree is being torn down: save right
    // after this frame instead.
    _save(later: true);
    if (_finishedKeys.isNotEmpty) {
      final id = widget.entryId, keys = [..._finishedKeys];
      Future(() => _downloads.deleteRead(id, keys: keys));
    }
    _prefetch?.cancel();
    _cancelEdgePrefetch();
    for (final seg in _strip.all) {
      _evictDecoded(seg.pages);
    }
    if (_active != null && !_strip.all.contains(_active)) {
      _evictDecoded(_active!.pages);
    }
    _pageLists.clear();
    // Aborts page downloads still running, then drops the saved pages.
    _http.close();
    unawaited(_pageCache.dispose());
    _scroll.dispose();
    _pager?.dispose();
    _focus.dispose();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  // ---- Loading ----

  /// A folder of its own for this reading session's pages.
  static Future<Directory?> _pageCacheDir() async {
    if (kIsWeb) return null;
    try {
      final base = await getTemporaryDirectory();
      final root = Directory('${base.path}${Platform.pathSeparator}reader_pages');
      // A crash or kill skips PageCache.dispose: drop sessions left behind.
      if (await root.exists()) await pruneDir(root, maxAge: const Duration(days: 1));
      final d = Directory(
          '${root.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}');
      await d.create(recursive: true);
      return d;
    } catch (_) {
      return null; // pages are kept in memory instead
    }
  }

  /// Downloads one page image from the chapter's source.
  Future<Uint8List> _loadPageBytes(String url) async {
    final fetcher = _fetcher;
    if (fetcher != null) return (await fetcher.fetchImage(url)).bytes;
    final res = await _http
        .get(Uri.parse(url), headers: _headers)

        // A big page takes a while at ~200 KB/s; 30 s cut those off.
        .timeout(const Duration(seconds: 90));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SourceException('Page image failed (${res.statusCode}).');
    }
    return res.bodyBytes;
  }

  /// What [_PageImage] shows for [page], and what the prefetch decodes
  /// ahead of time: the same provider (and size), so a prefetched page
  /// comes straight from the image cache.
  ImageProvider _providerFor(_Page page, int cacheWidth, {int attempt = 0}) {
    final ImageProvider base = page.file != null
        ? FileImage(File(page.file!))
        : CachedPageImage(page.url!, _pageCache, _loadPageBytes,
            attempt: attempt);
    return ResizeImage.resizeIfNeeded(cacheWidth, null, base);
  }

  int _cacheWidth(BuildContext context) => _lastCacheWidth =
      (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context))
          .round();

  /// The decode width last used, to find a chapter's decoded pages again.
  int _lastCacheWidth = 0;

  /// Frees the decoded images of [pages] (a chapter you left).
  void _evictDecoded(List<_Page>? pages) {
    final w = _lastCacheWidth;
    if (pages == null || w <= 0) return;
    for (final p in pages) {
      unawaited(_providerFor(p, w).evict());
    }
  }

  /// Starts loading every page of the chapter that just opened, from
  /// [start] on, in the background. Downloaded chapters are already on the
  /// phone, so only the pages near you are decoded ([_precacheAround]).
  void _startPrefetch(List<_Page> pages, int start) {
    _prefetch?.cancel();
    _prefetch = null;
    _retainNearby();
    final urls = [for (final p in pages) if (p.url != null) p.url!];
    if (urls.isEmpty) return;
    final prefetch = PagePrefetcher(
      count: pages.length,
      start: start,
      window: _prefetchAhead,
      concurrency: 1,
      beforeEach: _pageCache.idle,
      load: (i) async {
        final url = pages[i].url;
        if (url != null) await _pageCache.get(url, _loadPageBytes);
      },
    );
    _prefetch = prefetch..start();
  }

  /// Keeps the saved page images of the chapter you're in and the ones
  /// right before and after it (loaded in the strip, or fetched ahead);
  /// drops the rest, so a long session doesn't pile up pages.
  void _retainNearby() {
    final keep = <String>[];
    for (final i in [_index - 1, _index, _index + 1]) {
      final seg = _strip.at(i);
      if (seg != null) {
        keep.addAll(seg.urls);
      } else if (i >= 0 && i < widget.order.length) {
        keep.addAll(_peekPageList(i) ?? const []);
      }
    }
    if (_active != null) keep.addAll(_active!.urls);
    _pageCache.retain(keep);
  }

  // ---- Chapters' page lists ----

  /// The reading source, or null when the title has none.
  ReaderSource? _source() {
    final link = ref.read(readingLinksProvider)[widget.entryId];
    if (link == null) return null;
    final source = ref.read(readerSourcesProvider).forLink(link);
    _headers = source.imageHeaders;
    _fetcher = source is ImageFetcher ? source as ImageFetcher : null;
    return source;
  }

  /// The page urls of chapter [i], if already fetched (no loading).
  List<String>? _peekPageList(int i) {
    final link = ref.read(readingLinksProvider)[widget.entryId];
    if (link == null) return null;
    return _pageLists.peek(link.sourceId, widget.order[i].key);
  }

  /// While a "no connection" error is showing, asks now and then whether
  /// the connection is back (5 s, 10 s, 20 s… up to a minute apart) and
  /// opens the chapter again by itself, so the error doesn't stay on
  /// screen after the network is fine again.
  void _watchConnection() {
    _reconnectTimer?.cancel();
    if (!mounted) return;
    final mainOffline = _error != null && _offline;
    final nextOffline = _nextError != null && _nextError!.startsWith('offline');
    final prevOffline = _prevError != null && _prevError!.contains('offline');
    if (!mainOffline && !nextOffline && !prevOffline) return;
    final wait = ConnectivityService.retryDelay(_reconnectTry++);
    _reconnectTimer = Timer(wait, () async {
      if (!mounted || _inBackground) return;
      final online = await ConnectivityService.isOnline(force: true);
      if (!mounted) return;
      if (online) {
        if (_error != null && _offline) {
          _load(isRetry: true);
        }
        if (_nextError != null && _nextError!.startsWith('offline')) {
          _retryEdge(next: true);
        }
        if (_prevError != null && _prevError!.contains('offline')) {
          _retryEdge(next: false);
        }
      } else {
        _watchConnection();
      }
    });
  }

  /// Chapter [i]'s pages: downloaded files, or the source's images (the
  /// page list fetched ahead of time when there is one). Throws a
  /// [SourceException] with a message fit for the screen.
  Future<_Segment> _fetchSegment(int i) async {
    final ch = widget.order[i];
    try {
      final dl = ref.read(downloadsProvider).find(widget.entryId, ch.key);
      if (dl != null && dl.files.isNotEmpty) {
        return _Segment(i, ch, [for (final p in dl.paths) _Page.file(p)],
            fromDownload: true);
      }
      final source = _source();
      if (source == null) {
        throw const SourceException('Choose a source for this title first.');
      }
      final urls = await _pageLists.get(source.id, ch.key, () => source.pages(ch));
      if (urls.isEmpty) {
        throw const SourceException('This chapter has no pages.');
      }
      return _Segment(i, ch, [for (final u in urls) _Page.net(u)],
          fromDownload: false);
    } catch (e) {
      final err = sourceError(e, 'The source');
      throw err.offline
          ? const SourceException(
              "This chapter isn't downloaded and you're offline.",
              offline: true)
          : err;
    }
  }

  Future<_Segment?> _fetchSegmentWithRetry(int i,
      {bool isRetry = false, bool patient = false, int gen = 0}) async {
    final delays = isRetry
        ? const <Duration>[]
        : patient
            ? const [
                Duration(milliseconds: 600),
                Duration(milliseconds: 1500),
                Duration(milliseconds: 3000),
              ]
            : const [Duration(milliseconds: 400)];
    for (var attempt = 0;; attempt++) {
      try {
        return await _fetchSegment(i);
      } catch (e) {
        if (!mounted || (gen != 0 && gen != _gen)) return null;
        final noSource =
            sourceError(e, 'The source').message.startsWith('Choose a source');
        if (attempt >= delays.length || noSource) rethrow;
        await Future<void>.delayed(delays[attempt]);
        if (!mounted || (gen != 0 && gen != _gen)) return null;
        if (patient) ConnectivityService.invalidate();
      }
    }
  }

  /// Opens chapter [_index] on its own: the first open, Retry, the
  /// chapter buttons, or a new strip. Continuous scrolling then loads the
  /// chapters around it as you scroll.
  ///
  /// A failed open is tried again before an error shows: once after 400 ms,
  /// or, with [patient] (the app just came back and the network is still
  /// waking up), three more times over a few seconds. [isRetry] (you
  /// tapped Try again) shows the result straight away.
  Future<void> _load({bool isRetry = false, bool patient = false}) async {
    final gen = ++_gen;
    _reconnectTimer?.cancel();
    // Leaving this chapter (or retrying it): stop loading its pages.
    _prefetch?.cancel();
    _prefetch = null;
    _cancelEdgePrefetch();
    for (final seg in _strip.all) {
      _evictDecoded(seg.pages);
    }
    _zoom.currentState?.reset(animate: false);
    final workedMomentsAgo =
        _active != null && _active!.index == _index && _pages != null;
    setState(() {
      if (!workedMomentsAgo) {
        _pages = null;
        _active = null;
      }
      _error = null;
      _finished = false;
      _settling = false;
      _page = 0;
      _pageOffset = 0;
      _resetEdges();
    });
    _Segment? loaded;
    Object? failure;
    try {
      loaded = await _fetchSegmentWithRetry(_index,
          isRetry: isRetry, patient: patient, gen: gen);
    } catch (e) {
      if (!mounted || gen != _gen) return;
      failure = e;
    }
    if (loaded == null) {
      // Failed while the app was hidden: say nothing, load again on return.
      if (_inBackground) {
        _reloadOnResume = true;
        return;
      }
      final err = sourceError(failure ?? 'unknown', 'The source');
      setState(() {
        _offline = err.offline;
        if (!workedMomentsAgo) {
          _error = err.message;
        }
      });
      _watchConnection();
      return;
    }
    final seg = loaded;
    _reconnectTry = 0;
    if (!mounted || gen != _gen) return;
    final pages = seg.pages;
    final start = _startPage.clamp(0, pages.length - 1);
    // A saved offset only applies to the page it was saved on.
    // Paged modes show whole pages, so there's no spot inside one.
    final offset = start == _startPage && !_mode.paged
        ? _startOffset.clamp(0.0, 1.0)
        : 0.0;
    if (_mode.paged) _newPager(start);
    _strip.reset(seg.index, seg);
    setState(() {
      _stripGen++;
      _active = seg;
      _pages = pages;
      _keys = seg.keys;
      _fromDownload = seg.fromDownload;
      _finished = false;
      _page = start;
      _pageOffset = offset.toDouble();
    });
    _save();
    // Starting a To Read title moves it into your library (Reading).
    unawaited(ref.read(entriesProvider.notifier).startReading(widget.entryId));
    // Every page of the chapter starts loading now, from where you opened.
    _startPrefetch(pages, start);
    _precacheAround(start);
    _warmNeighbours();
    if (_mode.paged) {
      // Opening on the last page (or a one-page chapter) is reading it.
      if (start >= pages.length - 1) _markFinished();
    } else {
      if (start > 0 || offset > 0) _jumpTo(start);
      // A short chapter may not fill the screen: carry on into the next.
      WidgetsBinding.instance.addPostFrameCallback((_) => _extendIfNeeded());
    }
  }

  void _resetEdges() {
    _loadingNext = _loadingPrev = false;
    _nextError = _prevError = null;
    _nextSkip = _prevSkip = 0;
  }

  /// Builds the strip again around the chapter and page you're on (after
  /// a mode switch, turning continuous scrolling on or off, or when it got
  /// very long).
  void _restartStrip() {
    if (_active == null) return;
    _saveTimer?.cancel();
    _save();
    _startPage = _page;
    _startOffset = _pageOffset;
    _load();
  }

  /// Gets the chapters before and after the one you're in ready: their
  /// page lists, then the pages you'd see first when scrolling into them
  /// (the next chapter's first pages, the previous one's last).
  void _warmNeighbours() {
    final gen = _gen;
    final wanted = <int>{};
    void warm(int i, {required bool fromEnd}) {
      if (i < 0 || i >= widget.order.length) return;
      wanted.add(i);
      if (_edgePrefetch.containsKey(i)) return;
      final ch = widget.order[i];
      // Downloaded: already on the phone, nothing to fetch.
      if (ref.read(downloadsProvider).find(widget.entryId, ch.key) != null) {
        return;
      }
      final source = _source();
      if (source == null) return;
      _pageLists.get(source.id, ch.key, () => source.pages(ch)).then((urls) {
        // Still next to the chapter you're in (you may have moved on).
        if (!mounted || gen != _gen || (i - _index).abs() != 1 || urls.isEmpty) {
          return;
        }
        if (_edgePrefetch.containsKey(i)) return;
        final p = PagePrefetcher(
          count: urls.length,
          concurrency: 1,
          beforeEach: _pageCache.idle,
          order: PagePrefetcher.edgeOrder(urls.length,
              fromEnd: fromEnd, limit: _edgePages),
          load: (k) => _pageCache.get(urls[k], _loadPageBytes),
        );
        _edgePrefetch[i] = p..start();
        _retainNearby();
      }, onError: (Object _) {
        // Tried again (and explained) when you actually scroll into it.
      });
    }

    // Only near that end of the chapter: no downloads for a chapter you
    // may never open.
    if (_nearEnd(forward: true)) warm(_index + 1, fromEnd: false);
    // Going back is only seamless in the long strip.
    if (!_mode.paged && _nearEnd(forward: false)) {
      warm(_index - 1, fromEnd: true);
    }
    // Chapters you moved away from don't need preloading any more.
    for (final k in _edgePrefetch.keys.toList()) {
      if (!wanted.contains(k)) _edgePrefetch.remove(k)!.cancel();
    }
  }

  /// In the last 40% of the chapter ([forward]), or its first 3 pages.
  bool _nearEnd({required bool forward}) {
    final n = _pages?.length ?? 0;
    if (n == 0) return false;
    return forward ? _page >= (n * 0.6).floor() : _page < 3;
  }

  /// Something happened in the reader: reading time keeps counting.
  void _activity() {
    _clock.activity();
    if (_clock.pending >= const Duration(minutes: 1)) _bankClock();
  }

  void _stopClock() {
    _clock.pause();
    _bankClock();
  }

  /// Adds the counted reading time to Stats (including Incognito reading).
  void _bankClock() {
    final secs = _clock.takeSeconds();
    // A preview leaves no reading time behind.
    if (secs <= 0 || isPreviewId(widget.entryId)) return;
    unawaited(LocalStore.addReadingSeconds(secs));
  }

  void _cancelEdgePrefetch() {
    for (final p in _edgePrefetch.values) {
      p.cancel();
    }
    _edgePrefetch.clear();
  }

  // ---- Continuous scrolling ----

  /// Loads the chapter after the strip's last one onto the end.
  Future<void> _appendNext({bool patient = false, bool isRetry = false}) async {
    final last = _strip.lastIndex;
    if (!_continuous || last == null || _loadingNext || _nextError != null) {
      return;
    }
    final i = last + 1 + _nextSkip;
    if (i >= widget.order.length) return;
    final gen = _gen;
    setState(() => _loadingNext = true);
    try {
      final seg = await _fetchSegmentWithRetry(i,
          patient: patient, isRetry: isRetry, gen: gen);
      if (seg == null || !mounted || gen != _gen) return;
      setState(() {
        _strip.append(i, seg);
        _loadingNext = false;
        _nextSkip = 0;
      });
      _edgePrefetch.remove(i)?.cancel(); // the strip has it now
      _precacheSegment(seg, fromEnd: false);
      _trimStrip();
    } catch (e) {
      if (!mounted || gen != _gen) return;
      if (_inBackground) {
        // Failed while away: retried on return (see onResume).
        setState(() => _loadingNext = false);
        return;
      }
      final err = sourceError(e, 'The source');
      setState(() {
        _loadingNext = false;
        // Chapter name is already on _ChapterBreak above.
        _nextError = err.offline ? 'offline\n${err.message}' : err.message;
      });
      _watchConnection();
    }
  }

  /// Loads the chapter before the strip's first one above it. The strip
  /// grows upwards from its anchor, so what's on screen doesn't move.
  Future<void> _prependPrev({bool patient = false, bool isRetry = false}) async {
    final first = _strip.firstIndex;
    if (!_continuous || first == null || _loadingPrev || _prevError != null) {
      return;
    }
    final i = first - 1 - _prevSkip;
    if (i < 0) return;
    final gen = _gen;
    setState(() => _loadingPrev = true);
    try {
      final seg = await _fetchSegmentWithRetry(i,
          patient: patient, isRetry: isRetry, gen: gen);
      if (seg == null || !mounted || gen != _gen) return;
      setState(() {
        _strip.prepend(i, seg);
        _loadingPrev = false;
        _prevSkip = 0;
      });
      _edgePrefetch.remove(i)?.cancel();
      _precacheSegment(seg, fromEnd: true);
      _trimStrip();
    } catch (e) {
      if (!mounted || gen != _gen) return;
      if (_inBackground) {
        setState(() => _loadingPrev = false);
        return;
      }
      final err = sourceError(e, 'The source');
      setState(() {
        _loadingPrev = false;
        // Prefixed name: no chapter break above the head error.
        _prevError =
            '${widget.order[i].name}\n${err.offline ? 'offline\n' : ''}${err.message}';
      });
      _watchConnection();
    }
  }

  /// "Try again" / "Skip this chapter" under a chapter that didn't load.
  void _retryEdge({required bool next, bool skip = false}) {
    setState(() {
      if (next) {
        if (skip) _nextSkip++;
        _nextError = null;
      } else {
        if (skip) _prevSkip++;
        _prevError = null;
      }
    });
    next ? _appendNext(isRetry: true) : _prependPrev(isRetry: true);
  }

  /// Decodes the pages you'd see first when scrolling into [seg].
  void _precacheSegment(_Segment seg, {required bool fromEnd}) {
    if (!mounted) return;
    final width = _cacheWidth(context);
    for (final i in PagePrefetcher.edgeOrder(seg.pages.length,
        fromEnd: fromEnd, limit: 2)) {
      unawaited(precacheImage(_providerFor(seg.pages[i], width), context,
          onError: (_, _) {}));
    }
  }

  /// Drops chapters far from the one you're in (see [ChapterStrip.trim]).
  void _trimStrip() {
    final dropped = _strip.trim(_index);
    if (dropped.isEmpty) return;
    for (final seg in dropped) {
      _evictDecoded(seg.pages);
    }
    // Something above you was dropped: a previous chapter can load again.
    if (dropped.any((s) => s.index < _index)) _prevSkip = 0;
    setState(() {});
    _retainNearby();
  }

  /// After a load or a jump: if the strip ends (or starts) on screen, load
  /// the next (or previous) chapter without waiting for a scroll.
  void _extendIfNeeded({bool patient = false}) {
    if (!mounted || !_continuous || !_scroll.hasClients) return;
    final pos = _scroll.position;
    if (!pos.hasContentDimensions) return;
    if (pos.extentAfter < pos.viewportDimension * 2.5) {
      _appendNext(patient: patient);
    }
  }

  /// The strip reached [seg] (it's at the reading line now): it becomes
  /// the chapter you're reading — its bookmark, the bar's page count, the
  /// chapter name on top, and "last read" all follow. Moving down past a
  /// chapter's end counts that chapter as read.
  void _switchTo(_Segment seg, int page, double offset) {
    final old = _active;
    if (old == null || identical(old, seg)) return;
    if (seg.index > old.index) _finishSegment(old);
    _saveTimer?.cancel();
    _evictDecodedAway(seg.index);
    setState(() {
      _active = seg;
      _index = seg.index;
      _pages = seg.pages;
      _keys = seg.keys;
      _fromDownload = seg.fromDownload;
      _finished = seg.finished;
      _page = page;
      _pageOffset = offset;
    });
    _save();
    // History: "last read" moves, as when a chapter is opened.
    unawaited(ref.read(entriesProvider.notifier).startReading(widget.entryId));
    _startPrefetch(seg.pages, page);
    _precacheAround(page);
    _warmNeighbours();
    _trimStrip();
    if (_strip.length >= _restartStripAt) {
      // Nothing above could be dropped: start a fresh strip here.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restartStrip();
      });
    }
  }

  /// Frees decoded images of strip chapters more than one away from [i].
  void _evictDecodedAway(int i) {
    for (final seg in _strip.all) {
      if ((seg.index - i).abs() > 1) _evictDecoded(seg.pages);
    }
  }

  /// Records [seg] as read to the end (once).
  void _finishSegment(_Segment seg) {
    if (seg.finished) return;
    seg.finished = true;
    if (identical(seg, _active)) {
      _markFinished();
    } else {
      _finish(seg.chapter);
    }
  }

  /// Decodes the next few pages (and the one before) so turning or
  /// scrolling to them shows them at once. Errors are ignored here: the
  /// page itself shows "Retry" if it really can't load.
  void _precacheAround(int page) {
    final pages = _pages;
    if (pages == null || !mounted) return;
    final width = _cacheWidth(context);
    for (final i in [for (var d = 1; d <= _decodeAhead; d++) page + d, page - 1]) {
      if (i < 0 || i >= pages.length) continue;
      unawaited(precacheImage(_providerFor(pages[i], width), context,
          onError: (_, _) {}));
    }
  }

  /// A fresh page view controller opening on [page]. The old one is still
  /// attached until the next frame, so it's disposed after that.
  void _newPager(int page) {
    final old = _pager;
    _pager = PageController(initialPage: page);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  /// Switches layout, staying on the page you're on.
  void _applyMode(ReadingMode mode) {
    if (!mounted || mode == _mode) return;
    _zoom.currentState?.reset(animate: false);
    final page = _page;
    final toStrip = _mode.paged && !mode.paged;
    if (mode.paged) _newPager(page);
    setState(() {
      _mode = mode;
      _pageOffset = 0;
    });
    final active = _active;
    if (_pages == null || active == null) return;
    if (mode.paged) {
      // One chapter at a time: drop the others the strip had loaded.
      for (final seg in _strip.all) {
        if (!identical(seg, active)) _evictDecoded(seg.pages);
      }
      _strip.reset(active.index, active);
      _resetEdges();
      _warmNeighbours();
    } else if (toStrip) {
      // A new strip that starts with this chapter.
      _strip.reset(active.index, active);
      _resetEdges();
      setState(() => _stripGen++);
      if (page > 0) _jumpTo(page);
      _warmNeighbours();
      WidgetsBinding.instance.addPostFrameCallback((_) => _extendIfNeeded());
    }
    _saveTimer?.cancel();
    _save();
  }

  /// Scrolls to page [p]. Pages far down aren't built yet, so this jumps
  /// close by estimate first and then lands exactly once the page exists.
  /// Page tracking pauses meanwhile, so passing pages (or the end) on the
  /// way doesn't count as reading them.
  void _jumpTo(int p, [int attempt = 0]) {
    if (_mode.paged) {
      // Page changes are tracked (and saved) by _onPageChanged.
      if (_pager?.hasClients ?? false) _pager!.jumpToPage(p);
      return;
    }
    if (attempt == 0) _settling = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pages == null || p >= _keys.length) {
        _settling = false;
        return;
      }
      if (attempt > 14) return _endJump(p);
      final ctx = _keys[p].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx);
        // Pages above may still be loading and change size: settle again.
        if (attempt < 10) {
          Future<void>.delayed(const Duration(milliseconds: 450), () {
            if (mounted) _jumpTo(p, attempt + 5);
          });
        } else {
          _scrollIntoPage(p, _pageOffset);
          _endJump(p);
        }
        return;
      }
      if (_scroll.hasClients) {
        final pos = _scroll.position;
        _scroll.jumpTo(
            _estimateOffset(p).clamp(pos.minScrollExtent, pos.maxScrollExtent));
      }
      _jumpTo(p, attempt + 1);
    });
  }

  /// Roughly where page [p] of the chapter you're in starts, in scroll
  /// pixels: measured from one of its pages that's on screen (the strip
  /// can hold several chapters, so the chapter doesn't start at 0), using
  /// the heights of pages already seen and a guess for the rest.
  double _estimateOffset(int p) {
    final width = MediaQuery.sizeOf(context).width;
    final pages = _pages ?? const <_Page>[];
    double height(int i) =>
        width * (i < pages.length ? (_aspects[pages[i].id] ?? 1.4) : 1.4);
    double between(int from, int to) {
      var sum = 0.0;
      final lo = from < to ? from : to, hi = from < to ? to : from;
      for (var i = lo; i < hi; i++) {
        sum += height(i);
      }
      return from < to ? sum : -sum;
    }

    for (var i = 0; i < _keys.length; i++) {
      final box = _keys[i].currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero).dy - _viewportTop;
      return _scroll.offset + y + between(i, p);
    }
    return _scroll.offset + between(_page, p);
  }

  /// Page [p] is at the top of the screen: scroll [fraction] of its height
  /// further, to the exact spot inside it (long webtoon strips).
  void _scrollIntoPage(int p, double fraction) {
    if (fraction <= 0 || !_scroll.hasClients) return;
    final box = _keys[p].currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final target = _scroll.offset + fraction * box.size.height;
    _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
  }

  void _endJump(int p) {
    _settling = false;
    if (_page != p) _page = p;
    _precacheAround(p);
    _scheduleSave();
  }

  // ---- Progress ----

  void _save({bool finished = false, bool later = false}) {
    final pages = _pages;
    if (pages == null) return;
    final links = _links;
    final entryId = widget.entryId;
    final chapter = _chapter;
    final page = _page;
    final offset = _pageOffset;
    final done = finished || _finished;
    _savedPage = page;
    _savedOffset = offset;
    _savedAt = DateTime.now();
    void run() => links.saveProgress(entryId, chapter,
        page: page, offset: offset, pageCount: pages.length, finished: done);
    if (later) {
      scheduleMicrotask(run);
    } else {
      run();
    }
  }

  /// Debounced save: writes 800 ms after scrolling stops, and at least
  /// every 5 s during a long, continuous scroll.
  void _scheduleSave() {
    _saveTimer?.cancel();
    if (DateTime.now().difference(_savedAt) > const Duration(seconds: 5)) {
      _save();
      return;
    }
    _saveTimer = Timer(const Duration(milliseconds: 800), _save);
  }

  /// Saves right now (leaving the app).
  void _flush() {
    if (!mounted) return;
    _saveTimer?.cancel();
    _saveTimer = null;
    _save();
  }

  /// Reached the end: remember it, and record the chapter as read (the
  /// library's chapter count moves forward). Reaching the end again, or
  /// tapping "Next" after it, records nothing more ([ReadChaptersNotifier]).
  void _markFinished() {
    if (_finished || _pages == null) return;
    _finished = true;
    _active?.finished = true;
    _save(finished: true);
    _finish(_chapter);
  }

  /// Chapters read to the end this visit. Their downloads go when the
  /// reader closes (not mid-read: earlier pages may still be on screen);
  /// favorites stay. Incognito titles too, though they keep no history.
  final _finishedKeys = <String>{};

  void _finish(ChapterInfo c) {
    _finishedKeys.add(c.key);
    _readChapters.finish(widget.entryId, c);
  }

  /// Runs [fn] now, or right after this frame if Flutter is in the middle
  /// of building / laying out (scroll notifications can arrive then, and
  /// state can't change at that point).
  void _safely(VoidCallback fn) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) fn();
      });
    } else {
      fn();
    }
  }

  /// Long strip: follows the page at the reading line (40% down the
  /// screen) — across chapter boundaries too — saves the spot, records a
  /// chapter as read when its end comes into view, and loads the next /
  /// previous chapter as you near the end / top of the strip.
  bool _onScroll(ScrollNotification n) {
    final pages = _pages, active = _active;
    if (n.depth != 0 || pages == null || active == null || _mode.paged) {
      return false;
    }
    if (_settling) return false;
    if (n is ScrollUpdateNotification && n.dragDetails != null) {
      _activity();
      _hideUi();
      _showScrubFeedback();
    }
    final vp = n.context?.findRenderObject();
    final top =
        vp is RenderBox && vp.attached ? vp.localToGlobal(Offset.zero).dy : 0.0;
    _viewportTop = top;
    final vh = n.metrics.viewportDimension;
    final threshold = top + vh * 0.4;

    // The chapter you're in and its neighbours (the only ones that can be
    // at the reading line after one scroll), top to bottom.
    final segs = _strip.all;
    final at = segs.indexWhere((x) => identical(x, active));
    var seg = active;
    var current = _page;
    var offset = _pageOffset;
    if (at >= 0) {
      outer:
      for (var k = at > 0 ? at - 1 : 0; k <= at + 1 && k < segs.length; k++) {
        final keys = segs[k].keys;
        for (var i = 0; i < keys.length; i++) {
          final box = keys[i].currentContext?.findRenderObject();
          if (box is! RenderBox || !box.attached || !box.hasSize) continue;
          final y = box.localToGlobal(Offset.zero).dy;
          if (y > threshold) break outer;
          seg = segs[k];
          current = i;
          final h = box.size.height;
          offset = h > 0 ? ((top - y) / h).clamp(0.0, 1.0).toDouble() : 0.0;
        }
      }
    }

    if (!identical(seg, active)) {
      final target = seg, page = current, off = offset;
      _safely(() => _switchTo(target, page, off));
    } else {
      // Only the end of the *last page* finishes a chapter: its end marker
      // has come up into view (not a list that happens to start scrolled
      // down, or pages still loading).
      final end = active.endKey.currentContext?.findRenderObject();
      final atEnd = current >= pages.length - 1 &&
          end is RenderBox &&
          end.attached &&
          end.localToGlobal(Offset.zero).dy < top + vh - 24;
      final moved =
          current != _savedPage || (offset - _savedOffset).abs() > 0.02;
      if (current != _page || moved || (atEnd && !_finished)) {
        _safely(() {
          _pageOffset = offset;
          if (current != _page) {
            _page = current;
            _precacheAround(current);
            _prefetch?.focus(current);
            _warmNeighbours();
          }
          if (moved) _scheduleSave();
          if (atEnd) _markFinished();
        });
      }
    }

    // Near the bottom / top of the strip: load the next / previous chapter.
    if (_continuous) {
      if (n.metrics.extentAfter < vh * 2.5) _safely(_appendNext);
      if (n.metrics.extentBefore < vh) _safely(_prependPrev);
    }
    return false;
  }

  // ---- Paged modes ----

  void _onPageChanged(int i) {
    final pages = _pages;
    if (pages == null) return;
    final p = i.clamp(0, pages.length - 1);
    _activity();
    // A new page opens at its normal size.
    _zoom.currentState?.reset(animate: false);
    if (p != _page || _pageOffset != 0) {
      if (p != _page) {
        _hideUi();
        _precacheAround(p);
        _prefetch?.focus(p);
      }
      _page = p;
      _pageOffset = 0;
      _scheduleSave();
      _warmNeighbours();
    }
    // The last page (or the end-of-chapter page after it) finishes it.
    if (i >= pages.length - 1) _markFinished();
  }

  /// Turns [dir] pages in reading order (+1 next, -1 back). The end-of-chapter
  /// page comes after the last page; a step past it opens the next chapter,
  /// and a step back from the first page opens the previous one at its end.
  void _step(int dir) {
    final pager = _pager, pages = _pages;
    if (pager == null || !pager.hasClients || pages == null) return;
    final current = pager.page?.round() ?? _page;
    final target = current + dir;
    if (target > pages.length) {
      if (_hasNext) _go(1);
      return;
    }
    if (target < 0) {
      if (_hasPrev) _go(-1, atEnd: true);
      return;
    }
    unawaited(pager.animateToPage(target,
        duration: AppMotion.dur(context), curve: AppMotion.ease));
  }

  /// +1 or -1 for a tap or arrow on the right ([right]) or left side: the
  /// next page is on the right for left-to-right, on the left for manga.
  int _sideDir({required bool right}) =>
      right == (_mode == ReadingMode.pagedLtr) ? 1 : -1;

  /// A tap: with double-tap zoom on, waits a moment
  /// ([kDoubleTapTimeout]) for a second tap close by; otherwise acts now.
  void _onTapUp(TapUpDetails d) {
    _activity();
    final pos = d.localPosition;
    if (!ref.read(doubleTapZoomProvider) || _pages == null) {
      _singleTap(pos);
      return;
    }
    final first = _tapAt;
    if (first != null && _tapTimer != null &&
        (first - pos).distance < kDoubleTapSlop) {
      _tapTimer?.cancel();
      _tapTimer = null;
      _tapAt = null;
      // Zoomed or panned: back to the normal view. Normal: zoom in there.
      _zoom.currentState?.toggleAt(pos);
      unawaited(HapticFeedback.selectionClick());
      return;
    }
    _tapTimer?.cancel();
    _tapAt = pos;
    _tapTimer = Timer(kDoubleTapTimeout, () {
      _tapTimer = null;
      _tapAt = null;
      if (mounted) _singleTap(pos);
    });
  }

  /// What a single tap at [pos] does: see [TapZones]. While zoomed in, a
  /// tap only shows / hides the controls (no accidental page turns while
  /// you look around a page).
  void _singleTap(Offset pos) {
    if (_pages == null || _zoomed) return _toggleUi();
    final action = tapActionFor(pos, MediaQuery.sizeOf(context),
        ref.read(tapZonesProvider),
        paged: _mode.paged);
    switch (action) {
      case TapAction.menu:
        _toggleUi();
      case TapAction.left:
        _turn(_mode.paged ? _sideDir(right: false) : -1);
      case TapAction.right:
        _turn(_mode.paged ? _sideDir(right: true) : 1);
      case TapAction.previous:
        _turn(-1);
      case TapAction.next:
        _turn(1);
    }
  }

  /// One page (paged) or most of a screen (long strip) in reading order.
  void _turn(int dir) {
    if (_mode.paged) return _step(dir);
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    unawaited(_scroll.animateTo(
        (pos.pixels + dir * pos.viewportDimension * 0.85)
            .clamp(pos.minScrollExtent, pos.maxScrollExtent),
        duration: AppMotion.dur(context, const Duration(milliseconds: 240)),
        curve: AppMotion.ease));
  }

  void _onZoom({required bool zoomed, required bool pinching}) {
    _activity();
    if (!mounted) return;
    setState(() {
      _zoomed = zoomed;
      _pinching = pinching;
    });
  }

  /// Keyboards (and D-pads): left / right turn pages in paged modes, up /
  /// down / page keys / space scroll the long strip.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if ((e is! KeyDownEvent && e is! KeyRepeatEvent) || _pages == null) {
      return KeyEventResult.ignored;
    }
    _activity();
    final k = e.logicalKey;
    if (_mode.paged) {
      if (k == LogicalKeyboardKey.arrowRight) {
        _step(_sideDir(right: true));
      } else if (k == LogicalKeyboardKey.arrowLeft) {
        _step(_sideDir(right: false));
      } else if (k == LogicalKeyboardKey.pageDown ||
          k == LogicalKeyboardKey.space) {
        _step(1);
      } else if (k == LogicalKeyboardKey.pageUp) {
        _step(-1);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (!_scroll.hasClients) return KeyEventResult.ignored;
    final double dir;
    if (k == LogicalKeyboardKey.arrowDown ||
        k == LogicalKeyboardKey.pageDown ||
        k == LogicalKeyboardKey.space) {
      dir = 1;
    } else if (k == LogicalKeyboardKey.arrowUp ||
        k == LogicalKeyboardKey.pageUp) {
      dir = -1;
    } else {
      return KeyEventResult.ignored;
    }
    final pos = _scroll.position;
    final step = pos.viewportDimension *
        (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp
            ? 0.3
            : 0.85);
    unawaited(_scroll.animateTo(
        (pos.pixels + dir * step).clamp(pos.minScrollExtent, pos.maxScrollExtent),
        duration: AppMotion.dur(context, AppMotion.fast),
        curve: AppMotion.ease));
    return KeyEventResult.handled;
  }

  // ---- Reader settings ----

  String? get _typeLabel => (ref.read(entriesProvider).value ?? const <Entry>[])
      .where((e) => e.id == widget.entryId)
      .firstOrNull
      ?.type
      .label;

  Future<void> _openSettings() async {
    final type = _typeLabel;
    final fallback = defaultReadingMode(type);
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: AppMotion.sheet(context),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => Consumer(builder: (sheet, ref, _) {
        final picked = ref.watch(
            readingModesProvider.select((m) => m[widget.entryId]));
        final current = picked ?? fallback;
        final modes = ref.read(readingModesProvider.notifier);
        void choose(ReadingMode? m) {
          modes.set(widget.entryId, m);
          Navigator.of(sheet).pop();
        }

        final zones = ref.watch(tapZonesProvider);
        final c = sheet.colors;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: AppSpace.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PanelSheetHeader(
                  title: 'Reader settings',
                  trailing: Text(
                    'Remembered per title',
                    style: sheet.text.labelSmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.xs,
                    AppSpace.lg,
                    AppSpace.xs,
                  ),
                  child: Text(
                    'Reading mode',
                    style: sheet.text.titleSmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                for (final m in ReadingMode.values)
                  ListTile(
                    leading: Icon(_modeIcon(m)),
                    title: Text(m.label),
                    subtitle:
                        m == fallback
                            ? Text('Default for ${type ?? 'this title'}')
                            : null,
                    selected: m == current,
                    trailing:
                        m == current ? const Icon(Icons.check_rounded) : null,
                    onTap: () => choose(m),
                  ),
                if (picked != null)
                  ListTile(
                    leading: const Icon(Icons.restart_alt_rounded),
                    title: const Text('Use default'),
                    subtitle: Text(
                      '${fallback.label} for ${type ?? 'this type'}',
                    ),
                    onTap: () => choose(null),
                  ),
                const Divider(indent: AppSpace.lg, endIndent: AppSpace.lg),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.sm,
                    AppSpace.lg,
                    AppSpace.xs,
                  ),
                  child: Text(
                    'Layout & display',
                    style: sheet.text.titleSmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                if (!current.paged)
                  SwitchListTile(
                    secondary: const Icon(Icons.low_priority_rounded),
                    title: const Text('Continuous scrolling'),
                    subtitle: const Text(
                      'Scroll straight into the next or previous chapter',
                    ),
                    value: ref.watch(continuousScrollProvider),
                    onChanged:
                        (v) =>
                            ref.read(continuousScrollProvider.notifier).set(v),
                  ),
                SwitchListTile(
                  secondary: const Icon(Icons.linear_scale_rounded),
                  title: const Text('Progress bar'),
                  subtitle: const Text(
                    'Show a thin progress line along the bottom edge',
                  ),
                  value: ref.watch(readerProgressBarProvider),
                  onChanged:
                      (v) =>
                          ref.read(readerProgressBarProvider.notifier).set(v),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.blur_on_rounded),
                  title: const Text('Frosted bars'),
                  subtitle: const Text(
                    'Blur behind top and bottom bars (turn off on slower devices)',
                  ),
                  value: ref.watch(blurChromeProvider),
                  onChanged:
                      (v) => ref.read(blurChromeProvider.notifier).set(v),
                ),
                const Divider(indent: AppSpace.lg, endIndent: AppSpace.lg),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.sm,
                    AppSpace.lg,
                    AppSpace.xs,
                  ),
                  child: Text(
                    'Taps & zoom',
                    style: sheet.text.titleSmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.touch_app_outlined),
                  title: const Text('Tap zones'),
                  subtitle: Text(switch (zones) {
                    TapZones.auto =>
                      current.paged
                          ? 'Left and right turn pages · middle shows controls'
                          : 'Taps show the controls · scroll to read on',
                    TapZones.sides =>
                      'Left back · right forward · middle controls',
                    TapZones.edges =>
                      'Left and right edges forward · middle controls',
                    TapZones.lShape =>
                      'Top and left back · bottom and right forward',
                    TapZones.topBottom =>
                      'Top back · bottom forward · middle controls',
                    TapZones.off => 'Every tap shows the controls',
                  }),
                  trailing: DropdownButton<TapZones>(
                    value: zones,
                    underline: const SizedBox.shrink(),
                    onChanged: (z) {
                      if (z != null) {
                        ref.read(tapZonesProvider.notifier).set(z);
                      }
                    },
                    items: [
                      for (final z in TapZones.values)
                        DropdownMenuItem(value: z, child: Text(z.label)),
                    ],
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.zoom_in_rounded),
                  title: const Text('Double tap to zoom'),
                  subtitle: const Text(
                    'Double tap zooms in; again resets. Pinch to zoom any time',
                  ),
                  value: ref.watch(doubleTapZoomProvider),
                  onChanged:
                      (v) => ref.read(doubleTapZoomProvider.notifier).set(v),
                ),
                ListTile(
                  leading: const Icon(Icons.grid_on_rounded),
                  title: const Text('Show tap zones guide'),
                  subtitle: const Text('Preview the 3×3 Next / Prev tap layout'),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    _tapGuide.value = true;
                  },
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  /// Opens the chapter [delta] away. [atEnd]: on its last page (coming back
  /// from the start of the next one) instead of the first.
  void _go(int delta, {bool atEnd = false}) {
    final next = _index + delta;
    if (next < 0 || next >= widget.order.length) return;
    if (delta > 0) _markFinished();
    _saveTimer?.cancel();
    _save();
    setState(() {
      _index = next;
      _startPage = atEnd ? _lastPage : 0; // clamped to the real last page
      _startOffset = 0;
    });
    _load();
  }

  void _toggleUi() {
    _ui = !_ui;
    unawaited(SystemChrome.setEnabledSystemUIMode(
        _ui ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky));
  }

  void _downloadThis() {
    final entry = (ref.read(entriesProvider).value ?? const <Entry>[])
        .where((e) => e.id == widget.entryId)
        .firstOrNull;
    final link = ref.read(readingLinksProvider)[widget.entryId];
    if (entry == null || link == null) return;
    try {
      final n =
          ref.read(downloadsProvider.notifier).enqueue(entry, link, [_chapter]);
      showSnack(context, n == 0 ? 'Already downloading' : 'Downloading this chapter');
    } catch (e) {
      showSnack(context, friendlyError(e), error: true);
    }
  }

  // ---- UI ----

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    // Watched here, not inside a builder callback (ref.watch needs build()).
    final showProgressBar = _mode.paged && ref.watch(readerProgressBarProvider);
    final tapPreset = ref.watch(tapZonesProvider);
    final blurChrome = ref.watch(blurChromeProvider);
    final link = ref.watch(readingLinksProvider)[widget.entryId];
    final incognito = widget.entryId.startsWith(privateEntryPrefix) ||
        ref.watch(incognitoSourceIdsProvider.select((s) => s.contains(link?.sourceId ?? '')));
    final downloaded = !incognito && ref.watch(downloadsProvider
        .select((s) => s.find(widget.entryId, _chapter.key) != null));
    final queued = ref.watch(downloadsProvider
        .select((s) => s.isQueued(widget.entryId, _chapter.key)));

    final Widget content;
    if (_error != null) {
      content = _ErrorView(
        message: _error!,
        offline: _offline,
        onRetry: () => _load(isRetry: true),
        onPickSource: () async {
          final entry = (ref.read(entriesProvider).value ?? const <Entry>[])
              .where((e) => e.id == widget.entryId)
              .firstOrNull;
          if (entry == null) return;
          final picked = await pickReadingSource(context, ref, entry);
          if (!picked || !context.mounted) return;
          await Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => ChaptersScreen(entryId: entry.id),
            ),
          );
        },
        onBack: () => Navigator.of(context).pop(),
      );
    } else if (pages == null) {
      content = SafeArea(
        child: LayoutBuilder(
          builder: (_, box) {
            final w = math.min(280.0, math.max(120.0, box.maxWidth - 48));
            final h = math.min(w * 1.5, math.max(160.0, box.maxHeight - 48));
            return Center(
              child: SkeletonBox(width: h / 1.5, height: h, radius: 16),
            );
          },
        ),
      );
    } else if (_mode.paged) {
      final size = MediaQuery.sizeOf(context);
      final cacheWidth = _cacheWidth(context);
      content = PageView.builder(
        // A fresh view per chapter / mode (its controller knows the page).
        key: ObjectKey(_pager),
        controller: _pager,
        // Keeps the page on each side built, so a turn shows it at once.
        allowImplicitScrolling: true,
        // Zoomed in (or pinching), one finger pans the page instead of
        // turning it.
        physics: _zoomed || _pinching
            ? const NeverScrollableScrollPhysics()
            : null,
        // Manga: the next page comes in from the left.
        reverse: _mode == ReadingMode.pagedRtl,
        itemCount: pages.length + 1,
        onPageChanged: _onPageChanged,
        itemBuilder: (context, i) {
          if (i == pages.length) {
            return Center(
                child: SingleChildScrollView(child: _footer(context)));
          }
          final page = pages[i];
          return Center(
            child: _PageImage(
              key: ValueKey(page.file ?? page.url),
              image: (attempt) =>
                  _providerFor(page, cacheWidth, attempt: attempt),
              width: size.width,
              height: size.height,
              fit: BoxFit.contain,
            ),
          );
        },
      );
    } else {
      content = _buildStrip(context);
    }

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: _onTapUp,
                // One zoom for the whole reader (pinch, pan, double tap);
                // it never takes swipes or taps away from the pages.
                child: ReaderZoom(
                  key: _zoom,
                  paged: _mode.paged,
                  scroll: _mode.paged ? null : _scroll,
                  onChanged: _onZoom,
                  child: content,
                ),
              ),
            ),
            // ---- Top bar ----
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<bool>(
                valueListenable: _uiN,
                builder: (context, shown, child) =>
                    _HudSlide(shown: shown, up: true, child: child!),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  child: FrostedBar(
                    blur: blurChrome,
                    color: Colors.black.withValues(alpha: 0.82),
                    child: SafeArea(
                      bottom: false,
                      child: Row(children: [
                        const BackButton(color: Colors.white),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_chapter.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.titleSmall
                                      ?.copyWith(color: Colors.white)),
                              Text(
                                [
                                  _chapter.scanlatorLabel,
                                  if (_fromDownload && !incognito) 'downloaded',
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.labelSmall
                                    ?.copyWith(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                        Consumer(builder: (context, ref, _) {
                          final key = _chapter.key;
                          final fav = ref.watch(favoriteChaptersProvider.select(
                              (m) => m[widget.entryId]?.contains(key) ?? false));
                          return IconButton(
                            tooltip: fav
                                ? 'Remove from favorites'
                                : 'Add to favorites',
                            onPressed: () {
                              final on = ref
                                  .read(favoriteChaptersProvider.notifier)
                                  .toggle(widget.entryId, key);
                              ScaffoldMessenger.maybeOf(context)
                                ?..hideCurrentSnackBar()
                                ..showSnackBar(SnackBar(
                                  duration: const Duration(seconds: 2),
                                  content: Text(on
                                      ? 'Added to favorite chapters'
                                      : 'Removed from favorite chapters'),
                                ));
                            },
                            icon: Icon(
                              fav
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              color: fav ? context.colors.primary : Colors.white,
                            ),
                          );
                        }),
                        if (DownloadStore.supported)
                          IconButton(
                            tooltip: downloaded
                                ? 'Downloaded'
                                : queued
                                    ? 'Downloading…'
                                    : 'Download chapter',
                            onPressed:
                                downloaded || queued ? null : _downloadThis,
                            icon: Icon(
                              downloaded
                                  ? Icons.download_done_rounded
                                  : queued
                                      ? Icons.downloading_rounded
                                      : Icons.download_outlined,
                              color: Colors.white,
                            ),
                          ),
                        IconButton(
                          tooltip: 'Reader settings',
                          onPressed: _openSettings,
                          icon: Icon(_modeIcon(_mode), color: Colors.white),
                        ),
                      ]),
                    ),
                  ),
                )),
            ),
            // ---- Reading progress line (always along the bottom edge) ----
            if (pages != null && pages.isNotEmpty && showProgressBar)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Directionality(
                    textDirection: _mode == ReadingMode.pagedRtl
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    child: ValueListenableBuilder<int>(
                      valueListenable: _pageN,
                      builder: (context, page, _) => LinearProgressIndicator(
                        value: ((page + 1) / pages.length).clamp(0.0, 1.0),
                        minHeight: 3,
                        backgroundColor: Colors.white12,
                      ),
                    ),
                  ),
                ),
              ),
            // ---- Bottom bar ----
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<bool>(
                valueListenable: _uiN,
                builder: (context, shown, child) =>
                    _HudSlide(shown: shown, up: false, child: child!),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  child: FrostedBar(
                    blur: blurChrome,
                    color: Colors.black.withValues(alpha: 0.82),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                        child: Row(children: [
                          IconButton(
                            tooltip: 'Previous chapter',
                            onPressed: _hasPrev ? () => _go(-1) : null,
                            icon: const Icon(Icons.skip_previous_rounded),
                            color: Colors.white,
                            disabledColor: Colors.white24,
                          ),
                          Expanded(
                            child: pages == null || pages.length < 2
                                ? const SizedBox(height: 48)
                                // Manga: the slider runs right to left too.
                                : Directionality(
                                    textDirection: _mode == ReadingMode.pagedRtl
                                        ? TextDirection.rtl
                                        : TextDirection.ltr,
                                    child: ValueListenableBuilder<int>(
                                      valueListenable: _pageN,
                                      builder: (context, page, _) => Row(children: [
                                    Text('${page + 1}',
                                        style: const TextStyle(color: Colors.white)
                                            .tabular),
                                    Expanded(
                                      child: Slider(
                                        value: page.toDouble(),
                                        max: (pages.length - 1).toDouble(),
                                        divisions: pages.length - 1,
                                        onChanged: (v) {
                                          _page = v.round();
                                          _showScrubFeedback();
                                        },
                                        onChangeEnd: (v) {
                                          _pageOffset = 0;
                                          // Load from here on first.
                                          _prefetch?.focus(v.round());
                                          _jumpTo(v.round());
                                          _showScrubFeedback();
                                        },
                                      ),
                                    ),
                                    Text('${pages.length}',
                                        style: const TextStyle(color: Colors.white)
                                            .tabular),
                                  ]))),
                          ),
                          IconButton(
                            tooltip: 'Next chapter',
                            onPressed: _hasNext ? () => _go(1) : null,
                            icon: const Icon(Icons.skip_next_rounded),
                            color: Colors.white,
                            disabledColor: Colors.white24,
                          ),
                        ]),
                      ),
                    ),
                  ),
                )),
            ),
            // ---- Real-time scroll / scrub feedback pill ----
            if (pages != null && pages.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _scrub,
                    builder: (context, scrubbing, child) => AnimatedOpacity(
                    opacity: scrubbing || showProgressBar ? 1.0 : 0.0,
                    duration: AppMotion.fadeDur(context),
                    curve: AppMotion.ease,
                    child: child),
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _uiN,
                      builder: (context, ui, child) => Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: EdgeInsets.only(
                              bottom: MediaQuery.paddingOf(context).bottom +
                                  (ui ? 66 : 16)),
                          child: child,
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: ShapeDecoration(
                          color: Colors.black.withValues(alpha: 0.86),
                          shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ValueListenableBuilder<int>(
                              valueListenable: _pageN,
                              builder: (context, page, _) => Text(
                                _mode.paged
                                    ? _chapter.progressLabel(page + 1, pages.length)
                                    : '${_chapter.shortLabel} · Page ${page + 1} / ${pages.length} '
                                        '(${(((page + 1) / pages.length) * 100).round()}%)',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),

                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // ---- 3x3 Tapping Guide Overlay ----
            Positioned.fill(
              child: ValueListenableBuilder<bool>(
                valueListenable: _tapGuide,
                builder: (context, shown, _) => TapZoneOverlay(
                  visible: shown,
                  onDismiss: _dismissTapGuide,
                  config: TapZoneGridConfig(
                    preset: tapPreset,
                    isRtl: _mode == ReadingMode.pagedRtl,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Long strip ----

  /// The rows of the strip, top to bottom: the head (above the first
  /// chapter), each chapter's pages, a break between chapters, and the
  /// tail after the last one.
  List<_Row> _stripRows() {
    final segs = _strip.all;
    return [
      const _Row(_RowKind.head),
      for (var k = 0; k < segs.length; k++) ...[
        for (var i = 0; i < segs[k].pages.length; i++)
          _Row(_RowKind.page, segs[k], i),
        if (k + 1 < segs.length)
          _Row(_RowKind.divider, segs[k], 0, segs[k + 1])
        else
          _Row(_RowKind.tail, segs[k]),
      ],
    ];
  }

  /// The long strip: one scroll view through every loaded chapter. Rows
  /// above the anchor chapter are in a list that grows upwards from it
  /// (the scroll view's center), so a previous chapter loading above you
  /// leaves the screen exactly where it was; later chapters grow
  /// downwards. Only rows near the screen are built.
  Widget _buildStrip(BuildContext context) {
    final rows = _stripRows();
    // Where the anchor chapter starts: everything above it grows upwards.
    var split = rows.indexWhere((r) =>
        r.kind == _RowKind.page && r.seg!.index >= _strip.anchor);
    if (split < 0) split = rows.length;
    final up = rows.sublist(0, split).reversed.toList();
    final down = rows.sublist(split);
    final size = MediaQuery.sizeOf(context);
    final cacheWidth = _cacheWidth(context);
    Widget row(_Row r) => _stripRow(context, r, size, cacheWidth);

    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: CustomScrollView(
        // A fresh scroll position for each new strip.
        key: ValueKey('strip:$_stripGen'),
        controller: _scroll,
        center: _centerKey,
        // Two fingers on the screen zoom; the list holds still meanwhile.
        physics: _pinching ? const NeverScrollableScrollPhysics() : null,
        // Builds about one screen ahead and behind, no more: pages further
        // away are disposed (their decoded images can leave memory), and
        // the next pages are already decoded by _precacheAround.
        scrollCacheExtent: const ScrollCacheExtent.viewport(1.0),
        slivers: [
          SliverList.builder(
            itemCount: up.length,
            addAutomaticKeepAlives: false,
            itemBuilder: (_, i) => row(up[i]),
          ),
          SliverList.builder(
            key: _centerKey,
            itemCount: down.length,
            addAutomaticKeepAlives: false,
            itemBuilder: (_, i) => row(down[i]),
          ),
        ],
      ),
    );
  }

  Widget _stripRow(BuildContext context, _Row r, Size size, int cacheWidth) {
    switch (r.kind) {
      case _RowKind.page:
        final seg = r.seg!;
        final page = seg.pages[r.page];
        final id = page.id;
        return KeyedSubtree(
          key: seg.keys[r.page],
          child: _PageImage(
            key: ValueKey(id),
            image: (attempt) => _providerFor(page, cacheWidth, attempt: attempt),
            width: size.width,
            aspect: _aspects[id],
            onAspect: (a) => _aspects[id] = a,
          ),
        );
      case _RowKind.divider:
        return KeyedSubtree(
          key: r.seg!.endKey,
          child: _ChapterBreak(ended: r.seg!.chapter, next: r.next!.chapter),
        );
      case _RowKind.tail:
        return KeyedSubtree(key: r.seg!.endKey, child: _stripTail(context));
      case _RowKind.head:
        return _stripHead(context);
    }
  }

  /// Above the first loaded chapter: the previous one loading (or why it
  /// didn't), or the start of the series.
  Widget _stripHead(BuildContext context) {
    final first = _strip.firstIndex ?? _index;
    final prev = first - 1 - _prevSkip;
    if (!_continuous || prev < 0) {
      // One chapter at a time: tap to go back to the previous chapter.
      final canGoBack = !_continuous && first > 0;
      return _EdgeNote(
        icon: canGoBack ? Icons.skip_previous_rounded : Icons.first_page_rounded,
        text: canGoBack
            ? 'Previous: ${widget.order[first - 1].name}'
            : first == 0
                ? 'This is the first chapter'
                : 'Start of ${widget.order[first].name}',
        onTap: canGoBack ? () => _go(-1, atEnd: true) : null,
      );
    }
    if (_prevError != null) {
      return _EdgeError(
        message: _prevError!,
        onRetry: () => _retryEdge(next: false),
        onSkip: prev > 0 ? () => _retryEdge(next: false, skip: true) : null,
      );
    }
    return _EdgeNote(
      icon: Icons.expand_less_rounded,
      text: _loadingPrev
          ? 'Loading ${widget.order[prev].name}…'
          : 'Scroll up for ${widget.order[prev].name}',
      loading: _loadingPrev,
      onTap: _loadingPrev ? null : _prependPrev,
    );
  }

  /// After the last loaded chapter: the next one loading (or why it
  /// didn't), or the end of what's out.
  Widget _stripTail(BuildContext context) {
    final last = _strip.lastIndex ?? _index;
    final next = last + 1 + _nextSkip;
    if (!_continuous) return _footer(context);
    final ended = widget.order[last];
    if (next >= widget.order.length) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 160),
        child: Column(children: [
          Text('End of ${ended.name}',
              textAlign: TextAlign.center,
              style: context.text.titleMedium?.copyWith(color: Colors.white)),
          const SizedBox(height: 8),
          Text("You're caught up — that's the latest chapter.",
              textAlign: TextAlign.center,
              style: context.text.bodyMedium?.copyWith(color: Colors.white70)),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Back to chapters'),
          ),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 160),
      child: Column(children: [
        _ChapterBreak(ended: ended, next: widget.order[next]),
        if (_nextError != null)
          _EdgeError(
            message: _nextError!,
            onRetry: () => _retryEdge(next: true),
            onSkip: next + 1 < widget.order.length
                ? () => _retryEdge(next: true, skip: true)
                : null,
          )
        else
          _EdgeNote(
            icon: Icons.expand_more_rounded,
            text: 'Loading ${widget.order[next].name}…',
            loading: true,
          ),
      ]),
    );
  }

  Widget _footer(BuildContext context) {
    final next = _hasNext ? widget.order[_index + 1] : null;
    final prev = _hasPrev ? widget.order[_index - 1] : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.xl,
        AppSpace.xxl,
        AppSpace.xl,
        160,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.all(AppSpace.xl),
          decoration: ShapeDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            shape: AppMotion.squircle(
              AppRadius.xl,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Finished ${_chapter.name}',
                textAlign: TextAlign.center,
                style: context.text.titleMedium?.copyWith(color: Colors.white),
              ),
              if (_pages != null) ...[
                const SizedBox(height: AppSpace.xs),
                Text(
                  '${_chapter.shortLabel} · ${_pages!.length} pages',
                  textAlign: TextAlign.center,
                  style: context.text.bodySmall
                      ?.copyWith(color: Colors.white70)
                      .tabular,
                ),
              ],
              const SizedBox(height: AppSpace.lg),
              if (next != null)
                FilledButton.icon(
                  onPressed: () => _go(1),
                  icon: const Icon(Icons.skip_next_rounded),
                  label: Text(
                    'Next: ${next.name} · Continue',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              else
                Text(
                  "You're caught up — that's the latest chapter.",
                  textAlign: TextAlign.center,
                  style: context.text.bodyMedium?.copyWith(
                    color: Colors.white70,
                  ),
                ),
              const SizedBox(height: AppSpace.sm),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.24),
                  ),
                ),
                onPressed: prev != null ? () => _go(-1) : null,
                icon: const Icon(Icons.skip_previous_rounded),
                label: Text(
                  prev != null ? 'Previous: ${prev.name}' : 'First chapter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Back to chapters'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData _modeIcon(ReadingMode m) => switch (m) {
      ReadingMode.pagedRtl => Icons.format_textdirection_r_to_l_rounded,
      ReadingMode.pagedLtr => Icons.format_textdirection_l_to_r_rounded,
      ReadingMode.longStrip => Icons.view_day_outlined,
    };

class _PageImage extends StatefulWidget {
  const _PageImage({
    super.key,
    required this.image,
    required this.width,
    this.height,
    this.fit = BoxFit.fitWidth,
    this.aspect,
    this.onAspect,
  });

  /// Long strip: the page's height / width when known (seen before), so
  /// it keeps its real height while it loads.
  final double? aspect;

  /// Called with the page's height / width once its image is known.
  final void Function(double aspect)? onAspect;

  /// The page's image for a given load [attempt] ("Retry" loads it again).
  final ImageProvider Function(int attempt) image;
  final double width;

  /// Paged modes: the whole page fits in [width] x [height]. Null in the
  /// long strip, where pages are as tall as their width makes them.
  final double? height;
  final BoxFit fit;

  @override
  State<_PageImage> createState() => _PageImageState();
}

class _PageImageState extends State<_PageImage> {
  int _attempt = 0;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(_PageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _listen();
  }

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }

  /// Learns the page's size from its image (the same one [Image] shows,
  /// so nothing extra is loaded).
  void _listen() {
    final cb = widget.onAspect;
    if (cb == null) return _unlisten();
    final stream =
        widget.image(_attempt).resolve(createLocalImageConfiguration(context));
    if (_stream != null && stream.key == _stream!.key) return;
    _unlisten();
    final listener = ImageStreamListener((info, _) {
      final w = info.image.width;
      if (w > 0) cb(info.image.height / w);
      info.dispose();
    }, onError: (_, _) {});
    _stream = stream..addListener(listener);
    _listener = listener;
  }

  void _unlisten() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    _stream = null;
    _listener = null;
  }

  @override
  Widget build(BuildContext context) {
    final skelW = math.min(240.0, math.max(96.0, widget.width - 48));
    final placeholder = SizedBox(
      width: widget.width,
      height: widget.height ?? widget.width * (widget.aspect ?? 1.4),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: SkeletonBox(width: skelW, height: skelW * 1.4, radius: 12),
        ),
      ),
    );
    Widget frame(BuildContext context, Widget child, int? frame, bool sync) =>
        (frame == null && !sync) ? placeholder : child;
    Widget error(BuildContext context, Object e, StackTrace? s) {
      final reason = friendlyError(e);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          setState(() => _attempt++);
          _listen();
        },
        child: SizedBox(
          width: widget.width,
          height: widget.height ?? widget.width * 0.9,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.broken_image_outlined, color: Colors.white70),
                const SizedBox(height: AppSpace.sm),
                const Text("Couldn't load this page",
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 16)),
                const SizedBox(height: 6),
                Text(
                  reason.isEmpty
                      ? 'The page could not be loaded. Please check your internet connection.'
                      : reason,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, height: 1.35),
                ),
                const SizedBox(height: AppSpace.xs),
                const Text('Tap Retry to try again.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                TextButton(
                  onPressed: () {
                    setState(() => _attempt++);
                    _listen();
                  },
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final imageWidget = Image(
      image: widget.image(_attempt),
      key: ValueKey(_attempt),
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      gaplessPlayback: true,
      frameBuilder: frame,
      errorBuilder: error,
    );

    // Zoom is the reader's (ReaderZoom over every page), not each page's:
    // no per-page gestures here to fight the page view or the strip.
    return imageWidget;
  }
}

/// The reader's top / bottom bar gliding in and out with a critically
/// damped spring that reverses smoothly mid-flight, or a gentle cross-fade
/// under reduced motion.
class _HudSlide extends StatelessWidget {
  const _HudSlide({required this.shown, required this.up, required this.child});
  final bool shown;

  /// Hides upwards (top bar) or downwards (bottom bar).
  final bool up;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduceMotion(context)) {
      return IgnorePointer(
        ignoring: !shown,
        child: AnimatedOpacity(
          opacity: shown ? 1.0 : 0.0,
          duration: AppMotion.fadeDur(context),
          curve: AppMotion.ease,
          child: child,
        ),
      );
    }
    return SpringValue(
      value: shown ? 0 : 1,
      spring: AppMotion.settleSpring,
      child: child,
      builder: (context, v, child) => IgnorePointer(
        ignoring: !shown,
        child: Opacity(
          opacity: (1.0 - v).clamp(0.0, 1.0),
          child: FractionalTranslation(
            translation: Offset(0, up ? -v : v),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Title, why it failed, and what to do next when a chapter won't open.
({String title, String reason, String action}) _chapterFailureCopy({
  required String message,
  required bool offline,
}) {
  const title = "Couldn't load this chapter";
  final lower = message.toLowerCase();

  if (offline ||
      lower.contains("couldn't reach") ||
      lower.contains('check your connection') ||
      lower.contains("you're offline")) {
    return (
      title: title,
      reason:
          'This page could not be loaded because there is no connection.',
      action:
          offline
              ? 'Download chapters while online to read them anywhere, or try again once connected.'
              : 'Check your connection and try again.',
    );
  }
  if (lower.contains('region') || lower.contains('not available in your')) {
    return (
      title: title,
      reason: 'This chapter is not available in your region on this source.',
      action: 'Try again or choose another source.',
    );
  }
  if (lower.contains("couldn't find") ||
      lower.contains('no pages') ||
      lower.contains('empty page') ||
      lower.contains('not found') ||
      lower.contains('removed') ||
      lower.contains('moved')) {
    return (
      title: title,
      reason: 'The source returned no pages. It may have moved or been removed.',
      action: 'Try again or choose another source.',
    );
  }
  if (lower.contains('403') ||
      lower.contains('cloudflare') ||
      lower.contains('refused') ||
      lower.contains('restricted') ||
      lower.contains('log in') ||
      lower.contains('upgrade your')) {
    return (
      title: title,
      reason: 'This site blocked or restricted access to the chapter.',
      action: 'Try another source for this title.',
    );
  }
  if (lower.contains("isn't installed or trusted")) {
    return (
      title: title,
      reason: message,
      action: 'Trust the extension in Extension store, or pick another source.',
    );
  }
  if (lower.contains('choose a source')) {
    return (
      title: title,
      reason: message,
      action: 'Choose a source for this title, then open the chapter again.',
    );
  }
  if (lower.contains('taking too long') || lower.contains('timed out')) {
    return (
      title: title,
      reason: 'The source took too long to respond.',
      action: 'Tap Try again, or choose another source.',
    );
  }
  return (
    title: title,
    reason: message,
    action: 'Tap Try again, or choose another source.',
  );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.offline,
    required this.onRetry,
    required this.onBack,
    this.onPickSource,
  });

  final String message;
  final bool offline;
  final VoidCallback onRetry;
  final VoidCallback onBack;
  final VoidCallback? onPickSource;

  @override
  Widget build(BuildContext context) {
    final copy = _chapterFailureCopy(message: message, offline: offline);
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: ShapeDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    shape: AppMotion.squircle(
                      AppRadius.xl,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                  ),
                  child: Icon(
                    offline
                        ? Icons.cloud_off_rounded
                        : Icons.error_outline_rounded,
                    color: Colors.white70,
                    size: 32,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                Text(
                  copy.title,
                  textAlign: TextAlign.center,
                  style: context.text.titleMedium?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  copy.reason,
                  textAlign: TextAlign.center,
                  style: context.text.bodyMedium?.copyWith(
                    color: Colors.white70,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  copy.action,
                  textAlign: TextAlign.center,
                  style: context.text.bodySmall?.copyWith(
                    color: Colors.white70,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: AppSpace.xl),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
                if (onPickSource != null) ...[
                  const SizedBox(height: AppSpace.sm),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.24),
                      ),
                    ),
                    onPressed: onPickSource,
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('Choose another source'),
                  ),
                ],
                const SizedBox(height: AppSpace.sm),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                  onPressed: onBack,
                  child: const Text('Back'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Between two chapters in the long strip: where one ends and the next
/// begins, so crossing over is clear without stopping you.
class _ChapterBreak extends StatelessWidget {
  const _ChapterBreak({required this.ended, required this.next});
  final ChapterInfo ended;
  final ChapterInfo next;

  @override
  Widget build(BuildContext context) {
    final muted = context.text.labelMedium?.copyWith(color: Colors.white70);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(
        children: [
          Text('End of ${ended.name}', textAlign: TextAlign.center, style: muted),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(child: Divider(color: Colors.white24)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Icon(
                  Icons.keyboard_double_arrow_down_rounded,
                  size: 18,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
              ),
              const Expanded(child: Divider(color: Colors.white24)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            next.name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.titleSmall?.copyWith(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

/// A quiet line at the top or bottom of the strip.
class _EdgeNote extends StatelessWidget {
  const _EdgeNote({
    required this.icon,
    required this.text,
    this.loading = false,
    this.onTap,
  });

  final IconData icon;
  final String text;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              )
            else
              Icon(icon, size: 20, color: Colors.white70),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: context.text.labelLarge?.copyWith(color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A neighbouring chapter that didn't load, in the strip: why, "Try
/// again", and "Skip this chapter" when there's another one beyond it.
class _EdgeError extends StatelessWidget {
  const _EdgeError({required this.message, required this.onRetry, this.onSkip});
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    // message: optional "Name\n" then optional "offline\n" then cause.
    var rest = message;
    String? chapterName;
    if (rest.contains('\n') && !rest.startsWith('offline\n')) {
      final i = rest.indexOf('\n');
      chapterName = rest.substring(0, i);
      rest = rest.substring(i + 1);
    }
    final offline = rest.startsWith('offline\n');
    if (offline) rest = rest.substring('offline\n'.length);
    final copy = _chapterFailureCopy(message: rest, offline: offline);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: Column(
        children: [
          Icon(
            offline ? Icons.cloud_off_rounded : Icons.error_outline_rounded,
            color: Colors.white70,
          ),
          if (chapterName != null) ...[
            const SizedBox(height: 8),
            Text(
              chapterName,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelMedium?.copyWith(color: Colors.white70),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            copy.title,
            textAlign: TextAlign.center,
            style: context.text.titleSmall?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(
            copy.reason,
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(
              color: Colors.white70,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            onSkip != null ? '${copy.action} Or skip this chapter.' : copy.action,
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(
              color: Colors.white70,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton(onPressed: onRetry, child: const Text('Try again')),
              if (onSkip != null)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                  ),
                  onPressed: onSkip,
                  child: const Text('Skip this chapter'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
