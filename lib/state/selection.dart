import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../models/entry.dart';
import 'downloads.dart';
import 'providers.dart';
import 'reader.dart';

/// Series ticked in a list (multi-select), per list: a [ListTab] name for the
/// main lists, [incognitoScope] for Incognito's. Empty = not selecting.
/// Memory only. Lists never share a selection, so Incognito stays apart.
final selectedSeriesProvider =
    StateProvider.autoDispose.family<Set<String>, String>((ref, scope) => {});

const incognitoScope = 'incognito';

/// Drops ticked ids that are no longer in [allIds] (deleted elsewhere), so a
/// list can't be stuck in selection mode with nothing to show.
void pruneSelection(WidgetRef ref, String scope, Set<String> allIds) {
  final sel = ref.read(selectedSeriesProvider(scope));
  final keep = sel.intersection(allIds);
  if (keep.length == sel.length) return;
  scheduleMicrotask(
      () => ref.read(selectedSeriesProvider(scope).notifier).state = keep);
}

// ---- Bulk actions. [incognito] picks which list they act on. ----

/// Removes [entries] from the list. Main: Stats come off too (see
/// [EntriesNotifier.remove]); Incognito: only the private list changes.
Future<void> removeSeries(WidgetRef ref, List<Entry> entries,
    {required bool incognito}) async {
  if (incognito) {
    final n = ref.read(privateEntriesProvider.notifier);
    for (final e in entries) {
      n.remove(e.id);
    }
    return;
  }
  final n = ref.read(entriesProvider.notifier);
  for (final e in entries) {
    await n.remove(e);
  }
}

/// Undo for [removeSeries].
Future<void> restoreSeries(WidgetRef ref, List<Entry> entries,
    {required bool incognito}) async {
  if (incognito) {
    final n = ref.read(privateEntriesProvider.notifier);
    for (final e in entries) {
      n.restore(e);
    }
    return;
  }
  final n = ref.read(entriesProvider.notifier);
  for (final e in entries) {
    await n.restore(e);
  }
}

Future<void> setSeriesStatus(
    WidgetRef ref, List<Entry> entries, EntryStatus status,
    {required bool incognito}) async {
  if (incognito) {
    final n = ref.read(privateEntriesProvider.notifier);
    for (final e in entries) {
      await n.save(e, e.copyWith(status: status));
    }
    return;
  }
  final n = ref.read(entriesProvider.notifier);
  for (final e in entries) {
    await n.setStatus(e, status);
  }
}

/// How many downloaded chapters [entries] hold, and how many of those are
/// favorites (which [deleteSeriesDownloads] keeps).
({int total, int favorites}) downloadCounts(WidgetRef ref, List<Entry> entries) {
  final dl = ref.read(downloadsProvider);
  final favs = ref.read(favoriteChaptersProvider);
  var total = 0, fav = 0;
  for (final e in entries) {
    for (final d in dl.forEntry(e.id)) {
      total++;
      if (favs[e.id]?.contains(d.chapter.key) ?? false) fav++;
    }
  }
  return (total: total, favorites: fav);
}

/// Deletes downloaded chapters of [entries], favorites stay. Returns how
/// many were removed.
Future<int> deleteSeriesDownloads(WidgetRef ref, List<Entry> entries) async {
  final dl = ref.read(downloadsProvider.notifier);
  var n = 0;
  for (final e in entries) {
    n += await dl.deleteUnlessFavorite(e.id);
  }
  return n;
}
