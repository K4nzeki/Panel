import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:panel/services/page_cache.dart';
import 'package:panel/services/page_prefetcher.dart';

void main() {
  group('PageCache priority', () {
    test('idle waits while the page on screen loads', () async {
      final cache = PageCache();
      final gate = Completer<Uint8List>();
      final f = cache.get('u', (_) => gate.future, priority: true);
      expect(cache.busyWithPriority, isTrue);
      var idled = false;
      unawaited(cache.idle().then((_) => idled = true));
      await pumpEventQueue();
      expect(idled, isFalse);
      gate.complete(Uint8List.fromList([1, 2]));
      await f;
      await pumpEventQueue();
      expect(idled, isTrue);
      expect(cache.busyWithPriority, isFalse);
    });

    test('a prefetch alone never blocks idle', () async {
      final cache = PageCache();
      final gate = Completer<Uint8List>();
      unawaited(cache.get('u', (_) => gate.future));
      expect(cache.busyWithPriority, isFalse);
      await cache.idle(); // returns at once
      gate.complete(Uint8List.fromList([1]));
    });

    test('the screen asking for a page already prefetching shares it', () async {
      final cache = PageCache();
      var loads = 0;
      final gate = Completer<Uint8List>();
      Future<Uint8List> load(String _) {
        loads++;
        return gate.future;
      }

      final a = cache.get('u', load);
      final b = cache.get('u', load, priority: true);
      expect(cache.busyWithPriority, isTrue);
      gate.complete(Uint8List.fromList([9]));
      await Future.wait([a, b]);
      expect(loads, 1);
    });

    test('a saved page comes back at once and is not priority-busy', () async {
      final cache = PageCache();
      await cache.get('u', (_) async => Uint8List.fromList([1]));
      final again = cache.get('u', (_) async => throw StateError('no'), priority: true);
      expect((await again).first, 1);
      expect(cache.busyWithPriority, isFalse);
    });
  });

  group('PagePrefetcher on a slow connection', () {
    test('one page at a time, nothing starts until the gate opens', () async {
      final loaded = <int>[];
      var running = 0, peak = 0;
      final gate = Completer<void>();
      final p = PagePrefetcher(
        count: 10,
        window: 2,
        concurrency: 1,
        beforeEach: () => gate.future,
        load: (i) async {
          running++;
          if (running > peak) peak = running;
          await Future<void>.delayed(const Duration(milliseconds: 2));
          loaded.add(i);
          running--;
        },
      )..start();
      await pumpEventQueue();
      expect(loaded, isEmpty);
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(loaded, [0, 1, 2]);
      expect(peak, 1);
      p.cancel();
    });

    test('jumping drops the pages the window left (nothing stale loads)', () async {
      final loaded = <int>[];
      final gate = Completer<void>();
      final p = PagePrefetcher(
        count: 10,
        window: 2,
        concurrency: 1,
        beforeEach: () => gate.future,
        load: (i) async => loaded.add(i),
      )..start();
      await pumpEventQueue(); // page 0 is waiting at the gate
      p.focus(8);
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(loaded, [8, 9, 7]);
      expect(loaded, isNot(contains(0)));
      p.cancel();
    });

    test('cancel while waiting loads nothing', () async {
      final loaded = <int>[];
      final gate = Completer<void>();
      final p = PagePrefetcher(
        count: 5,
        window: 2,
        concurrency: 1,
        beforeEach: () => gate.future,
        load: (i) async => loaded.add(i),
      )..start();
      await pumpEventQueue();
      p.cancel();
      gate.complete();
      await p.whenFinished;
      expect(loaded, isEmpty);
    });
  });

  group('page loading stall', () {
    test('idle waits for every page on screen, not just the first', () async {
      final cache = PageCache();
      final a = Completer<Uint8List>(), b = Completer<Uint8List>();
      final fa = cache.get('a', (_) => a.future, priority: true);
      final fb = cache.get('b', (_) => b.future, priority: true);
      var idled = false;
      unawaited(cache.idle().then((_) => idled = true));
      a.complete(Uint8List.fromList([1]));
      await fa;
      await pumpEventQueue();
      expect(idled, isFalse);
      b.complete(Uint8List.fromList([2]));
      await fb;
      await pumpEventQueue();
      expect(idled, isTrue);
    });

    test('burst: the window is ready after a pause, then one new page per move',
        () async {
      final loaded = <int>[];
      final p = PagePrefetcher(
        count: 10,
        window: 2,
        concurrency: 1,
        load: (i) async => loaded.add(i),
      )..start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(loaded, [0, 1, 2]); // the "2-4 fast pages" after a pause
      p.focus(1);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(loaded, [0, 1, 2, 3]); // then only one page per page turn
      p.cancel();
    });

    test('pause/resume: a closed gate holds loads, opening it resumes them',
        () async {
      final loaded = <int>[];
      var open = Completer<void>();
      final p = PagePrefetcher(
        count: 6,
        window: 1,
        concurrency: 1,
        beforeEach: () => open.future,
        load: (i) async => loaded.add(i),
      )..start();
      await pumpEventQueue();
      expect(loaded, isEmpty);
      open.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(loaded, [0, 1]);
      open = Completer<void>(); // page on screen loading again
      p.focus(3);
      await pumpEventQueue();
      expect(loaded, [0, 1]);
      open.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(loaded, [0, 1, 3, 4, 2]);
      p.cancel();
    });

    test('decode-ahead never starts a download of its own', () {
      final src = File('lib/screens/reader_screen.dart').readAsStringSync();
      final fn = src.substring(src.indexOf('void _precacheAround'));
      expect(fn.substring(0, fn.indexOf('\n  }\n')),
          contains('!_pageCache.has(url)'));
    });
  });

  test('the reader keeps the lookahead small and loads one page at a time', () {
    final src = File('lib/screens/reader_screen.dart').readAsStringSync();
    expect(src, contains('static const _prefetchAhead = 2;'));
    expect(src, contains('static const _edgePages = 1;'));
    expect(RegExp(r'concurrency: 1,\s*beforeEach: _pageCache\.idle')
        .allMatches(src)
        .length, 2);
    expect(src, contains('Duration(seconds: 90)'));
  });
}
