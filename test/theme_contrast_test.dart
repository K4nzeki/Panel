import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/theme.dart';

void main() {
  final themes = {'light': AppTheme.light(), 'dark': AppTheme.dark()};

  for (final entry in themes.entries) {
    final name = entry.key;
    final theme = entry.value;
    final scheme = theme.colorScheme;
    final statuses = theme.extension<StatusColors>()!;

    group('$name theme contrast', () {
      test('surface text meets WCAG AA', () {
        for (final foreground in [scheme.onSurface, scheme.onSurfaceVariant]) {
          for (final background in [
            scheme.surface,
            scheme.surfaceContainerLow,
          ]) {
            expect(
              _contrastRatio(foreground, background),
              greaterThanOrEqualTo(4.5),
              reason: 'Text $foreground on $background should meet 4.5:1.',
            );
          }
        }
      });

      test('primary text and button label meet WCAG AA', () {
        for (final background in [scheme.surface, scheme.surfaceContainerLow]) {
          expect(
            _contrastRatio(scheme.primary, background),
            greaterThanOrEqualTo(4.5),
            reason: 'Primary on $background should meet 4.5:1.',
          );
        }
        expect(
          _contrastRatio(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5),
          reason: 'onPrimary on primary should meet 4.5:1.',
        );
      });

      test('every status color meets WCAG AA on cards', () {
        for (final status in EntryStatus.values) {
          expect(
            _contrastRatio(statuses.of(status), scheme.surfaceContainerLow),
            greaterThanOrEqualTo(4.5),
            reason: '${status.label} should meet 4.5:1 on cards.',
          );
        }
      });

      test('outline remains visible on the surface', () {
        expect(
          _contrastRatio(scheme.outline, scheme.surface),
          greaterThanOrEqualTo(1.4),
          reason: 'Outline should meet the 1.4:1 decorative minimum.',
        );
      });
    });
  }
}

double _contrastRatio(Color first, Color second) {
  final luminance1 = first.computeLuminance();
  final luminance2 = second.computeLuminance();
  final lighter = math.max(luminance1, luminance2);
  final darker = math.min(luminance1, luminance2);
  return (lighter + 0.05) / (darker + 0.05);
}
