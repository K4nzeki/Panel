import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/screens/discover_source_browser.dart' show filterGenres;
import 'package:panel/services/extension_repo.dart';
import 'package:panel/state/privacy.dart';
import 'package:panel/state/providers.dart';
import 'package:panel/state/reader.dart';
import 'package:panel/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

Entry entry(String id, String title) => Entry(
      id: id,
      title: title,
      type: EntryType.manhwa,
      status: EntryStatus.reading,
    );

ReadingLink link(String source, String key, String title, {String? url}) =>
    ReadingLink(
      sourceId: source,
      sourceName: source,
      seriesKey: key,
      seriesTitle: title,
      seriesUrl: url,
    );

Extension ext(String name, {ContentRating rating = ContentRating.safe}) =>
    Extension(
      name: name,
      pkg: 'eu.kanade.tachiyomi.extension.en.x',
      apkUrl: '',
      iconUrl: null,
      versionName: '1',
      versionCode: 1,
      libVersion: '1.4',
      rating: rating,
      sources: const [],
      repoUrl: '',
    );

void main() {
  group('genre / tag search', () {
    test('empty query lists everything', () {
      expect(filterGenres('  '), contains('Action'));
      expect(filterGenres(''), contains('Shounen'));
    });

    test('matches names and tags, ignoring case and punctuation', () {
      expect(filterGenres('SLICE'), ['Slice of Life']);
      expect(filterGenres('sci fi'), contains('Sci-Fi'));
      expect(filterGenres('shounen'), contains('Shounen'));
      expect(filterGenres('zzzz'), isEmpty);
    });
  });

  group('duplicate series', () {
    final entries = [entry('a', 'Solo Leveling')];

    test('same title with other case / punctuation', () {
      expect(
          findDuplicateEntry(entries, const {}, title: 'solo-leveling!')?.id,
          'a');
    });

    test('an alternate title matches', () {
      expect(
          findDuplicateEntry(entries, const {},
                  title: 'Na Honjaman Level Up', altTitles: ['Solo Leveling'])
              ?.id,
          'a');
    });

    test('matches the title of the series it is read from', () {
      final links = {'a': link('src1', 'k1', 'Only I Level Up')};
      expect(
          findDuplicateEntry(entries, links, title: 'Only I Level Up')?.id,
          'a');
    });

    test('matches the same series on the same source and by url', () {
      final links = {'a': link('src1', 'k1', 'x', url: 'https://s/1')};
      expect(
          findDuplicateEntry(entries, links,
                  title: 'Different', sourceId: 'src1', seriesKey: 'k1')
              ?.id,
          'a');
      expect(
          findDuplicateEntry(entries, links,
                  title: 'Different', url: 'https://s/1')
              ?.id,
          'a');
    });

    test('a different series is not a duplicate', () {
      final links = {'a': link('src1', 'k1', 'x')};
      expect(
          findDuplicateEntry(entries, links,
              title: 'Tower of God', sourceId: 'src2', seriesKey: 'k9'),
          isNull);
    });
  });

  group('18+ extensions', () {
    test('flag or name', () {
      expect(ext('Plain').isAdult, isFalse);
      expect(ext('Flagged', rating: ContentRating.nsfw).isAdult, isTrue);
      expect(ext('Foo (18+)').isAdult, isTrue);
      expect(ext('Hentai Haven').isAdult, isTrue);
      expect(ext('Madara').isAdult, isFalse);
    });
  });

  group('persisted settings', () {
    Future<ProviderContainer> container(Map<String, Object> initial) async {
      SharedPreferences.setMockInitialValues(initial);
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      return c;
    }

    test('Incognito tab is shown until turned off, and stays off', () async {
      final c = await container({});
      expect(c.read(showIncognitoTabProvider), isTrue);
      await c.read(showIncognitoTabProvider.notifier).set(false);
      final prefs = c.read(sharedPrefsProvider);
      final c2 = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
      addTearDown(c2.dispose);
      expect(c2.read(showIncognitoTabProvider), isFalse);
    });

    test('reader progress bar defaults on and saves', () async {
      final c = await container({});
      expect(c.read(readerProgressBarProvider), isTrue);
      c.read(readerProgressBarProvider.notifier).set(false);
      expect(c.read(sharedPrefsProvider).getBool('reader_progress_bar_v1'),
          isFalse);
    });

    test('no platform auth (not Android): Incognito opens, not locked out',
        () async {
      expect(await BiometricAuth.canAuthenticate(), isFalse);
      expect((await BiometricAuth.authenticate()).unavailable, isTrue);
    });

    test('the 18+ tip stays dismissed', () async {
      final c = await container({});
      expect(c.read(nsfwTipDismissedProvider), isFalse);
      await c.read(nsfwTipDismissedProvider.notifier).dismiss();
      expect(c.read(nsfwTipDismissedProvider), isTrue);
    });

    test('moving a title to Incognito keeps progress and its link', () async {
      final c = await container({});
      final e = entry('a', 'Solo Leveling').copyWith(chapter: 12);
      final l = link('src1', 'k1', 'Solo Leveling');
      final moved = c.read(privateEntriesProvider.notifier).adopt(e, l);
      expect(moved.id, privateEntryId('src1', 'k1'));
      expect(moved.chapter, 12);
      expect(c.read(privateEntriesProvider), contains(moved.id));
    });
  });

  testWidgets('cover grid cells are 2:3 at any width', (tester) async {
    for (final width in [320.0, 411.0, 800.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: CoverGrid(
                itemCount: 4,
                itemBuilder: (_, i) => SizedBox.expand(key: ValueKey('c$i')),
              ),
            ),
          ]),
        ),
      ));
      for (var i = 0; i < 4; i++) {
        final size = tester.getSize(find.byKey(ValueKey('c$i')));
        expect(size.width / size.height, closeTo(kCoverAspect, 0.001));
      }
    }
  });
}
