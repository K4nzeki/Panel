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
        EntryStatus.toRead => CupertinoIcons.bookmark,
        EntryStatus.reading => CupertinoIcons.book,
        EntryStatus.finished => CupertinoIcons.checkmark_circle,
        EntryStatus.dropped => CupertinoIcons.pause_circle,
        EntryStatus.cancelled => CupertinoIcons.xmark_circle,
      };

  static const light = StatusColors({
    EntryStatus.toRead: Color(0xFF3634A3),
    EntryStatus.reading: Color(0xFF005FCC),
    EntryStatus.finished: Color(0xFF1F7A36),
    EntryStatus.dropped: Color(0xFFD70015),
    EntryStatus.cancelled: Color(0xFF636366),
  });

  static const dark = StatusColors({
    EntryStatus.toRead: Color(0xFFA8A7FF),
    EntryStatus.reading: Color(0xFF0A84FF),
    EntryStatus.finished: Color(0xFF30D158),
    EntryStatus.dropped: Color(0xFFFF453A),
    EntryStatus.cancelled: Color(0xFF98989D),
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
  static const double sm = 10;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double sheet = 24;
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

/// Panel Design System (iOS 17/18 Style)
class AppTheme {
  static const _iosBlue = Color(0xFF007AFF);
  static const _iosBlueText = Color(0xFF0062CC);
  static const _iosDarkBlue = Color(0xFF0A84FF);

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
        const ColorScheme.light(
          primary: _iosBlueText,
          onPrimary: Colors.white,
          secondary: _iosBlueText,
          onSecondary: Colors.white,
          tertiary: _iosBlue,
          onTertiary: Colors.white,
          surface: Color(0xFFF2F2F7),
          surfaceContainerLowest: Color(0xFFFFFFFF),
          surfaceContainerLow: Color(0xFFFFFFFF),
          surfaceContainer: Color(0xFFE5E5EA),
          surfaceContainerHigh: Color(0xFFE5E5EA),
          onSurface: Color(0xFF000000),
          onSurfaceVariant: Color(0x993C3C43), // #3C3C43 @ 60%
          outline: Color(0xFF8E8E93),
          outlineVariant: Color(0x4A3C3C43), // #3C3C43 @ 29%
          error: Color(0xFFD70015),
          onError: Colors.white,
        ),
        StatusColors.light,
      );

  static ThemeData dark() => _build(
        const ColorScheme.dark(
          primary: _iosDarkBlue,
          onPrimary: Colors.black,
          secondary: _iosDarkBlue,
          onSecondary: Colors.black,
          tertiary: _iosDarkBlue,
          onTertiary: Colors.black,
          surface: Color(0xFF000000),
          surfaceContainerLowest: Color(0xFF000000),
          surfaceContainerLow: Color(0xFF1C1C1E),
          surfaceContainer: Color(0xFF2C2C2E),
          surfaceContainerHigh: Color(0xFF3A3A3C),
          onSurface: Color(0xFFFFFFFF),
          onSurfaceVariant: Color(0x99EBEBF5), // #EBEBF5 @ 60%
          outline: Color(0xFF8E8E93),
          outlineVariant: Color(0xA6545458), // #545458 @ 65%
          error: Color(0xFFFF453A),
          onError: Colors.black,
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
      materialTapTargetSize: MaterialTapTargetSize.padded,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
    final t = base.textTheme;
    final text = t.copyWith(
      displaySmall: t.displaySmall
          ?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            height: 1.1,
          )
          .tabular,
      headlineMedium: t.headlineMedium
          ?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
            height: 1.12,
          )
          .tabular,
      headlineSmall: t.headlineSmall
          ?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.35,
            height: 1.18,
          )
          .tabular,
      titleLarge: t.titleLarge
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
    final hairline = BorderSide(color: scheme.outlineVariant, width: 0.5);

    return base.copyWith(
      textTheme: text,
      extensions: [status],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlayStyle(scheme.brightness),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: text.titleLarge?.copyWith(
          color: scheme.onSurface,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: scheme.brightness == Brightness.dark ? 0 : 0.5,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 60,
        elevation: 0,
        backgroundColor: scheme.surface.withValues(alpha: 0.8),
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
            size: 25,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => text.labelSmall?.copyWith(
            fontSize: 10,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.brightness == Brightness.dark
            ? const Color(0x3DEBEBF5) // @ 24%
            : const Color(0x1F767680), // @ 12%
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: AppSpace.md,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide.none,
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide(color: scheme.error, width: 1.2),
        ),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: hairline,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 50),
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(AppRadius.md)),
          textStyle: text.labelLarge?.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 44),
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(AppRadius.md)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 0,
        modalElevation: 0,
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
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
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
        elevation: 0,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 0.5,
      ),
    );
  }
}
