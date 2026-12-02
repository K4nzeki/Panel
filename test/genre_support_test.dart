import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/screens/discover_source_browser.dart';
import 'package:panel/services/sources/reader_source.dart';
import 'package:panel/utils/metadata_filter.dart';

/// A source with a genre filter, one without (a plain list), and how a
/// mixed Discover treats them with and without a genre.
class _Src implements BrowsableSource {
  _Src(this.supportsGenre);
  final bool supportsGenre;
  final calls = <(String query, String? genre)>[];

  @override
  Future<BrowsePage> browse({
    BrowseSort sort = BrowseSort.latest,
    String query = '',
    String? genre,
    int page = 1,
  }) async {
    calls.add((query, genre));
    return BrowsePage(const [SourceSeries(key: 'k', title: 'T')],
        genreApplied: genre == null || supportsGenre);
  }
}

// browseFiltered needs a ReaderSource; only BrowsableSource is used there.
class _Reader extends _Src implements ReaderSource {
  _Reader(super.supports);
  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  final action = MetadataFilter.parse(tags: 'Action');
  final twoTags = MetadataFilter.parse(tags: 'Action, Drama');
  final excludeOnly = MetadataFilter.parse(tags: '-Ecchi');

  Future<BrowsePage> run(bool supports, MetadataFilter f) => browseFiltered(
      _Reader(supports),
      sort: BrowseSort.latest,
      query: '',
      filter: f,
      page: 1);

  group('which sources are left out', () {
    test('no tags: nobody is left out', () async {
      for (final supports in [true, false]) {
        final p = await run(supports, MetadataFilter.empty);
        expect(dropsForTags(MetadataFilter.empty, p), isFalse);
      }
    });

    test('a genre: only the source without a genre filter is left out', () async {
      expect(dropsForTags(action, await run(true, action)), isFalse);
      expect(dropsForTags(action, await run(false, action)), isTrue);
    });

    test('more tags than a genre filter takes: kept, with a note', () async {
      final p = await run(true, twoTags);
      expect(dropsForTags(twoTags, p), isFalse);
      expect(p.unsupported, contains('Tags'));
    });

    test('only excluded tags: a plain list can’t honour them', () async {
      expect(dropsForTags(excludeOnly, await run(false, excludeOnly)), isTrue);
    });

    test('a non-tag filter alone never leaves a source out', () async {
      final f = MetadataFilter.parse(artists: 'Someone');
      expect(dropsForTags(f, await run(false, f)), isFalse);
    });
  });

  group('searching left-out sources by the genre name', () {
    test('first tag plus what was typed', () {
      expect(genreNameQuery(action, ''), 'Action');
      expect(genreNameQuery(twoTags, ' isekai '), 'Action isekai');
    });

    test('nothing to search for with only excluded tags or none', () {
      expect(genreNameQuery(excludeOnly, 'x'), isNull);
      expect(genreNameQuery(MetadataFilter.empty, 'x'), isNull);
    });

    test('a plain source is queried by name, a filtering one by genre', () async {
      final plain = _Src(false), filtering = _Src(true);
      await plain.browse(query: genreNameQuery(action, '')!);
      await filtering.browse(genre: 'Action');
      expect(plain.calls.single, ('Action', null));
      expect(filtering.calls.single, ('', 'Action'));
    });
  });

  group('copy', () {
    test('mixed: left-out sources named once, with a plain reason', () {
      final n = browseNotes(noGenre: ['NHentai.to', 'Milftoon', 'Milftoon']);
      expect(n.single,
          'NHentai.to, Milftoon can’t filter by genre, so they are left out of this list.');
    });

    test('one source reads in the singular', () {
      expect(browseNotes(noGenre: ['A']).single, contains('A can’t filter'));
      expect(browseNotes(noGenre: ['A']).single, contains('it is left out'));
    });

    test('after "search by name" the note says so, not "left out"', () {
      final n = browseNotes(byName: ['A', 'B'], tag: 'Action');
      expect(n.single, contains('showing their title matches for “Action”'));
      expect(n.single, isNot(contains('left out')));
    });

    test('language-hidden stays separate from unsupported', () {
      final n = browseNotes(
          noGenre: ['A'],
          languageHidden: ['B'],
          language: 'en',
          wantsTags: true);
      expect(n, hasLength(2));
    });

    test('no genre: no genre notes at all', () {
      expect(browseNotes(), isEmpty);
    });
  });

  group('Discover wiring (Main and Incognito share it)', () {
    final src =
        File('lib/screens/discover_source_browser.dart').readAsStringSync();

    test('offers Search them by name and Clear genre, also when empty', () {
      expect(src, contains("'Search them by name'"));
      expect(src, contains("'Leave them out'"));
      expect(src, contains("'Clear genre'"));
      expect(src, contains('No source here can filter by genre'));
      expect(src, contains('action: _genreActions()'));
    });

    test('the choice resets when the filter changes', () {
      expect('_resetGenreFallback();'.allMatches(src).length, 3);
    });

    test('clearing the genre keeps the other filters', () {
      final f = MetadataFilter.parse(tags: 'Action, -Ecchi', artists: 'X')
          .copyWith(tags: const [], excludeTags: const []);
      expect(f.tags, isEmpty);
      expect(f.excludeTags, isEmpty);
      expect(f.artists, ['X']);
    });

    test('Main and Incognito use the same browser', () {
      for (final f in ['discover_screen', 'incognito_screen']) {
        expect(File('lib/screens/$f.dart').readAsStringSync(),
            contains('SourceBrowser('));
      }
    });
  });
}
