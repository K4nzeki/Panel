import 'package:flutter_test/flutter_test.dart';
import 'package:panel/screens/discover_source_browser.dart' show filterGenres;
import 'package:panel/services/sources/apk_source.dart';
import 'package:panel/services/sources/reader_source.dart';
import 'package:panel/utils/fuzzy.dart';
import 'package:panel/utils/genre_index.dart';

Map<Object?, Object?> _tri(String n) => {'type': 'tristate', 'name': n, 'state': 0};

void main() {
  final filters = <Map<Object?, Object?>>[
    {'type': 'header', 'name': 'Filters'},
    {
      'type': 'group',
      'name': 'Genres',
      'filters': [_tri('Action'), _tri('MILF'), _tri('Ecchi')],
    },
    {
      'type': 'group',
      'name': 'Status',
      'filters': [
        {'type': 'checkbox', 'name': 'Ongoing', 'state': false}
      ],
    },
    {
      'type': 'group',
      'name': 'More',
      'filters': [
        {
          'type': 'group',
          'name': 'Fetish',
          'filters': [_tri('Netorare')],
        },
      ],
    },
    {
      'type': 'select',
      'name': 'Tag',
      'values': ['Any', 'Office', 'Teacher'],
      'state': 0,
    },
  ];

  group('tags offered by a source', () {
    test('every group / nested / select tag is listed, status is not', () {
      final names = ApkSource.genreNames(filters);
      expect(names,
          containsAll(['Action', 'MILF', 'Ecchi', 'Netorare', 'Office', 'Teacher']));
      expect(names, isNot(contains('Ongoing')));
      expect(names, isNot(contains('Any')));
    });

    test('does not cap a long tag list', () {
      final many = [
        {
          'type': 'group',
          'name': 'Genres',
          'filters': [for (var i = 0; i < 400; i++) _tri('Tag $i')],
        }
      ];
      expect(ApkSource.genreNames(many), hasLength(400));
    });

    test('picking MILF ticks that tristate (include = 1)', () {
      final st = ApkSource.filterStates(filters, genre: 'milf');
      expect(st.genre, isTrue);
      expect(st.states[1], [null, 1, null]);
      expect(st.states[0], isNull);
    });

    test('a tag inside a nested group is applied through the nesting', () {
      final st = ApkSource.filterStates(filters, genre: 'Netorare');
      expect(st.genre, isTrue);
      expect(st.states[3], [
        [1]
      ]);
    });

    test('a tag from a Tag select picks its option', () {
      final st = ApkSource.filterStates(filters, genre: 'Teacher');
      expect(st.genre, isTrue);
      expect(st.states[4], 2);
    });
  });

  group('the genre picker', () {
    test('built-in list has no MILF; a source that offers it adds it', () {
      expect(filterGenres('milf'), isEmpty);
      expect(filterGenres('milf', extra: ['MILF', 'Action']), ['MILF']);
      expect(filterGenres('', extra: ['MILF']), contains('MILF'));
      expect(filterGenres('', extra: ['MILF']), contains('Action'));
    });

    test('repeats are dropped by name, ignoring case and punctuation', () {
      final all = mergeGenres(['Sci-Fi', 'Action'], ['sci fi', 'ACTION', 'Zed']);
      expect(all, ['Sci-Fi', 'Action', 'Zed']);
    });

    test('tag names from a search resolve exactly, never by typo', () {
      expect(FuzzySearch.matchGenreTag('milf', extra: ['MILF']), 'MILF');
      expect(FuzzySearch.matchGenreTag('milk', extra: ['MILF']), isNull);
      expect(FuzzySearch.matchGenreTag('aciton', extra: ['MILF']), 'Action');
    });
  });

  group('GenreIndex (Normal and Incognito share it)', () {
    int ci(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

    test('everything is A–Z ignoring case, built-in and source tags mixed', () {
      final names = GenreIndex(['zeta', 'Apple', 'MILF', 'banana']).names;
      expect([...names]..sort(ci), names);
      expect(names.indexOf('Apple'), lessThan(names.indexOf('banana')));
      expect(names.indexOf('Shounen'), lessThan(names.indexOf('zeta')));
    });

    test('search results stay A–Z', () {
      final r = GenreIndex(['Love Comedy', 'Black Comedy']).search('comedy');
      expect(r, ['Black Comedy', 'Comedy', 'Love Comedy']);
    });

    test('smart search: part, punctuation, word order, shorthand, typo', () {
      final i = GenreIndex();
      expect(i.search('sci'), contains('Sci-Fi'));
      expect(i.search('sci fi'), contains('Sci-Fi'));
      expect(i.search('life slice'), ['Slice of Life']);
      expect(i.search('sol'), contains('Slice of Life'));
      expect(i.search('yuri'), contains("Girls' Love"));
      expect(i.search('aciton'), contains('Action'));
      expect(i.search('zzzz'), isEmpty);
    });

    test('source tags match by name, never by typo', () {
      final i = GenreIndex(['MILF']);
      expect(i.search('milf'), ['MILF']);
      expect(i.search('milk'), isEmpty);
    });

    test('has() ignores case and punctuation; repeats collapse', () {
      final i = GenreIndex(['sci fi', 'ACTION']);
      expect(i.has('SCI-FI'), isTrue);
      expect(i.has('nope'), isFalse);
      expect(i.names.where((n) => genreKey(n) == 'scifi'), hasLength(1));
    });

    test('same input, same output; no state shared between indexes', () {
      final main = GenreIndex(['Main Only']);
      final incognito = GenreIndex(['Secret']);
      expect(main.search('secret'), isEmpty);
      expect(incognito.search('main only'), isEmpty);
      expect(GenreIndex(['Secret']).names, incognito.names);
      expect(filterGenres('secret'), isEmpty);
    });

    test('a long source list stays fast', () {
      final many = [for (var i = 0; i < 5000; i++) 'Tag $i'];
      final idx = GenreIndex(many);
      final sw = Stopwatch()..start();
      for (var n = 0; n < 20; n++) {
        idx.search('tag 49');
      }
      expect(sw.elapsedMilliseconds, lessThan(1500));
      expect(idx.search('tag 4999'), ['Tag 4999']);
    });
  });
}
