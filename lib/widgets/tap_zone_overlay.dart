import 'package:material_ui/material_ui.dart';

import '../utils/motion.dart';
import '../utils/tap_zones.dart';

/// Modular, self-contained 3x3 Tapping Guide Overlay decoupled from chapter
/// decoding and image loading.
///
/// Renders a responsive 3x3 grid using [LayoutBuilder] and relative fractions,
/// fades smoothly with [AnimatedOpacity] (respecting reduced motion), and
/// intercepts the dismiss tap so it never triggers an unintended page turn.
class TapZoneOverlay extends StatelessWidget {
  const TapZoneOverlay({
    super.key,
    required this.visible,
    required this.onDismiss,
    this.config = const TapZoneGridConfig(),
  });

  final bool visible;
  final VoidCallback onDismiss;
  final TapZoneGridConfig config;

  // Soft tints: the page stays readable underneath the guide.
  static const _nextTint = Color(0x3322C55E); // ~20% green
  static const _prevTint = Color(0x33F97316); // ~20% orange/coral
  static const _neutralTint = Color(0x0AFFFFFF);

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        ignoring: !visible,
        child: Semantics(
          container: true,
          label: visible
              ? 'Tap zone guide. Left, right, and bottom areas turn pages. Tap anywhere to dismiss.'
              : '',
          child: AnimatedOpacity(
            opacity: visible ? 1.0 : 0.0,
            duration: AppMotion.fadeDur(context),
            curve: AppMotion.ease,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: visible ? onDismiss : null,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SizedBox(
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    child: Column(
                      children: [
                        for (var row = 0; row < 3; row++)
                          Expanded(
                            child: Row(
                              children: [
                                for (var col = 0; col < 3; col++)
                                  Expanded(
                                    child: _ZoneCell(
                                      action: config.actionForCell(row, col),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ZoneCell extends StatelessWidget {
  const _ZoneCell({required this.action});
  final ZoneAction action;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final String? label;
    switch (action) {
      case ZoneAction.next:
        bg = TapZoneOverlay._nextTint;
        label = 'Next';
      case ZoneAction.prev:
        bg = TapZoneOverlay._prevTint;
        label = 'Prev';
      case ZoneAction.none:
        bg = TapZoneOverlay._neutralTint;
        label = null;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 0.75,
        ),
      ),
      child: Center(
        child: label == null
            ? const SizedBox.shrink()
            : DecoratedBox(
                decoration: ShapeDecoration(
                  color: Colors.black.withValues(alpha: 0.48),
                  shape: AppMotion.squircle(
                    10,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
