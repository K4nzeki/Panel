import 'dart:io';

import 'package:flutter/widgets.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/screens/chapters_screen.dart';
import 'package:panel/services/downloads.dart';
import 'package:panel/services/mangadex.dart';
import 'package:panel/services/sources/mangadex_source.dart';
import 'package:panel/state/downloads.dart';
import 'package:panel/state/providers.dart';
import 'package:panel/state/reader.dart';
import 'package:panel/state/selection.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChapterInfo ch(String key, double n) =>
    ChapterInfo(key: key, name: 'Chapter $n', number: n);

DownloadedChapter dl(Directory root, String entryId, ChapterInfo c) {
  final dir = Directory('${root.path}/$entryId/${c.key}')
    ..createSync(recursive: true);
  File('${dir.path}/1.jpg').writeAsStringSync('x');
  return DownloadedChapter(
      entryId: entryId,
      entryTitle: 'T',
      sourceId: 's',
      chapter: c,
      dir: dir.path,
      files: const ['1.jpg'],
      complete: true);
}

/// A container whose downloads hold [chapters] of [entryId] (real folders).
Future<(ProviderContainer, DownloadsNotifier, Directory)> setup(
    String entryId, List<ChapterInfo> chapters) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final root = Directory.systemTemp.createTempSync('panel_dl');
  addTearDown(() => root.deleteSync(recursive: true));
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => root.path);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
  addTearDown(c.dispose);
  final n = c.read(downloadsProvider.notifier);
  await Future<void>.delayed(const Duration(milliseconds: 50)); // its scan
  n.state = DownloadsState(
      done: {
        for (final x in chapters) downloadId(entryId, x.key): dl(root, entryId, x),
      },
      scanned: true);
  return (c, n, root);
}

Set<String> have(ProviderContainer c, String entryId) =>
    {for (final d in c.read(downloadsProvider).forEntry(entryId)) d.chapter.key};

