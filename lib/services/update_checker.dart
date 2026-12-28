import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../app_flavor.dart';
import '../models/entry.dart';
import 'anilist.dart';
import 'connectivity.dart';
import 'extension_covers.dart';
import 'mangadex.dart';

/// A series whose newest chapter went up during a check.
class SeriesUpdate {
  const SeriesUpdate(this.entry, this.latest);
  final Entry entry;
  final int latest;
  int get unread => latest - entry.chapter;
}

/// Saves a change to one entry (entry column names, e.g. `latest_chapter`).
/// The app applies it to its list; the background job saves it as a patch
/// for the app to pick up.
typedef PatchSaver = Future<void> Function(String id, Map<String, dynamic> patch);

/// Checks the titles you're reading for new chapters. Used by both the app
/// (when it opens and it's been 5 hours) and the background job. Works on
/// a list handed to it and reports changes through a [PatchSaver], so it
/// doesn't care where the list lives.
class UpdateChecker {
  UpdateChecker({MangaDexService? source}) : _source = source ?? MangaDexService();

  final MangaDexService _source;

  static const interval = Duration(hours: 5);
  static const _concurrency = 2;

  static const _lastKey = 'updates_last_check_v2';
  static Future<List<SeriesUpdate>>? _inFlightRun;

  Future<DateTime?> lastCheck() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the other isolate may have written it
    final ms = prefs.getInt(_lastKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<bool> isDue() async {
    final last = await lastCheck();
    return last == null || DateTime.now().difference(last) >= interval;
  }

  /// Runs one check over [all]. Links unlinked titles first (exact title
  /// match only), then reads the newest chapter of each linked title.
  /// Returns the titles whose newest chapter went up since the last check
  /// and that you haven't read yet (these get a notification).
  ///
  /// Throws [UpdateOffline] if the connection drops before anything was
  /// checked; stops early (keeping what it saved) if it drops later.
  Future<List<SeriesUpdate>> run(List<Entry> all, PatchSaver save,
      {void Function(int done, int total)? onProgress, bool force = false}) {
    final running = _inFlightRun;
    if (running != null) return running;
    final f = _run(all, save, onProgress: onProgress, force: force)
        .whenComplete(() => _inFlightRun = null);
    return _inFlightRun = f;
  }

  Future<List<SeriesUpdate>> _run(List<Entry> all, PatchSaver save,
      {void Function(int done, int total)? onProgress, bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastKey, DateTime.now().millisecondsSinceEpoch);

    final now = DateTime.now();
    final entries = all
        .where((e) =>
            (e.status == EntryStatus.reading || e.status == EntryStatus.toRead) &&
            !e.isPrivate && // Incognito titles are never checked from here
            e.type != EntryType.comic && // not on MangaDex
            (force ||
                e.latestCheckedAt == null ||
                now.difference(e.latestCheckedAt!) >= interval))
        .toList();

    final updates = <SeriesUpdate>[];
    var done = 0;
    var reached = false;
    var abortedOffline = false;
    var nextIdx = 0;
    onProgress?.call(0, entries.length);

    Future<void> worker() async {
      while (!abortedOffline) {
        final idx = nextIdx++;
        if (idx >= entries.length) return;
        var e = entries[idx];
        try {
          if (e.sourceId == null) {
            e = await _link(e, save);
            await _pause();
          }
          final id = MangaDexService.idFrom(e.sourceId);
          if (id == null) continue;

          final latest = await _source.latestChapter(id);
          reached = true;
          ConnectivityService.markOnline();
          await _pause();
          final checkedAt = DateTime.now().toUtc().toIso8601String();
          final patch = <String, dynamic>{'latest_checked_at': checkedAt};
          if (latest != null) {
            final before = e.latestChapter;
            if (before == null || latest > before) {
              patch['latest_chapter'] = latest;
            }
            if (latest != before && latest > e.chapter && (before == null || latest > before)) {
              updates.add(SeriesUpdate(e, latest));
            }
          }
          await save(e.id, patch);
        } on MangaDexException catch (err) {
          reached = true;
          if (err.rateLimited) {
            await Future<void>.delayed(const Duration(seconds: 6));
          }
        } catch (_) {
          if (!reached) {
            // Confirm whether the device actually lacks internet or only
            // MangaDex is unreachable before flagging offline.
            final online = await ConnectivityService.isOnline(force: true);
            if (!online) {
              abortedOffline = true;
              return;
            }
            reached = true;
          } else {
            abortedOffline = true;
            return;
          }
        } finally {
          done++;
          onProgress?.call(done, entries.length);
        }
      }
    }

    if (entries.isNotEmpty) {
      final workers = _concurrency < entries.length ? _concurrency : entries.length;
      await Future.wait([for (var i = 0; i < workers; i++) worker()]);
    }
    if (abortedOffline && !reached) throw const UpdateOffline();
    return updates;
  }

  /// Finds the title on MangaDex. Saves the link (or [noSourceFound]) and
  /// fills in a missing cover.
  Future<Entry> _link(Entry e, PatchSaver save) async {
    final match = await _source.findExact(e.title);
    if (match == null) {
      await save(e.id, {'source_id': noSourceFound});
      return e.copyWith(sourceId: const Nullable(noSourceFound));
    }
    final patch = <String, dynamic>{'source_id': match.sourceId};
    final noCover = e.coverUrl == null || e.coverUrl!.trim().isEmpty;
    if (noCover && match.coverUrl != null) patch['cover_url'] = match.coverUrl;
    await save(e.id, patch);
    return e.copyWith(sourceId: Nullable(match.sourceId));
  }

  // v3: earlier "not found" verdicts were made without asking the linked
  // MangaDex series, so they're forgotten once.
  static const _noCoverKey = 'covers_not_found_v3';
  static const _noCoverSigKey = 'covers_not_found_sig_v3';

  /// Finds covers for titles in [all] that don't have one (AniList first,
  /// then MangaDex, then the sites of installed extensions), plus a missing
  /// author / chapter count. Titles no source has are remembered so they
  /// aren't searched every time (forgotten when extensions change). Stops
  /// quietly when offline. Used by the background job.
  Future<int> fillCovers(List<Entry> all, PatchSaver save, AniListService anilist,
      {int max = 80,
      ExtensionCoverFinder? extensions,
      void Function(int done, int total)? onProgress}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final ext = AppFlavor.isPlay
        ? ExtensionCoverFinder.empty
        : (extensions ?? ExtensionCoverFinder.empty);
    if (prefs.getString(_noCoverSigKey) != ext.signature) {
      await prefs.remove(_noCoverKey);
      await prefs.setString(_noCoverSigKey, ext.signature);
    }
    final skip = {...?prefs.getStringList(_noCoverKey)};
    // Titles linked to MangaDex whose MangaDex cover link can't be right
    // (no file name, wrong series…) are looked up again too.
    bool needs(Entry e) {
      final md = MangaDexService.idFrom(e.sourceId);
      final noCover = e.coverUrl == null || e.coverUrl!.trim().isEmpty;
      if (md != null && md.isNotEmpty) {
        if (noCover) return !skip.contains(normalizeTitle(e.title));
        return MangaDexService.repairCoverUrl(e.coverUrl, md) == null &&
            !skip.contains('md:$md');
      }
      return noCover &&
          (e.type != EntryType.comic || ext.isNotEmpty) &&
          !skip.contains(normalizeTitle(e.title));
    }

    final todo = all.where(needs).take(max).toList();

    var found = 0;
    var done = 0;
    for (final e in todo) {
      onProgress?.call(done++, todo.length);
      SearchResult? match;
      String? cover;
      var errored = false;
      try {
        // Linked to MangaDex: that series' own cover is the right one.
        final md = MangaDexService.idFrom(e.sourceId);
        if (md != null && md.isNotEmpty) {
          cover = (await _source.manga(md))?.coverUrl;
          await _pause();
        }
        if ((cover == null || cover.isEmpty) &&
            (e.coverUrl?.trim() ?? '').isEmpty &&
            e.type != EntryType.comic) {
          match = await anilist.lookup(e.title);
          cover = match?.coverUrl;
          if (cover == null || cover.isEmpty) {
            cover = (await _source.findExact(e.title))?.coverUrl;
          }
        }
      } on AniListException catch (err) {
        if (err.rateLimited) break; // try again next run
        errored = true; // fall through to the extensions
      } on MangaDexException {
        errored = true;
      } catch (_) {
        break; // offline
      }
      final hadCover = (e.coverUrl?.trim() ?? '').isNotEmpty;
      if ((cover == null || cover.isEmpty) && ext.isNotEmpty && !hadCover) {
        cover = await ext.find(e.title);
      }
      if (cover == null || cover.isEmpty) {
        // Only remember "not found" when every source actually answered.
        if (!errored) {
          final md = MangaDexService.idFrom(e.sourceId);
          skip.add(hadCover && md != null ? 'md:$md' : normalizeTitle(e.title));
        }
      } else if (cover.trim() != e.coverUrl?.trim()) {
        await save(e.id, {
          'cover_url': cover.trim(),
          if (e.author == null && match?.author != null) 'author': match!.author,
          if (e.totalChapters == null && match?.totalChapters != null)
            'total_chapters': match!.totalChapters,
        });
        found++;
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
    await prefs.setStringList(_noCoverKey, skip.toList());
    return found;
  }

  // Stay well under MangaDex's ~5 requests/second.
  Future<void> _pause() =>
      Future<void>.delayed(const Duration(milliseconds: 350));
}

/// The check couldn't reach anything (no connection).
class UpdateOffline implements Exception {
  const UpdateOffline();
  @override
  String toString() => "You're offline.";
}
