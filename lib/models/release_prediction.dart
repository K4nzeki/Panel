/// A guess at when a series' next chapter drops, from when its earlier
/// chapters came out. Pure maths, no storage or network.
class ReleasePrediction {
  const ReleasePrediction({
    required this.interval,
    required this.nextAt,
    required this.gaps,
    required this.irregular,
    required this.due,
  });

  /// Typical time between releases (the median gap).
  final Duration interval;

  /// Last release + [interval].
  final DateTime nextAt;

  /// How many gaps between releases the guess is built from.
  final int gaps;

  /// Gaps vary a lot (breaks, batch drops): treat [nextAt] as "around".
  final bool irregular;

  /// [nextAt] has passed and the chapter hasn't shown up yet.
  final bool due;

  /// Few gaps or an uneven rhythm: show it as an approximation.
  bool get approximate => irregular || gaps < 3;
}

const _day = Duration(days: 1);

/// Keeps this many release dates per series (enough for a rhythm, small
/// enough to store with every entry).
const maxReleaseDates = 24;

/// Estimates the next release from [releases] (any order, repeats fine).
///
/// - Chapters on the same day count once (batch drops are one release).
/// - Needs at least two different days; 0–1 dates give null.
/// - [ReleasePrediction.interval] is the median of the last 12 gaps, so
///   one long break doesn't drag the rhythm; it's kept between 1 and 90
///   days (slower than that: null, too little to go on).
/// - Uneven rhythm (a gap over 3× the median, or MAD above half of it) is
///   flagged [ReleasePrediction.irregular].
/// - Dates after [now] (scheduled uploads, clock skew) are ignored.
/// - Silent for over 3 intervals and over 14 days: hiatus, null.
ReleasePrediction? predictNextRelease(Iterable<DateTime> releases,
    {DateTime? now}) {
  final n = now ?? DateTime.now();
  final seen = <int>{};
  final dates = <DateTime>[];
  for (final d in (releases.where((d) => !d.isAfter(n)).toList()
    ..sort((a, b) => a.compareTo(b)))) {
    final u = d.toUtc();
    // One per day: the latest on that day wins.
    final key = DateTime.utc(u.year, u.month, u.day).millisecondsSinceEpoch;
    if (seen.add(key)) {
      dates.add(d);
    } else {
      dates[dates.length - 1] = d;
    }
  }
  if (dates.length < 2) return null;

  final recent = dates.length > 13 ? dates.sublist(dates.length - 13) : dates;
  final gapDays = <double>[
    for (var i = 1; i < recent.length; i++)
      recent[i].difference(recent[i - 1]).inMinutes / _day.inMinutes,
  ];
  final med = _median(gapDays);
  if (med > 90) return null;
  final interval = Duration(minutes: (med.clamp(1.0, 90.0) * _day.inMinutes).round());
  final mad = _median([for (final g in gapDays) (g - med).abs()]);
  final maxGap = gapDays.reduce((a, b) => a > b ? a : b);
  final irregular = gapDays.length >= 2 && (maxGap > med * 3 || mad > med * 0.5);

  final last = dates.last;
  final silent = n.difference(last);
  if (silent > interval * 3 && silent > const Duration(days: 14)) return null;

  final nextAt = last.add(interval);
  return ReleasePrediction(
    interval: interval,
    nextAt: nextAt,
    gaps: gapDays.length,
    irregular: irregular,
    due: !n.isBefore(nextAt),
  );
}

double _median(List<double> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Short text for a card: "Next chapter ~3d", "Next chapter ~tomorrow",
/// "New chapter due". [p] null gives null (nothing to show).
String? nextChapterLabel(ReleasePrediction? p, {DateTime? now}) {
  if (p == null) return null;
  final n = now ?? DateTime.now();
  if (p.due) return p.approximate ? 'New chapter may be out' : 'New chapter due';
  final left = p.nextAt.difference(n);
  final when = left.inHours < 24
      ? 'today'
      : left.inHours < 48
          ? 'tomorrow'
          : '${left.inDays}d';
  return 'Next chapter ${p.approximate ? '~' : ''}$when';
}

/// New release dates after a check: [existing] + [fromSource] (chapter
/// upload times), kept to [maxReleaseDates], oldest dropped. When the
/// source gave no dates at all but the newest chapter number went up
/// ([latest] > [previousLatest]), [now] is recorded as when it was seen.
List<DateTime> mergeReleaseDates(
  List<DateTime> existing,
  Iterable<DateTime> fromSource, {
  int? latest,
  int? previousLatest,
  DateTime? now,
}) {
  final fresh = fromSource.toList();
  if (fresh.isEmpty &&
      latest != null &&
      previousLatest != null &&
      latest > previousLatest) {
    fresh.add(now ?? DateTime.now());
  }
  final byMs = <int, DateTime>{
    for (final d in [...existing, ...fresh]) d.millisecondsSinceEpoch: d,
  };
  final all = byMs.values.toList()..sort((a, b) => a.compareTo(b));
  return all.length > maxReleaseDates
      ? all.sublist(all.length - maxReleaseDates)
      : all;
}
