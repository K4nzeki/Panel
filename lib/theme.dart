// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';

import 'models/entry.dart';

/// Colors and icons for each reading status, light & dark variants.
@immutable
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors(this.colors);

  final Map<EntryStatus, Color> colors;

  Color of(EntryStatus s) => colors[s]!;

  /// Distinct icon per reading status so color is never the sole indicator.
  static IconData iconOf(EntryStatus s) => switch (s) {
    EntryStatus.toRead => Icons.bookmark_border_rounded,
    EntryStatus.reading => Icons.auto_stories_outlined,
    EntryStatus.finished => Icons.check_circle_outline_rounded,
    EntryStatus.dropped => Icons.pause_circle_outline_rounded,
    EntryStatus.cancelled => Icons.cancel_outlined,
  };

  static const light = StatusColors({
    EntryStatus.toRead: Color(0xFF6D28D9),
    EntryStatus.reading: Color(0xFF1D4ED8),
    EntryStatus.finished: Color(0xFF166534),
    EntryStatus.dropped: Color(0xFFB91C1C),
    EntryStatus.cancelled: Color(0xFF475569),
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
      for (final s in EntryStatus.values) s: Color.lerp(of(s), other.of(s), t)!,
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

abstract final class AppRadius {
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 14;
  static const double lg = 18;
  static const double xl = 22;
  static const double sheet = 26;
  static const double pill = 999;
}

abstract final class AppSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Panel Design System
///
/// - **Type scale**: Two primary weights (`w700` display/screen titles, `w600`
///   section/card titles & labels, `w400` body/captions). Numeric roles enable
///   [FontFeature.tabularFigures] via [TabularText].
/// - **Spacing**: Use [AppSpace] exclusively (`4, 8, 12, 16, 24, 32`) with a
///   `16 dp` screen edge margin and `8 dp` rhythm.
/// - **Shape**: Continuous superellipse corners via [AppRadius] (`8, 12, 14,
///   18, 22, 26, 999`).
/// - **Color & Contrast**: Warm amber accent (`primary`) on tinted neutrals;
///   status colors are always paired with [StatusColors.iconOf] or text labels.
///   All text meets WCAG AA (>= 4.5:1) in both themes.
/// - **Elevation**: Tonal surface containers (`surfaceContainerLow` -> `High`)
///   instead of drop shadows; shadows reserved for floating sheets/snackbars.
/// - **Iconography**: Rounded outlined icons by default, filled for active tabs.
/// - **Motion**: Short (150–250 ms) springs via `AppMotion`, reduced when
///   `MediaQuery.disableAnimationsOf` is enabled.
class AppTheme {
  static const _seed = Color(0xFFE0A030); // warm amber, like the web app

  /// System status & navigation bar icon contrast for [brightness].
  static SystemUiOverlayStyle overlayStyle(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    );
  }

  static ThemeData light() => _build(
    ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.light,
    ).copyWith(
      primary: const Color(0xFF9A6208),
      onPrimary: Colors.white,
      secondary: const Color(0xFF475569),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFECEAE4),
      onSecondaryContainer: const Color(0xFF1E242B),
      tertiary: const Color(0xFFB57414),
      onTertiary: Colors.white,
      surface: const Color(0xFFF9F8F5),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFF3F1EC),
      surfaceContainer: const Color(0xFFECEAE3),
      surfaceContainerHigh: const Color(0xFFE4E1D9),
      onSurface: const Color(0xFF141619),
      onSurfaceVariant: const Color(0xFF5D636C),
      outline: const Color(0xFFC9C5BC),
      outlineVariant: const Color(0xFFE3E0D8),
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
      secondary: const Color(0xFF94A3B8),
      onSecondary: const Color(0xFF0F141A),
      secondaryContainer: const Color(0xFF1B2027),
      onSecondaryContainer: const Color(0xFFE2E6EC),
      tertiary: const Color(0xFFF5B54A),
      onTertiary: const Color(0xFF231703),
      surface: const Color(0xFF0A0C0F),
      surfaceContainerLowest: const Color(0xFF07090B),
      surfaceContainerLow: const Color(0xFF12161B),
      surfaceContainer: const Color(0xFF171C22),
      surfaceContainerHigh: const Color(0xFF1F252D),
      onSurface: const Color(0xFFF2F4F7),
      onSurfaceVariant: const Color(0xFF949CA6),
      outline: const Color(0xFF343B46),
      outlineVariant: const Color(0xFF222830),
    ),
    StatusColors.dark,
  );

  static ThemeData _build(ColorScheme scheme, StatusColors status) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      splashFactory: NoSplash.splashFactory,
      materialTapTargetSize: MaterialTapTargetSize.padded, // >= 48 dp hit area
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
    final t = base.textTheme;
    // Optical tracking: negative on display/headers, neutral on body, slightly
    // open on small metadata; tabular figures on every numeric role.
    final text = t.copyWith(
      displaySmall:
          t.displaySmall
              ?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
                height: 1.1,
              )
              .tabular,
      headlineMedium:
          t.headlineMedium
              ?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                height: 1.12,
              )
              .tabular,
      headlineSmall:
          t.headlineSmall
              ?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.35,
                height: 1.18,
              )
              .tabular,
      titleLarge:
          t.titleLarge
              ?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.25,
                height: 1.22,
              )
              .tabular,
      titleMedium: t.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        height: 1.25,
      ),
      titleSmall: t.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.05,
        height: 1.25,
      ),
      bodyMedium: t.bodyMedium?.copyWith(letterSpacing: 0, height: 1.4),
      bodySmall: t.bodySmall?.copyWith(letterSpacing: 0.1, height: 1.35),
      labelLarge: t.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      labelMedium: t.labelMedium?.copyWith(letterSpacing: 0.15).tabular,
      labelSmall: t.labelSmall?.copyWith(letterSpacing: 0.25).tabular,
    );
    final controlRadius = BorderRadius.circular(AppRadius.md);
    final hairline = BorderSide(color: scheme.outlineVariant, width: 1);

    return base.copyWith(
      textTheme: text,
      extensions: [status],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlayStyle(scheme.brightness),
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
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        elevation: 0,
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: 0.14),
        indicatorShape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color:
                states.contains(WidgetState.selected)
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => text.labelSmall?.copyWith(
            fontWeight:
                states.contains(WidgetState.selected)
                    ? FontWeight.w600
                    : FontWeight.w500,
            color:
                states.contains(WidgetState.selected)
                    ? scheme.onSurface
                    : scheme.onSurfaceVariant,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: AppSpace.md,
        ),
        border: OutlineInputBorder(
          borderRadius: controlRadius,
          borderSide: hairline,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: controlRadius,
          borderSide: hairline,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: controlRadius,
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: controlRadius,
          borderSide: BorderSide(color: scheme.error, width: 1.2),
        ),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: hairline,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 50),
          shape: RoundedSuperellipseBorder(borderRadius: controlRadius),
          textStyle: text.labelLarge?.copyWith(fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 50),
          shape: RoundedSuperellipseBorder(borderRadius: controlRadius),
          side: hairline,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          side: hairline,
          selectedBackgroundColor: scheme.primary.withValues(alpha: 0.16),
          selectedForegroundColor: scheme.onSurface,
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        side: hairline,
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primary.withValues(alpha: 0.15),
        labelStyle: text.labelLarge,
        showCheckmark: false,
      ),
      // Shadows only on what floats: sheets, popovers, the FAB, snack bars.
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 6,
        modalElevation: 6,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: hairline,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 44),
          shape: RoundedSuperellipseBorder(borderRadius: controlRadius),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedSuperellipseBorder(borderRadius: controlRadius),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),
    );
  }
}
