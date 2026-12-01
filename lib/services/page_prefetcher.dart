import 'dart:async';

/// Loads every page of a chapter in the background, a few at a time, so
/// pages are ready before you reach them.
///
/// Order: the page you opened on, then every page after it, then the pages
/// before it (you're more likely to read on than go back). [focus] moves a
/// page (and the ones after it) to the front, e.g. after jumping with the
/// slider. [cancel] stops it: nothing new starts, and loads still running
/// finish quietly without being recorded.
///
/// One failing page never stops the rest; it's listed in [failed] and the
/// reader loads it again when it's shown.
///
/// [order] loads only those pages, in that order, instead: the reader uses
/// it ([edgeOrder]) to get the first pages of the next chapter and the last
/// pages of the previous one ready before you scroll into them.
///
/// [window] keeps it light instead: only the page you're on, the
/// [window] pages after it and the one before are loaded; [focus] slides
/// that window as you read. The reader uses this so a 200-page chapter
/// doesn't download (and heat the phone) far ahead of you.
class PagePrefetcher {
  PagePrefetcher({
    required this.count,
    required Future<void> Function(int index) load,
    int start = 0,
    this.concurrency = 3,
    List<int>? order,
    this.window,
    this.beforeEach,
  })  : assert(concurrency > 0),
        assert(window == null || window >= 0),
        _load = load,
        _queue = order == null
            ? (window == null
                ? prefetchOrder(count, start)
                : windowOrder(count, start, window))
            : <int>{
                for (final i in order)
                  if (i >= 0 && i < count) i,
              }.toList();

  final int count;
  final int concurrency;

  /// Awaited before each page starts loading: the reader passes the page
  /// cache's `idle`, so prefetching waits while the page on screen loads
  /// and doesn't share a slow connection with it.
  final Future<void> Function()? beforeEach;

  int _focus = 0;

  /// Pages ahead of the current one to keep loaded, or null for all.
  final int? window;

  /// The pages a [window]ed prefetch wants around [current]: it, the
  /// [window] after it, then the one before.
  static List<int> windowOrder(int count, int current, int window) {
    if (count <= 0) return [];
    final c = current.clamp(0, count - 1);
    return [
      for (var i = c; i <= c + window && i < count; i++) i,
      if (c - 1 >= 0) c - 1,
    ];
  }
  final Future<void> Function(int index) _load;

  final List<int> _queue;
  final _running = <int>{};

  /// Pages loaded.
  final done = <int>{};

  /// Pages that failed to load (each is tried once).
  final failed = <int>{};

  bool _started = false;
  bool _cancelled = false;
  int _workers = 0;
  final _finished = Completer<void>();

  bool get cancelled => _cancelled;

  /// Every page was tried (or it was cancelled).
  bool get isFinished => _finished.isCompleted;

  /// Completes when every page was tried, or soon after [cancel].
  Future<void> get whenFinished => _finished.future;

  /// The order pages are loaded in when the chapter opens on [start].
  static List<int> prefetchOrder(int count, int start) {
    if (count <= 0) return [];
    final s = start.clamp(0, count - 1);
    return [
      for (var i = s; i < count; i++) i,
      for (var i = s - 1; i >= 0; i--) i,
    ];
  }

  /// The pages to get ready at one end of a chapter: the first [limit]
  /// (scrolling down into it) or, [fromEnd], the last [limit] nearest the
  /// end first (scrolling up into it).
  static List<int> edgeOrder(int count, {bool fromEnd = false, int limit = 4}) {
    if (count <= 0 || limit <= 0) return [];
    final n = limit < count ? limit : count;
    return fromEnd
        ? [for (var i = count - 1; i >= count - n; i--) i]
        : [for (var i = 0; i < n; i++) i];
  }

  void start() {
    if (_started || _cancelled) return;
    _started = true;
    _focus = count <= 0 ? 0 : _queue.isEmpty ? 0 : _queue.first;
    if (_queue.isEmpty && window == null) {
      _finish();
      return;
    }
    _spawn();
  }

  /// Starts workers for queued pages, up to [concurrency].
  void _spawn() {
    if (!_started || _cancelled) return;
    // Counted first: each worker takes a page off the queue right away.
    final free = concurrency - _workers;
    final n = free < _queue.length ? free : _queue.length;
    for (var i = 0; i < n; i++) {
      _workers++;
      unawaited(_work());
    }
  }

  /// Every page was tried.
  bool get _allTried => done.length + failed.length >= count;

  /// Loads [index] and the pages after it next. With a [window], the
  /// window moves to [index]: pages that fell out of it are no longer
  /// waiting, the new ones are queued.
  void focus(int index) {
    if (_cancelled || index < 0 || index >= count) return;
    _focus = index;
    final w = window;
    if (w != null) {
      _queue
        ..clear()
        ..addAll([
          for (final i in windowOrder(count, index, w))
            if (!done.contains(i) && !failed.contains(i) && !_running.contains(i))
              i,
        ]);
      _spawn();
      return;
    }
    final ahead = [
      for (var i = index; i < count; i++)
        if (_queue.contains(i)) i,
    ];
    if (ahead.isEmpty) return;
    _queue.removeWhere(ahead.contains);
    _queue.insertAll(0, ahead);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _queue.clear();
    if (_workers == 0) _finish();
  }

  Future<void> _work() async {
    try {
      while (!_cancelled && _queue.isNotEmpty) {
        final i = _queue.removeAt(0);
        if (done.contains(i) || _running.contains(i)) continue;
        _running.add(i);
        try {
          if (beforeEach != null) await beforeEach!();
          // Waited while the window moved on: not wanted any more.
          final w = window;
          if (_cancelled ||
              (w != null && !windowOrder(count, _focus, w).contains(i))) {
            continue;
          }
          await _load(i);
          if (!_cancelled) done.add(i);
        } catch (_) {
          if (!_cancelled) failed.add(i);
        } finally {
          _running.remove(i);
        }
      }
    } finally {
      _workers--;
      // A windowed prefetch just waits for the window to move; it's only
      // finished once every page was tried (or it's cancelled).
      if (_workers == 0 && (window == null || _cancelled || _allTried)) {
        _finish();
      }
    }
  }

  void _finish() {
    if (!_finished.isCompleted) _finished.complete();
  }
}
