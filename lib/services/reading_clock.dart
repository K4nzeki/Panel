/// Counts active reading time: only while you're interacting with the
/// reader (scrolling, turning pages, tapping, zooming), and stopped while
/// the app is in the background or the reader is closed.
///
/// No timers: time is added up between activity marks. A gap longer than
/// [idle] (the phone left on the table) counts as [idle] at most, so a
/// reader left open doesn't keep adding time. Shown as `hrs:mins` on Stats
/// (see LocalStore.formatReadingDuration).
class ReadingClock {
  ReadingClock({
    this.idle = const Duration(minutes: 2),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Longest stretch without activity that still counts as reading.
  final Duration idle;
  final DateTime Function() _now;

  DateTime? _last;
  Duration _banked = Duration.zero;

  /// Running: there was activity since the last [pause].
  bool get running => _last != null;

  /// Time counted and not taken yet.
  Duration get pending => _banked;

  /// You did something in the reader.
  void activity() {
    final t = _now();
    if (_last != null) _banked += _gap(t);
    _last = t;
  }

  /// The reader left the screen (app in the background, reader closed).
  void pause() {
    final last = _last;
    if (last == null) return;
    _banked += _gap(_now());
    _last = null;
  }

  Duration _gap(DateTime t) {
    final g = t.difference(_last!);
    if (g.isNegative) return Duration.zero; // clock changed
    return g > idle ? idle : g;
  }

  /// The whole seconds counted so far; they're removed from the clock
  /// (the remainder stays for next time).
  int takeSeconds() {
    final s = _banked.inSeconds;
    _banked -= Duration(seconds: s);
    return s;
  }
}
