import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;

import 'package:material_ui/material_ui.dart';

import 'models/entry.dart';

/// Colors for each reading status, light & dark variants.
@immutable
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors(this.colors);

  final Map<EntryStatus, Color> colors;

  Color of(EntryStatus s) => colors[s]!;

  static const light = StatusColors({
    EntryStatus.toRead: Color(0xFF8B5CF6),
    EntryStatus.reading: Color(0xFF2563EB),
    EntryStatus.finished: Color(0xFF16A34A),
    EntryStatus.dropped: Color(0xFFDC2626),
    EntryStatus.cancelled: Color(0xFF64748B),
  });

  static const dark = StatusColors({
    EntryStatus.toRead: Color(0xFFA78BFA),
    EntryStatus.reading: Color(0xFF60A5FA),
    EntryStatus.finished: Color(0xFF4ADE80),
    EntryStatus.dropped: Color(0xFFF87171),
    EntryStatus.cancelled: Color(0xFF94A3B8),
  });

  @override
  StatusColors copyWith({Map<EntryStatus, Color>? colors}) =>
      StatusColors(colors ?? this.colors);

  @override
  StatusColors lerp(ThemeExtension<StatusColors>? other, double t) {
    if (other is! StatusColors) return this;
    return StatusColors({
      for (final s in EntryStatus.values)
        s: Color.lerp(of(s), other.of(s), t)!,
    });
  }
}

/// Fixed-width digits, so counters, chapter numbers and stats don't jitter.
extension TabularText on TextStyle {
  TextStyle get tabular =>
      copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

extension ThemeX on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  StatusColors get statusColors => Theme.of(this).extension<StatusColors>()!;
}

class AppTheme {
  static const _seed = Color(0xFFE0A030); // warm amber, like the web app

  static ThemeData light() => _build(
        ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.light,
        ).copyWith(
          primary: const Color(0xFFB7791F),
          onPrimary: Colors.white,
          tertiary: const Color(0xFFB7791F),
          onTertiary: Colors.white,
          surface: const Color(0xFFFBF8F3),
          surfaceContainerLowest: Colors.white,
          surfaceContainerLow: const Color(0xFFF6F1E9),
          surfaceContainer: const Color(0xFFF1EBE1),
          surfaceContainerHigh: const Color(0xFFEBE4D8),
          outlineVariant: const Color(0xFFE4DCCD),
        ),
        StatusColors.light,
      );

  static ThemeData dark() => _build(
        ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.dark,
        ).copyWith(
          primary: const Color(0xFFF5B54A),
          onPrimary: const Color(0xFF231703),
          tertiary: const Color(0xFFF5B54A),
          onTertiary: const Color(0xFF231703),
          surface: const Color(0xFF0B0E11),
          surfaceContainerLowest: const Color(0xFF0B0E11),
          surfaceContainerLow: const Color(0xFF11161A),
          surfaceContainer: const Color(0xFF161C21),
          surfaceContainerHigh: const Color(0xFF1D242B),
          outlineVariant: const Color(0xFF252E37),
        ),
        StatusColors.dark,
      );

  static ThemeData _build(ColorScheme scheme, StatusColors status) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded, // >= 44pt hit area
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
    );
    final t = base.textTheme;
    // Big text tightens, small text opens up a little; digits are tabular
    // wherever a number is the point (stats, badges, counters).
    final text = t.copyWith(
      headlineMedium: t.headlineMedium?.copyWith(
          fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1.15).tabular,
      headlineSmall: t.headlineSmall
          ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3, height: 1.2),
      titleLarge: t.titleLarge?.copyWith(
          fontWeight: FontWeight.w700, letterSpacing: -0.2, height: 1.25).tabular,
      titleMedium: t.titleMedium
          ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.1),
      titleSmall: t.titleSmall
          ?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.05),
      bodyMedium: t.bodyMedium?.copyWith(letterSpacing: 0),
      bodySmall: t.bodySmall?.copyWith(letterSpacing: 0.1),
      labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      labelMedium: t.labelMedium?.copyWith(letterSpacing: 0.2).tabular,
      labelSmall: t.labelSmall?.copyWith(letterSpacing: 0.3).tabular,
    );
    final radius = BorderRadius.circular(16);
    // Shapes are continuous-curvature (superellipse) corners: the curve
    // eases into the straight edge, iOS-style, instead of a circular arc
    // meeting it with a visible jump in curvature.

    return base.copyWith(
      textTheme: text,
      extensions: [status],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: 0.18),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? scheme.primary
                  : scheme.onSurfaceVariant,
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((states) =>
            text.labelSmall?.copyWith(
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w700
                  : FontWeight.w500,
              color: states.contains(WidgetState.selected)
                  ? scheme.onSurface
                  : scheme.onSurfaceVariant,
            )),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainer,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.error, width: 1.2),
        ),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: RoundedSuperellipseBorder(borderRadius: radius),
          textStyle: text.labelLarge?.copyWith(fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: RoundedSuperellipseBorder(borderRadius: radius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primary.withValues(alpha: 0.18),
        labelStyle: text.labelLarge,
        showCheckmark: false,
      ),
      // Shadows only on what floats: sheets, popovers, the FAB, snack bars.
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 8,
        modalElevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.4),
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 44),
          shape: RoundedSuperellipseBorder(borderRadius: radius),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedSuperellipseBorder(borderRadius: radius),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1, thickness: 1),
    );
  }
}
