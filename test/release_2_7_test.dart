import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/services/sources/reader_source.dart';
import 'package:panel/utils/fuzzy.dart';
import 'package:panel/utils/tap_zones.dart';
import 'package:panel/widgets/tap_zone_overlay.dart';

void main() {
  group('FuzzySearch & genre/tag matching', () {
    test('matches titles with typos and case differences', () {
      expect(FuzzySearch.matchesAny('bersrk', ['Berserk']), isTrue);
      expect(FuzzySearch.matchesAny('onepiece', ['One Piece']), isTrue);
      expect(FuzzySearch.matchesAny('slime', ['That Time I Got Reincarnated as a Slime']), isTrue);
      expect(FuzzySearch.matchesAny('xyz123', ['Berserk']), isFalse);
    });

    test('resolves genre/tag queries including typos and shorthand', () {
      expect(FuzzySearch.matchGenreTag('aciton'), 'Action');
      expect(FuzzySearch.matchGenreTag('romnce'), 'Romance');
      expect(FuzzySearch.matchGenreTag('sol'), 'Slice of Life');
      expect(FuzzySearch.matchGenreTag('doujin'), 'Doujinshi');
      expect(FuzzySearch.matchGenreTag('scifi'), 'Sci-Fi');
    });
  });

  group('BrowseSort & reading mode defaults', () {
    test('BrowseSort defaults to Latest first', () {
      expect(BrowseSort.values.first, BrowseSort.latest);
      expect(BrowseSort.latest.label, 'Latest');
    });

    test('doujinshi and artist categories default to Right-to-Left', () {
      expect(defaultReadingMode('Doujinshi'), ReadingMode.pagedRtl);
      expect(defaultReadingMode(null, sourceName: 'ArtistCG Gallery'),
          ReadingMode.pagedRtl);
      expect(defaultReadingMode(null, tags: ['Doujin']), ReadingMode.pagedRtl);
      expect(defaultReadingMode('Comic'), ReadingMode.pagedLtr);
      expect(defaultReadingMode('Manhwa'), ReadingMode.longStrip);
    });
  });

  group('3x3 Tapping Guide Overlay', () {
    test('default 3x3 grid maps Next, Prev, and Neutral cells', () {
      const cfg = TapZoneGridConfig();
      // Left column: top & middle = next, bottom = none
      expect(cfg.actionForCell(0, 0), ZoneAction.next);
      expect(cfg.actionForCell(1, 0), ZoneAction.next);
      expect(cfg.actionForCell(2, 0), ZoneAction.none);
      // Center column: top & middle = none, bottom = prev
      expect(cfg.actionForCell(0, 1), ZoneAction.none);
      expect(cfg.actionForCell(1, 1), ZoneAction.none);
      expect(cfg.actionForCell(2, 1), ZoneAction.prev);
      // Right column: top, middle & bottom = next
      expect(cfg.actionForCell(0, 2), ZoneAction.next);
      expect(cfg.actionForCell(1, 2), ZoneAction.next);
      expect(cfg.actionForCell(2, 2), ZoneAction.next);
    });

    test('edges preset marks both side columns Next', () {
      const cfg = TapZoneGridConfig(preset: TapZones.edges);
      for (var row = 0; row < 3; row++) {
        expect(cfg.actionForCell(row, 0), ZoneAction.next);
        expect(cfg.actionForCell(row, 1), ZoneAction.none);
        expect(cfg.actionForCell(row, 2), ZoneAction.next);
      }
    });

    testWidgets('TapZoneOverlay renders Next/Prev labels and intercepts dismiss tap',
        (tester) async {
      var dismissed = 0;
      var underlyingTapped = 0;
      var visible = true;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: () => underlyingTapped++,
                      child: const ColoredBox(color: Colors.black),
                    ),
                  ),
                  Positioned.fill(
                    child: TapZoneOverlay(
                      visible: visible,
                      onDismiss: () {
                        dismissed++;
                        setState(() => visible = false);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Next'), findsNWidgets(5));
      expect(find.text('Prev'), findsOneWidget);

      await tester.tapAt(const Offset(100, 100));
      await tester.pumpAndSettle();

      expect(dismissed, 1);
      expect(underlyingTapped, 0);
    });
  });

  group('Reread accounting on reset to 0', () {
    test('withChapterAccounting banks chapters when reread increments on reset', () {
      const before = Entry(
        id: '1',
        title: 'Test',
        type: EntryType.manga,
        status: EntryStatus.finished,
        chapter: 50,
        reread: 0,
      );
      final after = before.copyWith(
        chapter: 0,
        reread: 1,
        status: EntryStatus.reading,
      );
      final accounted = withChapterAccounting(before, after);
      expect(accounted.chaptersBanked, 50);
      expect(accounted.chaptersCounted, 50);
    });
  });
}
