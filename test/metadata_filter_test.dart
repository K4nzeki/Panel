import 'package:flutter_test/flutter_test.dart';
import 'package:panel/services/sources/apk_source.dart';
import 'package:panel/utils/metadata_filter.dart';

Map<Object?, Object?> _tri(String n) => {'type': 'tristate', 'name': n, 'state': 0};

void main() {
  group('NumberFilter.parse', () {
    test('operators and plain numbers', () {
      expect(NumberFilter.parse('>2024'), const NumberFilter(CompareOp.gt, 2024));
      expect(NumberFilter.parse('<20'), const NumberFilter(CompareOp.lt, 20));
      expect(NumberFilter.parse('>=5'), const NumberFilter(CompareOp.gte, 5));
      expect(NumberFilter.parse('<=5'), const NumberFilter(CompareOp.lte, 5));
      expect(NumberFilter.parse('=7'), const NumberFilter(CompareOp.eq, 7));
      expect(NumberFilter.parse('2020'), const NumberFilter(CompareOp.eq, 2020));
    });

    test('spaces and the example\'s parentheses are fine', () {
      expect(NumberFilter.parse('(>2024)'), const NumberFilter(CompareOp.gt, 2024));
      expect(NumberFilter.parse(' > 20 '), const NumberFilter(CompareOp.gt, 20));
    });

    test('empty or nonsense is null', () {
      for (final s in ['', '  ', 'abc', '>', '>>5', '5-6', '1.5', '-3']) {
        expect(NumberFilter.parse(s), isNull, reason: s);
      }
    });

    test('matches', () {
      expect(NumberFilter.parse('>2024')!.matches(2025), isTrue);
      expect(NumberFilter.parse('>2024')!.matches(2024), isFalse);
      expect(NumberFilter.parse('<=20')!.matches(20), isTrue);
      expect(NumberFilter.parse('=7')!.matches(8), isFalse);
      expect(NumberFilter.parse('>=5')!.text, '>=5');
      expect(NumberFilter.parse('9')!.text, '9');
    });
  });

  group('MetadataFilter.parse', () {
    test('commas are trimmed, blanks and repeats dropped', () {
      expect(splitTokens(' a, b ,, A,c '), ['a', 'b', 'c']);
    });

    test('Tags: dash excludes, others include', () {
      final f = MetadataFilter.parse(tags: 'action, -ecchi , romance,-, - ');
      expect(f.tags, ['action', 'romance']);
      expect(f.excludeTags, ['ecchi']);
      expect(f.tagsText, 'action, romance, -ecchi');
    });

    test('a tag both included and excluded is only excluded', () {
      final f = MetadataFilter.parse(tags: 'Action, -action');
      expect(f.tags, isEmpty);
      expect(f.excludeTags, ['action']);
    });

    test('the dash is plain text outside Tags', () {
      final f = MetadataFilter.parse(artists: '-x, y');
      expect(f.artists, ['-x', 'y']);
    });

    test('empty and counts', () {
      expect(MetadataFilter.parse().isEmpty, isTrue);
      final f = MetadataFilter.parse(tags: 'a', uploaded: '>2024', pages: 'x');
      expect(f.pages, isNull); // not understood: ignored
      expect(f.activeCount, 2);
      expect(f.signature, isNot(MetadataFilter.empty.signature));
    });

    test('withTag adds once and never over an exclusion', () {
      final f = MetadataFilter.parse(tags: 'a, -b');
      expect(f.withTag('A').tags, ['a']);
      expect(f.withTag('b').tags, ['a']);
      expect(f.withTag('c').tags, ['a', 'c']);
    });
  });

  group('MetadataFilter.matches', () {
    final f = MetadataFilter.parse(
        tags: 'action, -ecchi', artists: 'kubo', uploaded: '>2024', pages: '<=40');

    test('all tags in, no excluded one', () {
      expect(f.matches(const SeriesMeta(tags: {'Action', 'Drama'})), isTrue);
      expect(f.matches(const SeriesMeta(tags: {'Action', 'Ecchi'})), isFalse);
      expect(f.matches(const SeriesMeta(tags: {'Drama'})), isFalse);
    });

    test('artists match part of a name, ignoring case and punctuation', () {
      expect(f.matches(const SeriesMeta(artists: {'Tite Kubo'})), isTrue);
      expect(f.matches(const SeriesMeta(artists: {'Oda'})), isFalse);
    });

    test('year and pages compare', () {
      expect(f.matches(const SeriesMeta(uploadedYear: 2025)), isTrue);
      expect(f.matches(const SeriesMeta(uploadedYear: 2020)), isFalse);
      expect(f.matches(const SeriesMeta(pages: 40)), isTrue);
      expect(f.matches(const SeriesMeta(pages: 41)), isFalse);
    });

    test('a source that exposes nothing is not filtered out', () {
      expect(f.matches(const SeriesMeta()), isTrue);
      expect(MetadataFilter.empty.matches(const SeriesMeta(tags: {'x'})), isTrue);
    });

    test('types match by label', () {
      final t = MetadataFilter.parse(types: ['Manhwa']);
      expect(t.matches(const SeriesMeta(type: 'manhwa')), isTrue);
      expect(t.matches(const SeriesMeta(type: 'Manga')), isFalse);
      expect(t.matches(const SeriesMeta()), isTrue);
    });
  });

  group('applying the filter to an extension', () {
    final filters = <Map<Object?, Object?>>[
      {
        'type': 'group',
        'name': 'Genres',
        'filters': [_tri('Action'), _tri('Ecchi'), {'type': 'checkbox', 'name': 'Harem', 'state': false}],
      },
      {'type': 'text', 'name': 'Artist', 'state': ''},
      {'type': 'text', 'name': 'Year', 'state': ''},
      {'type': 'select', 'name': 'Type', 'values': ['Any', 'Manga', 'Manhwa'], 'state': 0},
    ];

    test('includes tick, excludes cross, text and type are set', () {
      final f = MetadataFilter.parse(
          tags: 'action, -ecchi',
          artists: 'kubo, oda',
          uploaded: '>2024',
          types: ['Manhwa']);
      final r = ApkSource.metadataStates(filters, f);
      expect(r.states[0], [1, 2, null]);
      expect(r.states[1], 'kubo, oda');
      expect(r.states[2], '>2024');
      expect(r.states[3], 2);
      expect(r.unsupported, isEmpty);
      expect(r.applied, isTrue);
    });

    test('a checkbox can include but not exclude', () {
      final inc = ApkSource.metadataStates(
          filters, MetadataFilter.parse(tags: 'harem'));
      expect(inc.states[0], [null, null, true]);
      final exc = ApkSource.metadataStates(
          filters, MetadataFilter.parse(tags: '-harem'));
      expect(exc.unsupported, contains('Tags'));
    });

    test('what the source has no control for is reported', () {
      final r = ApkSource.metadataStates(
          filters, MetadataFilter.parse(circles: 'x', pages: '>20', tags: 'nope'));
      expect(r.unsupported, {'Circles', 'Pages', 'Tags'});
      expect(r.applied, isFalse);
    });

    test('a tag-only source takes included tags in its Tags text box', () {
      final tagOnly = <Map<Object?, Object?>>[
        {'type': 'text', 'name': 'Artist', 'state': ''},
        {'type': 'text', 'name': 'Tags', 'state': ''},
      ];
      final r = ApkSource.metadataStates(
          tagOnly, MetadataFilter.parse(tags: 'milf, big breasts, -ntr'));
      expect(r.states[1], 'milf, big breasts');
      expect(r.states[0], isNull);
      expect(r.applied, isTrue);
      expect(r.unsupported, contains('Tags')); // the exclude is still reported
      final one = ApkSource.filterStates(tagOnly, genre: 'Milf');
      expect(one.genre, isTrue);
      expect(one.states[1], 'Milf');
    });

    test('a text box that is not for tags is left alone', () {
      final r = ApkSource.metadataStates(
          [{'type': 'text', 'name': 'Artist', 'state': ''}],
          MetadataFilter.parse(tags: 'milf'));
      expect(r.applied, isFalse);
      expect(r.unsupported, contains('Tags'));
    });

    test('nested groups are searched', () {
      final nested = <Map<Object?, Object?>>[
        {
          'type': 'group',
          'name': 'More',
          'filters': [
            {'type': 'group', 'name': 'Fetish', 'filters': [_tri('Netorare')]},
          ],
        },
      ];
      final r = ApkSource.metadataStates(
          nested, MetadataFilter.parse(tags: '-netorare'));
      expect(r.states[0], [
        [2]
      ]);
    });
  });

  group('Tags field typing helpers', () {
    test('activeTagToken is the tag after the last comma, dash dropped', () {
      expect(activeTagToken(''), '');
      expect(activeTagToken('act'), 'act');
      expect(activeTagToken('action, -ec'), 'ec');
      expect(activeTagToken('action, '), '');
    });

    test('completeTagToken replaces it, keeps the dash, ends ready for more', () {
      expect(completeTagToken('act', 'Action'), 'Action, ');
      expect(completeTagToken('Action, ro', 'Romance'), 'Action, Romance, ');
      expect(completeTagToken('action, -ec', 'Ecchi'), 'action, -Ecchi, ');
      final f = MetadataFilter.parse(tags: completeTagToken('action, -ec', 'Ecchi'));
      expect(f.tags, ['action']);
      expect(f.excludeTags, ['Ecchi']);
    });
  });
}