void main() {
  final chapters = [ch('a', 1), ch('b', 2), ch('c', 3)];

  // Main titles and Incognito titles ('incognito:' ids) take the same path.
  for (final id in ['entry-1', '${privateEntryPrefix}abc']) {
    group('auto-delete read downloads ($id)', () {
      test('read chapters go, favorites and unread stay', () async {
        final (c, n, root) = await setup(id, chapters);
        c.read(favoriteChaptersProvider.notifier).toggle(id, 'b');
        final removed = await n.deleteRead(id, keys: ['a', 'b']);
        expect(removed, 1);
        expect(have(c, id), {'b', 'c'});
        expect(Directory('${root.path}/$id/a').existsSync(), isFalse);
        expect(Directory('${root.path}/$id/b').existsSync(), isTrue);
      });

      test('"read up to" removes numbered chapters up to it, not favorites', () async {
        final (c, n, _) = await setup(id, chapters);
        c.read(favoriteChaptersProvider.notifier).toggle(id, 'a');
        await n.deleteRead(id, upTo: 2);
        expect(have(c, id), {'a', 'c'});
      });

      test('an un-starred favorite is deleted when read again', () async {
        final (c, n, _) = await setup(id, chapters);
        final fav = c.read(favoriteChaptersProvider.notifier);
        fav.toggle(id, 'a');
        await n.deleteRead(id, keys: ['a']);
        expect(have(c, id), contains('a'));
        fav.toggle(id, 'a'); // un-star
        await n.deleteRead(id, keys: ['a']);
        expect(have(c, id), isNot(contains('a')));
      });

      test('other titles are untouched', () async {
        final (c, n, _) = await setup(id, chapters);
        await n.deleteRead('other', keys: ['a'], upTo: 99);
        expect(have(c, id), {'a', 'b', 'c'});
      });

      test('delete downloads keeps favorites', () async {
        final (c, n, _) = await setup(id, chapters);
        c.read(favoriteChaptersProvider.notifier).toggle(id, 'c');
        expect(await n.deleteUnlessFavorite(id), 2);
        expect(have(c, id), {'c'});
      });
    });
  }

  group('reader and chapter list wiring', () {
    test('reader deletes finished chapters\' downloads when it closes', () {
      final r = File('lib/screens/reader_screen.dart').readAsStringSync();
      expect(r, contains('_finishedKeys.add(c.key)'));
      expect(r, contains('_downloads.deleteRead(id, keys: keys)'));
      expect('_finish('.allMatches(r).length, greaterThanOrEqualTo(3));
    });

    test('manual "mark read up to here" removes downloads too', () {
      final s = File('lib/screens/chapters_screen.dart').readAsStringSync();
      expect(s, contains('.deleteRead(entry.id, upTo: n.floor())'));
    });
  });

  group('chapter multi-select', () {
    testWidgets('Favorite: stars all, then un-stars when all are starred',
        (t) async {
      final (c, _, _) = (await t.runAsync(() => setup('e', const [])))!;
      late WidgetRef ref;
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: Consumer(builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          })));
      final list = [ch('a', 1), ch('b', 2)];
      c.read(favoriteChaptersProvider.notifier).toggle('e', 'a');
      favoriteChapters(ref, 'e', list); // mixed -> all starred
      expect(c.read(favoriteChaptersProvider)['e'], {'a', 'b'});
      favoriteChapters(ref, 'e', list); // all starred -> none
      expect(c.read(favoriteChaptersProvider)['e'], isNull);
    });

    testWidgets('Mark as read removes non-favorite downloads (Incognito title)',
        (t) async {
      const id = '${privateEntryPrefix}abc';
      final (c, _, _) =
          (await t.runAsync(() => setup(id, chapters)))!;
      c.read(favoriteChaptersProvider.notifier).toggle(id, 'b');
      late WidgetRef ref;
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: Consumer(builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          })));
      final n = await t.runAsync(
          () => markChaptersRead(ref, id, [chapters[0], chapters[1]]));
      expect(n, 1);
      expect(have(c, id), {'b', 'c'});
    });

    test('selection is per title and the bar actions are wired', () {
      final s = File('lib/screens/chapters_screen.dart').readAsStringSync();
      for (final t in ["tooltip: 'Favorite'", "tooltip: 'Mark as read'",
          "tooltip: 'Mark as unread'", "tooltip: 'Select all'"]) {
        expect(s, contains(t));
      }
      expect(s, contains('selectedChaptersProvider(entry.id)'));
      expect(s, contains("title: const Text('Select')")); // long-press menu
    });

    testWidgets('Mark as unread lowers chapter, removes from finished, keeps no reread',
        (t) async {
      const id = 'entry-1';
      final (c, _, _) = (await t.runAsync(() => setup(id, chapters)))!;
      await t.runAsync(() => c.read(entriesProvider.future));
      final entries = c.read(entriesProvider.notifier);
      final e = (await t.runAsync(() => entries.add(
        title: 'T',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 3,
      )))!;
      final read = c.read(readChaptersProvider.notifier);
      for (final ch in chapters) {
        read.finish(e.id, ch);
      }
      expect(c.read(readChaptersProvider)[e.id], {'a', 'b', 'c'});

      late WidgetRef ref;
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: Consumer(builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          })));

      // Select Ch 2 and Ch 3 (earliest selected is Ch 2).
      await t.runAsync(() => markChaptersUnread(ref, e, [chapters[1], chapters[2]]));

      final updated = c.read(entriesProvider).value!.first;
      expect(updated.chapter, 1); // 2 - 1 = 1
      expect(updated.reread, 0); // No reread added
      expect(c.read(readChaptersProvider)[e.id], {'a'}); // Ch 2 and 3 removed from finished

      // Select all (Ch 1, 2, 3) -> chapter becomes 0.
      await t.runAsync(() => markChaptersUnread(ref, updated, chapters, allSelected: true));
      final allCleared = c.read(entriesProvider).value!.first;
      expect(allCleared.chapter, 0);
      expect(allCleared.reread, 0);
      expect(c.read(readChaptersProvider)[e.id], isEmpty);
    });
  });

  group('series multi-select', () {
    Future<(ProviderContainer, WidgetRef, List<Entry>)> privateList(
        WidgetTester t) async {
      final (c, _, _) = (await t.runAsync(() => setup('x', const [])))!;
      late WidgetRef ref;
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: Consumer(builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          })));
      final src = MangaDexSource(MangaDexService());
      final n = c.read(privateEntriesProvider.notifier);
      final es = [
        for (final k in ['a', 'b', 'c'])
          n.open(src, SourceSeries(key: k, title: 'T$k'), EntryType.manhwa),
      ];
      return (c, ref, es);
    }

    testWidgets('Incognito: Change Status updates the picked series only',
        (t) async {
      final (c, ref, es) = await privateList(t);
      await setSeriesStatus(ref, [es[0], es[1]], EntryStatus.finished,
          incognito: true);
      final m = c.read(privateEntriesProvider);
      expect(m[es[0].id]!.status, EntryStatus.finished);
      expect(m[es[1].id]!.status, EntryStatus.finished);
      expect(m[es[2].id]!.status, es[2].status);
    });

    testWidgets('Incognito: Delete removes them, Undo brings them back',
        (t) async {
      final (c, ref, es) = await privateList(t);
      await removeSeries(ref, [es[0], es[2]], incognito: true);
      expect(c.read(privateEntriesProvider).keys, [es[1].id]);
      await restoreSeries(ref, [es[0], es[2]], incognito: true);
      expect(c.read(privateEntriesProvider).length, 3);
    });

    testWidgets('Delete Downloads keeps favorites and counts them', (t) async {
      final (c, ref, es) = await privateList(t);
      final id = es[0].id;
      final (_, _, root) = (await t.runAsync(() => setup(id, chapters)))!;
      // Seed the same container's downloads with real folders.
      c.read(downloadsProvider.notifier).state = DownloadsState(done: {
        for (final x in chapters) downloadId(id, x.key): dl(root, id, x),
      }, scanned: true);
      c.read(favoriteChaptersProvider.notifier).toggle(id, 'a');
      final counts = downloadCounts(ref, [es[0], es[1]]);
      expect((counts.total, counts.favorites), (3, 1));
      final n = await t.runAsync(() => deleteSeriesDownloads(ref, [es[0]]));
      expect(n, 2);
      expect(have(c, id), {'a'});
    });

    test('each list keeps its own selection', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.listen(selectedSeriesProvider(incognitoScope), (_, _) {});
      c.listen(selectedSeriesProvider('library'), (_, _) {});
      c.read(selectedSeriesProvider(incognitoScope).notifier).state = {'p'};
      expect(c.read(selectedSeriesProvider('library')), isEmpty);
      expect(c.read(selectedSeriesProvider(incognitoScope)), {'p'});
    });

    test('Main and Incognito lists both show the bar, cards and long-press', () {
      for (final f in ['list_screen', 'incognito_screen']) {
        final s = File('lib/screens/$f.dart').readAsStringSync();
        expect(s, contains('SeriesSelectionBar('), reason: f);
        expect(s, contains('pruneSelection('), reason: f);
      }
      final main = File('lib/screens/list_screen.dart').readAsStringSync();
      expect('selectScope: widget.tab.name'.allMatches(main).length, 3);
      final inc = File('lib/screens/incognito_screen.dart').readAsStringSync();
      expect('seriesSelection(ref, incognitoScope'.allMatches(inc).length, 2);
      final bar = File('lib/widgets/series_selection.dart').readAsStringSync();
      for (final t in ["tooltip: 'Delete'", "tooltip: 'Change status'",
          "tooltip: 'Delete downloads'"]) {
        expect(bar, contains(t));
      }
    });
  });

  group('chapter preview does not add the series', () {
    testWidgets('Main and Incognito previews stay out of every list', (t) async {
      final (c, _, _) = (await t.runAsync(() => setup('x', const [])))!;
      final n = c.read(previewEntryProvider.notifier);
      final src = MangaDexSource(MangaDexService());
      const s = SourceSeries(key: 'k', title: 'Peek');
      for (final main in [true, false]) {
        final e = n.start(src, s, EntryType.manga, main: main);
        expect(isPreviewId(e.id), isTrue);
        expect(c.read(privateEntriesProvider), isEmpty);
        expect(c.read(previewEntryProvider)?.title, 'Peek');
        n.discard();
      }
      expect(c.read(privateEntriesProvider), isEmpty);
      expect(c.read(readingLinksProvider), isEmpty);
    });

    test('only an explicit Save adds; Main saves to the main list', () {
      final r = File('lib/state/reader.dart').readAsStringSync();
      expect(r, contains('await entries.add('));
      expect(r, contains('Future<Entry?> save() async'));
      final s = File('lib/screens/chapters_screen.dart').readAsStringSync();
      expect(s, contains("child: const Text('Save')"));
      expect(s, contains('main: main'));
    });
  });
}
