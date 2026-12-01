import '../models/entry.dart';

/// Smart Update: Incognito titles you're reading are re-checked for new
/// chapters on a schedule worked out from their release rhythm (see
/// [Entry.nextRelease]) instead of on every visit.
///
/// Active only for titles that are BOTH Reading and Incognito. Nothing else
/// is ever checked by it: the main list keeps the plain 5-hour check, and
/// the background job never sees Incognito titles.
bool isSmartUpdateActive(Entry e) =>
    e.isPrivate && e.status == EntryStatus.reading;

/// Start checking this long before the predicted date (releases run early).
const smartLead = Duration(hours: 6);

/// While the window is open (predicted date near or past): re-check this often.
const smartWindowEvery = Duration(hours: 6);

/// Before the window: only a safety re-check this often.
const smartSafetyEvery = Duration(days: 3);

/// No rhythm known yet (no dates, or just one).
const smartUnknownEvery = Duration(hours: 12);

/// Looks like a hiatus (dates known, nothing predicted).
const smartHiatusEvery = Duration(days: 3);

/// Whether [e] should be checked for new chapters now. Always false unless
/// [isSmartUpdateActive].
bool smartCheckDue(Entry e, {DateTime? now}) {
  if (!isSmartUpdateActive(e)) return false;
  final n = now ?? DateTime.now();
  final checked = e.latestCheckedAt;
  if (checked == null) return true;
  final since = n.difference(checked);
  final p = e.nextRelease(now: n);
  if (p == null) {
    return since >= (e.releaseDates.length >= 2 ? smartHiatusEvery : smartUnknownEvery);
  }
  if (n.isBefore(p.nextAt.subtract(smartLead))) return since >= smartSafetyEvery;
  return since >= smartWindowEvery;
}

/// The Incognito titles to check now, at most [max] (most overdue first).
List<Entry> smartCheckQueue(Iterable<Entry> entries,
    {DateTime? now, int max = 5}) {
  final n = now ?? DateTime.now();
  final due = [for (final e in entries) if (smartCheckDue(e, now: n)) e]
    ..sort((a, b) => (a.latestCheckedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
        .compareTo(b.latestCheckedAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
  return due.take(max).toList();
}
