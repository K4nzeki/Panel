import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/app.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/theme.dart';
import 'package:panel/utils/motion.dart';

void main() {
  group('AppTheme', () {
    test('light and dark expose StatusColors, squircles, and tabular digits', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final sc = theme.extension<StatusColors>();
        expect(sc, isNotNull);
        for (final s in EntryStatus.values) {
          expect(sc!.of(s), isNotNull);
        }

        expect(theme.cardTheme.shape, isA<RoundedSuperellipseBorder>());
        expect(theme.bottomSheetTheme.shape, isA<RoundedSuperellipseBorder>());
        expect(theme.dialogTheme.shape, isA<RoundedSuperellipseBorder>());

        const tabular = [FontFeature.tabularFigures()];
        expect(theme.textTheme.displaySmall?.fontFeatures, tabular);
        expect(theme.textTheme.headlineMedium?.fontFeatures, tabular);
        expect(theme.textTheme.headlineSmall?.fontFeatures, tabular);
        expect(theme.textTheme.titleLarge?.fontFeatures, tabular);
        expect(theme.textTheme.labelMedium?.fontFeatures, tabular);
        expect(theme.textTheme.labelSmall?.fontFeatures, tabular);
      }
    });

    test('overlayStyle adapts system icon brightness to theme brightness', () {
      final light = AppTheme.overlayStyle(Brightness.light);
      final dark = AppTheme.overlayStyle(Brightness.dark);
      expect(light.statusBarIconBrightness, Brightness.dark);
      expect(dark.statusBarIconBrightness, Brightness.light);
      expect(light.systemNavigationBarIconBrightness, Brightness.dark);
      expect(dark.systemNavigationBarIconBrightness, Brightness.light);
    });
  });

  group('SpringCurve & PanelScrollPhysics', () {
    test('SpringCurve hits exact 0.0 and 1.0 endpoints without overshoot', () {
      const curve = SpringCurve();
      expect(curve.transform(0.0), 0.0);
      expect(curve.transform(1.0), 1.0);
      final mid = curve.transform(0.5);
      expect(mid, greaterThan(0.5));
      expect(mid, lessThanOrEqualTo(1.0));
    });

    test('PanelScrollPhysics rubberBand damps over-pull and respects reducedMotion',
        () {
      final damped = PanelScrollPhysics.rubberBand(200);
      expect(damped, greaterThan(0));
      expect(damped, lessThan(200));

      const reduced = PanelScrollPhysics(reducedMotion: true);
      final metrics = FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 100,
        pixels: -10,
        viewportDimension: 500,
        axisDirection: AxisDirection.down,
        devicePixelRatio: 1.0,
      );
      // Past the start: pulling further stops, coming back is free.
      expect(reduced.applyPhysicsToUserOffset(metrics, -10), 0.0);
      expect(reduced.applyPhysicsToUserOffset(metrics, 10), 10);
    });

    test('scrolling back from past the end is never slowed or blocked', () {
      FixedScrollMetrics past(double pixels) => FixedScrollMetrics(
            minScrollExtent: 0,
            maxScrollExtent: 100,
            pixels: pixels,
            viewportDimension: 500,
            axisDirection: AxisDirection.down,
            devicePixelRatio: 1.0,
          );
      for (final reducedMotion in [false, true]) {
        final physics = PanelScrollPhysics(reducedMotion: reducedMotion);
        // 150 px past the end; a negative offset moves back towards content.
        expect(physics.applyPhysicsToUserOffset(past(250), -10), -10);
        // In range nothing changes.
        expect(physics.applyPhysicsToUserOffset(past(50), 10), 10);
        expect(physics.applyPhysicsToUserOffset(past(50), -10), -10);
      }
      // Pulling further past the end is resisted (or stopped).
      const normal = PanelScrollPhysics();
      final deeper = normal.applyPhysicsToUserOffset(past(250), 10);
      expect(deeper, greaterThan(0));
      expect(deeper, lessThan(10));
      expect(
          const PanelScrollPhysics(reducedMotion: true)
              .applyPhysicsToUserOffset(past(250), 10),
          0.0);
    });
  });

  group('AppMotion & TactilePress reduced motion', () {
    testWidgets('AppMotion adapts durations and sheets to disableAnimations',
        (tester) async {
      late bool reduced;
      late Duration posDur;
      late Duration fadeDur;
      late AnimationStyle sheet;

      Widget buildProbe(bool disableAnimations) => MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: Builder(builder: (ctx) {
              reduced = AppMotion.reduceMotion(ctx);
              posDur = AppMotion.dur(ctx);
              fadeDur = AppMotion.fadeDur(ctx);
              sheet = AppMotion.sheet(ctx);
              return const SizedBox.shrink();
            }),
          );

      await tester.pumpWidget(buildProbe(false));
      expect(reduced, isFalse);
      expect(posDur, AppMotion.base);
      expect(fadeDur, AppMotion.fast);
      expect(sheet, AppMotion.sheetStyle);

      await tester.pumpWidget(buildProbe(true));
      expect(reduced, isTrue);
      expect(posDur, Duration.zero);
      expect(fadeDur, const Duration(milliseconds: 120));
      expect(sheet, AnimationStyle.noAnimation);
    });

    testWidgets('TactilePress scales on press and switches to opacity under reduced motion',
        (tester) async {
      Widget wrap(bool disableAnimations) => MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: const Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: TactilePress(
                  child: SizedBox(width: 100, height: 48, child: Text('Tap')),
                ),
              ),
            ),
          );

      await tester.pumpWidget(wrap(false));
      final g = await tester.startGesture(tester.getCenter(find.text('Tap')));
      // Frame 1 starts the ticker at elapsed=0; frame 2 advances the spring.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final downTransform = tester.widget<Transform>(find.descendant(
        of: find.byType(TactilePress),
        matching: find.byType(Transform),
      ));
      expect(downTransform.transform.row0[0], lessThan(1.0));
      await g.up();
      await tester.pumpAndSettle();

      await tester.pumpWidget(wrap(true));
      final g2 = await tester.startGesture(tester.getCenter(find.text('Tap')));
      await tester.pump();
      final opacity = tester.widget<Opacity>(find.descendant(
        of: find.byType(TactilePress),
        matching: find.byType(Opacity),
      ));
      expect(opacity.opacity, lessThan(1.0));
      await g2.up();
      await tester.pump();
      final releasedOpacity = tester.widget<Opacity>(find.descendant(
        of: find.byType(TactilePress),
        matching: find.byType(Opacity),
      ));
      expect(releasedOpacity.opacity, 1.0);
    });

    testWidgets('AppScrollBehavior applies PanelScrollPhysics', (tester) async {
      late ScrollPhysics physics;
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(builder: (ctx) {
          physics = const AppScrollBehavior().getScrollPhysics(ctx);
          return const SizedBox.shrink();
        }),
      ));
      expect(physics, isA<PanelScrollPhysics>());
      expect((physics as PanelScrollPhysics).reducedMotion, isTrue);
    });
  });
}
