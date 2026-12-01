import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/smart_update.dart';
import 'reader.dart';

DateTime? _lastRun;

/// Smart Update for the Incognito tab: re-checks the Incognito titles that
/// are Reading and due on their predicted schedule (see [smartCheckDue]),
/// a few at a time, through the same chapter loading the chapter list uses
/// (it records release dates and the newest chapter as it goes). Only
/// ever called while Incognito is open and unlocked; the background job
/// does not do this. Returns how many titles were checked.
Future<int> runSmartUpdates(Ref ref, {int max = 5, bool force = false}) async {
  final now = DateTime.now();
  final last = _lastRun;
  if (!force && last != null && now.difference(last) < const Duration(minutes: 10)) {
    return 0;
  }
  _lastRun = now;
  final queue =
      smartCheckQueue(ref.read(privateEntriesProvider).values, now: now, max: max);
  for (final e in queue) {
    if (!ref.mounted) break;
    // Re-checks the guard at the moment of the request.
    if (!isSmartUpdateActive(e)) continue;
    final notifier = ref.read(chaptersProvider(e.id).notifier);
    await notifier.refresh();
    await notifier.settled();
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  return queue.length;
}

/// What the Incognito screen calls (a [Ref] lives here, a widget only has a
/// WidgetRef).
final smartUpdateRunnerProvider = Provider<Future<int> Function({bool force})>(
    (ref) => ({bool force = false}) => runSmartUpdates(ref, force: force));

/// For tests: forget the throttle.
void resetSmartUpdateThrottle() => _lastRun = null;
