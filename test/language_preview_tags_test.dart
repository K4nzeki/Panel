import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/services/mangadex.dart';
import 'package:panel/services/series_tags.dart';
import 'package:panel/services/sources/mangadex_source.dart';
import 'package:panel/state/language_filter.dart';
import 'package:panel/state/providers.dart';
import 'package:panel/state/reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> container() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('English-only filtering', () {
    test('en takes en and its regions, nothing else', () {
      for (final ok in ['en', 'EN', 'en-GB', 'en_us', 'all']) {
        expect(matchesLanguage('en', ok), isTrue, reason: ok);
      }
      for (final no in ['', 'fr', 'ja', 'es-la', 'eng', 'zh-hans']) {
        expect(matchesLanguage('en', no), isFalse, reason: no);
      }
    });

    test('a regional filter takes only that region', () {
      expect(matchesLanguage('en-gb', 'en-GB'), isTrue);
      expect(matchesLanguage('en-gb', 'en'), isFalse);
      expect(matchesLanguage('en-gb', 'en-us'), isFalse);
    });

    test('no filter shows everything, untagged included', () {
      expect(matchesLanguage(null, ''), isTrue);
      expect(matchesLanguage(null, 'ja'), isTrue);
    });

    test('splitByLanguage hides untagged and other locales', () {
      final r = splitByLanguage(['en', 'en-gb', '', 'fr', 'all'], 'en', (s) => s);
      expect(r.shown, ['en', 'en-gb', 'all']);
      expect(r.hidden, ['', 'fr']);
    });

    test('MangaDex search asks for English translations only', () {
      final src = File('lib/services/mangadex.dart').readAsStringSync();
      expect("'availableTranslatedLanguage[]': const [language]".allMatches(src),
          hasLength(2)); // browse and search
      expect(src, contains('parseFeed(json, lang: lang)'));
    });

    test('Main and Incognito Discover share one language split', () {
      for (final f in ['discover_screen', 'incognito_screen']) {
        expect(File('lib/screens/$f.dart').readAsStringSync(),
            contains('splitByLanguage('));
      }
    });
  });

  group('genres and tags', () {
    test('cleanTags trims, splits commas, de-duplicates', () {
      expect(cleanTags(['Action, action ,Drama', ' ', 'Drama', 'Isekai']),
          ['Action', 'Drama', 'Isekai']);
      expect(cleanTags(List.generate(50, (i) => 't$i')), hasLength(30));
    });

    test('MangaDex tags come from the manga attributes', () {
      final m = MangaDexService.parseManga({
        'id': 'x',
        'attributes': {
          'title': {'en': 'X'},
          'tags': [
            {'attributes': {'name': {'en': 'Action'}}},
            {'attributes': {'name': {'en': 'Romance'}}},
            {'attributes': {'name': {'ja': 'x'}}},
          ],
        },
        'relationships': const [],
      });
      expect(m.tags, ['Action', 'Romance']);
      expect(m.withCover('u').tags, ['Action', 'Romance']);
      expect(MangaDexSource.seriesOf(m).tags, ['Action', 'Romance']);
    });

    test('Main store is saved, Incognito store is memory only', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      SeriesTagsStore(prefs).put('s\nk', ['A', 'B']);
      expect(SeriesTagsStore(prefs).get('s\nk'), ['A', 'B']);
      SeriesTagsStore().put('s\nk2', ['A']);
      expect(prefs.getString('series_tags_v1'), isNot(contains('k2')));
      expect(SeriesTagsStore().get('s\nk2'), isEmpty);
    });

    test('store drops the oldest past its cap and ignores empty lists', () {
      final s = SeriesTagsStore();
      for (var i = 0; i < 305; i++) {
        s.put('k$i', ['t']);
      }
      s.put('empty', const []);
      expect(s.get('k0'), isEmpty);
      expect(s.get('k304'), ['t']);
      expect(s.get('empty'), isEmpty);
    });

    test('Main sheet, Incognito sheet and Discover preview show chips', () {
      for (final f in [
        'widgets/entry_sheet.dart',
        'screens/incognito_screen.dart',
      ]) {
        expect(File('lib/$f').readAsStringSync(), contains('SeriesTags(entryId: e.id)'));
      }
      expect(File('lib/screens/discover_source_browser.dart').readAsStringSync(),
          contains('GenreChips(series.tags)'));
    });
  });

  group('Incognito preview', () {
    const series = SourceSeries(key: 'abc', title: 'Preview Me');

    test('lives in memory: not in the Incognito list, not on disk', () async {
      final c = await container();
      final src = MangaDexSource(MangaDexService());
      final e = c.read(previewEntryProvider.notifier).start(src, series, EntryType.manhwa);
      expect(isPreviewId(e.id), isTrue);
      expect(e.isPrivate, isTrue); // history / stats / update checks skip it
      expect(c.read(previewEntryProvider)?.id, e.id);
      expect(c.read(readingLinksProvider)[e.id]?.seriesKey, 'abc');
      expect(c.read(privateEntriesProvider), isEmpty);

      // Progress while previewing, then a later write of everything.
      c.read(readingLinksProvider.notifier).saveProgress(
          e.id, const ChapterInfo(key: 'c1', name: 'Ch 1', number: 1),
          page: 3);
      c.read(readingModesProvider.notifier).set(e.id, ReadingMode.values.first);
      final prefs = c.read(sharedPrefsProvider);
      for (final k in prefs.getKeys()) {
        expect('${prefs.get(k)}', isNot(contains(e.id)), reason: k);
      }
      expect(prefs.getString('incognito_saved_v1') ?? '', isNot(contains('Preview Me')));
    });

    test('discard removes the entry, link and mode', () async {
      final c = await container();
      final n = c.read(previewEntryProvider.notifier);
      final e = n.start(MangaDexSource(MangaDexService()), series, EntryType.manhwa);
      n.discard();
      expect(c.read(previewEntryProvider), isNull);
      expect(c.read(readingLinksProvider)[e.id], isNull);
      n.discard(); // twice is fine
    });

    test('starting another preview drops the first', () async {
      final c = await container();
      final n = c.read(previewEntryProvider.notifier);
      final src = MangaDexSource(MangaDexService());
      final a = n.start(src, series, EntryType.manhwa);
      final b = n.start(src, const SourceSeries(key: 'z', title: 'Z'), EntryType.manhwa);
      expect(c.read(readingLinksProvider)[a.id], isNull);
      expect(c.read(readingLinksProvider)[b.id], isNotNull);
    });

    test('save keeps it in Incognito with where you stopped', () async {
      final c = await container();
      final n = c.read(previewEntryProvider.notifier);
      final e = n.start(MangaDexSource(MangaDexService()), series, EntryType.manhwa);
      c.read(readingLinksProvider.notifier).saveProgress(
          e.id, const ChapterInfo(key: 'c1', name: 'Ch 1', number: 1),
          page: 3);
      final saved = (await n.save())!;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(isPreviewId(saved.id), isFalse);
      expect(saved.id, privateEntryId('mangadex', 'abc'));
      expect(c.read(privateEntriesProvider)[saved.id]?.title, 'Preview Me');
      expect(c.read(readingLinksProvider)[saved.id]?.lastPage, 3);
      expect(c.read(readingLinksProvider)[e.id], isNull);
      expect(c.read(previewEntryProvider), isNull);
    });

    test('findEntry-visible wiring: chapters skip disk cache, no stats time', () {
      final r = File('lib/state/reader.dart').readAsStringSync();
      expect(r, contains('if (!isPreviewId(entryId)) {\n        unawaited(ChapterCache.write'));
      expect(File('lib/screens/reader_screen.dart').readAsStringSync(),
          contains('isPreviewId(widget.entryId)'));
    });

    test('Preview button in Incognito and Main Discover sheets', () {
      final d = File('lib/screens/discover_source_browser.dart').readAsStringSync();
      expect("label: const Text('Preview')".allMatches(d), hasLength(2));
      expect(d, contains('main: !incognitoOnly'));
    });
  });
}
