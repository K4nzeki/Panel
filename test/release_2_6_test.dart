import 'dart:ui' show Offset, Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/services/connectivity.dart';
import 'package:panel/services/page_prefetcher.dart';
import 'package:panel/services/reading_clock.dart';
import 'package:panel/state/downloads.dart';
import 'package:panel/state/providers.dart';
import 'package:panel/utils/tap_zones.dart';
import 'package:panel/widgets/reader_zoom.dart';
import 'package:shared_preferences/shared_preferences.dart';

Entry _e(String id,
        {int chapter = 0,
        int? latest,
        DateTime? created,
        DateTime? read,
        String? title}) =>
    Entry(
      id: id,
      title: title ?? id,
      type: EntryType.manga,
      status: EntryStatus.reading,
      chapter: chapter,
      latestChapter: latest,
      createdAt: created,
      lastReadAt: read,
    );

ChapterInfo _ch(String key, double? n) =>
    ChapterInfo(key: key, name: 'Ch $key', number: n);

void main() {
  group('Library sort', () {
    final a = _e('a', chapter: 2, latest: 10, created: DateTime(2024, 1, 1));
    final b = _e('b', chapter: 5, latest: 6, created: DateTime(2024, 6, 1));
    final c = _e('c', chapter: 1, latest: 1, created: DateTime(2023, 1, 1));

    List<String> ids(SortOption s, {bool reversed = false}) {
      final list = [b, c, a];
      sortEntries(list, s, reversed: reversed);
      return [for (final e in list) e.id];
    }

    test('unread count: most first, reversed fewest first', () {
      expect(ids(SortOption.unread), ['a', 'b', 'c']);
      expect(ids(SortOption.unread, reversed: true), ['c', 'b', 'a']);
    });

    test('oldest first really is oldest first (and title A–Z is A–Z)', () {
      expect(ids(SortOption.oldest), ['c', 'a', 'b']);
      expect(ids(SortOption.oldest, reversed: true), ['b', 'a', 'c']);
      expect(ids(SortOption.title), ['a', 'b', 'c']);
    });

    test('To Read opens oldest first by default', () {
      expect(ListQuery.defaultsFor(ListTab.toRead).sort, SortOption.oldest);
      expect(ListQuery.defaultsFor(ListTab.library).sort, SortOption.recent);
    });

    test('filters, sort and view survive a restart; old saves migrate',
        () async {
      SharedPreferences.setMockInitialValues({
        'list_query_v1_toRead':
            '{"type":null,"status":null,"sort":"title","asc":true,"grid":true}',
      });
      final prefs = await SharedPreferences.getInstance();
      ProviderContainer make() => ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);

      var c = make();
      var q = c.read(listQueryProvider(ListTab.toRead));
      // v1's direction flag is dropped: Title opens A–Z.
      expect(q.sort, SortOption.title);
      expect(q.reversed, isFalse);
      expect(q.grid, isTrue);

      c.read(listQueryProvider(ListTab.toRead).notifier)
        ..setSort(SortOption.unread)
        ..setSort(SortOption.unread) // again: flips
        ..setType(EntryType.manhwa);
      c.dispose();
      await Future<void>.delayed(Duration.zero);

      c = make();
      q = c.read(listQueryProvider(ListTab.toRead));
      expect(q.sort, SortOption.unread);
      expect(q.reversed, isTrue);
      expect(q.type, EntryType.manhwa);
      expect(q.grid, isTrue);
      c.dispose();
    });
  });

  group('Tap zones', () {
    const size = Size(400, 800);
    TapAction at(double x, double y, TapZones z, {bool paged = true}) =>
        tapActionFor(Offset(x, y), size, z, paged: paged);

    test('automatic: sides when paged, controls only in the long strip', () {
      expect(at(20, 400, TapZones.auto), TapAction.left);
      expect(at(380, 400, TapZones.auto), TapAction.right);
      expect(at(200, 400, TapZones.auto), TapAction.menu);
      expect(at(20, 400, TapZones.auto, paged: false), TapAction.menu);
    });

    test('L shape and top / bottom', () {
      expect(at(200, 50, TapZones.lShape), TapAction.previous);
      expect(at(20, 400, TapZones.lShape), TapAction.previous);
      expect(at(380, 400, TapZones.lShape), TapAction.next);
      expect(at(200, 750, TapZones.lShape), TapAction.next);
      expect(at(200, 400, TapZones.lShape), TapAction.menu);
      expect(at(200, 100, TapZones.topBottom), TapAction.previous);
      expect(at(200, 700, TapZones.topBottom), TapAction.next);
      expect(at(380, 400, TapZones.off), TapAction.menu);
    });

    test('edges: both side edges go forward, the middle shows controls', () {
      expect(at(20, 400, TapZones.edges), TapAction.next);
      expect(at(380, 400, TapZones.edges), TapAction.next);
      expect(at(20, 400, TapZones.edges, paged: false), TapAction.next);
      expect(at(200, 400, TapZones.edges), TapAction.menu);
      expect(at(200, 50, TapZones.edges), TapAction.menu);
      expect(TapZones.fromKey('edges'), TapZones.edges);
    });

    test('unknown saved value falls back to automatic', () {
      expect(TapZones.fromKey('nope'), TapZones.auto);
      expect(TapZones.fromKey('l_shape'), TapZones.lShape);
    });
  });

  group('Zoom math', () {
    test('the point under the fingers stays put', () {
      const focal = Offset(100, 200);
      final o = zoomOffsetFor(
          focal: focal, offset: Offset.zero, fromScale: 1, toScale: 2);
      // Content point (100, 200) is drawn at o + 2 * (100, 200) = focal.
      expect(o + const Offset(200, 400), focal);
    });

    test('offsets never show an empty edge', () {
      const vp = Size(400, 800);
      expect(clampZoomOffset(const Offset(50, 50), 2, vp), Offset.zero);
      expect(clampZoomOffset(const Offset(-900, -900), 2, vp),
          const Offset(-400, -800));
      expect(clampZoomOffset(const Offset(-100, -100), 2, vp, lockY: true),
          const Offset(-100, 0));
      expect(clampZoomOffset(const Offset(-10, -10), 1, vp), Offset.zero);
    });
  });

  group('Reading time', () {
    test('counts activity, caps idle gaps, stops when paused', () {
      var now = DateTime(2026, 1, 1, 10);
      final clock = ReadingClock(
          idle: const Duration(minutes: 2), now: () => now);
      clock.activity();
      now = now.add(const Duration(seconds: 30));
      clock.activity();
      now = now.add(const Duration(minutes: 10)); // phone on the table
      clock.activity();
      clock.pause();
      now = now.add(const Duration(hours: 1)); // in the background
      clock.pause();
      expect(clock.takeSeconds(), 30 + 120);
      expect(clock.takeSeconds(), 0);
    });
  });

  group('Windowed page prefetch', () {
    test('loads only the pages near you, and follows you', () async {
      final loaded = <int>[];
      final p = PagePrefetcher(
        count: 20,
        start: 5,
        window: 2,
        concurrency: 1,
        load: (i) async => loaded.add(i),
      )..start();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(loaded, [5, 6, 7, 4]);
      expect(p.isFinished, isFalse); // waits for the window to move
      p.focus(10);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(loaded.skip(4), [10, 11, 12, 9]);
      p.cancel();
      await p.whenFinished;
    });

    test('windowOrder', () {
      expect(PagePrefetcher.windowOrder(5, 0, 2), [0, 1, 2]);
      expect(PagePrefetcher.windowOrder(5, 4, 3), [4, 3]);
      expect(PagePrefetcher.windowOrder(0, 0, 3), isEmpty);
    });
  });

  group('Auto-download', () {
    test('only chapters that just appeared and are unread, oldest first', () {
      final before = [_ch('10', 10), _ch('9', 9)];
      final now = [_ch('12', 12), _ch('11', 11), _ch('10', 10), _ch('9', 9)];
      final got = chaptersToAutoDownload(before: before, now: now, readUpTo: 10);
      expect([for (final c in got) c.key], ['11', '12']);
    });

    test('nothing on the first ever load, or for chapters already read', () {
      expect(
          chaptersToAutoDownload(
              before: const [], now: [_ch('1', 1)], readUpTo: 0),
          isEmpty);
      expect(
          chaptersToAutoDownload(
              before: [_ch('5', 5)], now: [_ch('6', 6), _ch('5', 5)], readUpTo: 6),
          isEmpty);
    });
  });

  group('Connectivity', () {
    test('only "no network" from Android counts as offline', () {
      expect(nativeNetworkFrom(0), NativeNetwork.none);
      expect(nativeNetworkFrom(1), NativeNetwork.unvalidated);
      expect(nativeNetworkFrom(2), NativeNetwork.validated);
      expect(nativeNetworkFrom(true), isNull);
    });

    test('re-checks back off and settle at a minute', () {
      expect(ConnectivityService.retryDelay(0), const Duration(seconds: 5));
      expect(ConnectivityService.retryDelay(2), const Duration(seconds: 20));
      expect(ConnectivityService.retryDelay(9), const Duration(seconds: 60));
    });
  });
}
