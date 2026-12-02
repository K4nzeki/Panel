import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/screens/discover_source_browser.dart';
import 'package:panel/services/sources/reader_source.dart' show BrowseSort;
import 'package:panel/state/language_filter.dart';
import 'package:panel/theme.dart';
import 'package:panel/utils/metadata_filter.dart';
import 'package:panel/widgets/metadata_filter_sheet.dart';

/// Genre + Filters merged into one sheet, language-hidden sources named
/// apart from "can't filter by genre", and Main / Incognito sharing both.
void main() {
  group('uniqueNames', () {
    test('lists each name once, first spelling and order kept', () {
      expect(uniqueNames(['A', 'B', 'A', ' B ', '']), ['A', 'B']);
    });
  });

  group('browseNotes', () {
    test('de-duplicates left-out sources', () {
      expect(browseNotes(noGenre: ['Comick', 'Comick', 'Mangago']),
          ['Comick, Mangago can’t filter by genre, so they are left out of this list.']);
    });

    test('language-hidden sources never read as "can’t filter by genre"', () {
      final n = browseNotes(
          languageHidden: ['MangaPlus', 'MangaPlus'],
          language: 'en',
          wantsTags: true);
      expect(n, hasLength(1));
      expect(n.single, contains('language filter'));
      expect(n.single, contains('MangaPlus'));
      expect(n.single, isNot(contains('genre')));
      expect('MangaPlus'.allMatches(n.single), hasLength(1));
    });

    test('both notes are separate lines when both apply', () {
      final n = browseNotes(
          noGenre: ['A'], languageHidden: ['B'], language: 'en', wantsTags: true);
      expect(n, hasLength(2));
      expect(n.where((x) => x.contains('genre')).single, contains('A'));
      expect(n.where((x) => x.contains('language')).single, contains('B'));
    });

    test('language note stays quiet without a tag filter', () {
      expect(browseNotes(languageHidden: ['B'], language: 'en'), isEmpty);
    });

    test('partial and failed notes are kept', () {
      expect(
          browseNotes(partial: {
            'X': {'Pages'}
          }, failed: ['Y', 'Y']),
          ['X can’t filter by Pages.', 'Couldn’t load: Y.']);
    });
  });

  group('splitByLanguage', () {
    final langs = ['en', 'ja', 'all', '', 'en'];
    test('null filter shows everything', () {
      final r = splitByLanguage(langs, null, (s) => s);
      expect(r.shown, langs);
      expect(r.hidden, isEmpty);
    });
    test('keeps matching and multi-language; hides other and untagged', () {
      final r = splitByLanguage(langs, 'en', (s) => s);
      expect(r.shown, ['en', 'all', 'en']);
      expect(r.hidden, ['ja', '']);
    });
  });

  group('merged Genre + Filters', () {
    test('a genre is just an included tag, counted once in Filters', () {
      final f = MetadataFilter.parse(tags: 'Action, Romance, -Ecchi');
      expect(f.tags, ['Action', 'Romance']);
      expect(f.excludeTags, ['Ecchi']);
      expect(f.activeCount, 1);
      expect(MetadataFilter.parse(tags: 'Action', pages: '>20').activeCount, 2);
    });

    testWidgets('the sheet offers genres and tags in one field', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showMetadataFilterSheet(ctx,
                filter: MetadataFilter.parse(tags: 'Action'),
                sort: BrowseSort.latest),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Genres & tags'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Action'), findsOneWidget);
    });

    final browser =
        File('lib/screens/discover_source_browser.dart').readAsStringSync();
    test('no separate Genre chip, picker or state is left', () {
      expect(browser, isNot(contains("'Genre'")));
      expect(browser, isNot(contains('_pickGenre')));
      expect(browser, isNot(contains('_GenreSheet')));
      expect(browser, isNot(contains('String? _genre')));
      expect("'Filters'".allMatches(browser), hasLength(1));
    });
  });

  group('Main and Incognito share the same flow', () {
    final main = File('lib/screens/discover_screen.dart').readAsStringSync();
    final inc = File('lib/screens/incognito_screen.dart').readAsStringSync();
    for (final (name, src) in [('Discover', main), ('Incognito', inc)]) {
      test('$name applies the language filter and reports what it hid', () {
        expect(src, contains('splitByLanguage('));
        expect(src, contains('contentLanguageProvider'));
        expect(src, contains('languageHidden: split.hidden'));
        expect(src, contains('SourceBrowser('));
      });
    }
    test('only Incognito sets incognitoMode', () {
      expect(inc, contains('incognitoMode: true'));
      expect(main, isNot(contains('incognitoMode: true')));
    });
  });
}
