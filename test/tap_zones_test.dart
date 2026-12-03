import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/utils/tap_zones.dart';
import 'package:panel/widgets/tap_zone_overlay.dart';

void main() {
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

    testWidgets('TapZoneOverlay respects RTL and reduced motion', (tester) async {
      var dismissed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: TapZoneOverlay(
                visible: true,
                onDismiss: () => dismissed++,
                config: const TapZoneGridConfig(
                  preset: TapZones.sides,
                  isRtl: true,
                ),
              ),
            ),
          ),
        ),
      );

      // Left-and-right with RTL flipped: 3 Next on left, 3 Prev on right.
      expect(find.text('Next'), findsNWidgets(3));
      expect(find.text('Prev'), findsNWidgets(3));
      expect(
        tester.getTopLeft(find.text('Next').first).dx,
        lessThan(tester.getTopLeft(find.text('Prev').first).dx),
      );

      await tester.tapAt(const Offset(50, 50));
      await tester.pump();
      expect(dismissed, 1);
    });
  });
}
