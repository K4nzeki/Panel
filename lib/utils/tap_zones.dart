import 'dart:ui' show Offset, Size;

/// Where taps on the reader turn pages (Reader settings).
enum TapZones {
  /// Paged modes: left / right thirds turn pages. Long strip: taps only
  /// show and hide the controls (scrolling is the way to move on).
  auto('auto', 'Automatic'),

  /// Left 30% back, right 30% forward, the middle shows the controls.
  sides('sides', 'Left and right'),

  /// Both side edges (30% each) go to the next page, the middle shows the
  /// controls. Back: the slider, the keyboard or the chapter buttons.
  edges('edges', 'Edges: both next'),

  /// Top row and the middle of the left edge go back; bottom row and the
  /// middle of the right edge go forward; the center shows the controls.
  lShape('l_shape', 'L shape'),

  /// Top 30% back, bottom 30% forward, the middle shows the controls.
  topBottom('top_bottom', 'Top and bottom'),

  /// Every tap shows / hides the controls.
  off('off', 'Off');

  const TapZones(this.key, this.label);
  final String key;
  final String label;

  static TapZones fromKey(Object? raw) {
    for (final z in values) {
      if (z.key == raw) return z;
    }
    return auto;
  }
}

/// What a tap does.
enum TapAction {
  /// Screen sides: which page that is depends on the reading direction
  /// (in manga the next page is on the left).
  left,
  right,

  /// Back / forward in reading order, whatever the direction.
  previous,
  next,

  /// Show or hide the controls.
  menu,
}

/// The action for a tap at [pos] on a reader [size] large, with [zones]
/// ([paged]: one page at a time, otherwise the long strip). Pure, for tests.
TapAction tapActionFor(Offset pos, Size size, TapZones zones,
    {required bool paged}) {
  if (size.width <= 0 || size.height <= 0) return TapAction.menu;
  final x = (pos.dx / size.width).clamp(0.0, 1.0);
  final y = (pos.dy / size.height).clamp(0.0, 1.0);
  switch (zones) {
    case TapZones.off:
      return TapAction.menu;
    case TapZones.auto:
      if (!paged) return TapAction.menu;
      return _sides(x);
    case TapZones.sides:
      return _sides(x);
    case TapZones.edges:
      return _sides(x) == TapAction.menu ? TapAction.menu : TapAction.next;
    case TapZones.topBottom:
      if (y < 0.3) return TapAction.previous;
      if (y > 0.7) return TapAction.next;
      return TapAction.menu;
    case TapZones.lShape:
      // A 3 × 3 grid: top row + middle-left back, bottom row +
      // middle-right forward, center the controls.
      if (y < 1 / 3) return TapAction.previous;
      if (y > 2 / 3) return TapAction.next;
      if (x < 1 / 3) return TapAction.previous;
      if (x > 2 / 3) return TapAction.next;
      return TapAction.menu;
  }
}

TapAction _sides(double x) {
  if (x < 0.3) return TapAction.left;
  if (x > 0.7) return TapAction.right;
  return TapAction.menu;
}

/// High-level zone action used by the 3x3 Tapping Guide Overlay.
enum ZoneAction {
  next,
  prev,
  none,
}

/// Configuration for the 3x3 Tapping Guide Overlay.
///
/// Defaults to:
/// - **Next (`ZoneAction.next`)**: Left column (top & middle) + Right column
///   (top, middle & bottom).
/// - **Prev (`ZoneAction.prev`)**: Center column, bottom cell.
/// - **Neutral (`ZoneAction.none`)**: Center top & middle, bottom-left.
/// Respects [isRtl] and [preset] when customized.
class TapZoneGridConfig {
  const TapZoneGridConfig({
    this.preset = TapZones.auto,
    this.isRtl = false,
  });

  final TapZones preset;
  final bool isRtl;

  /// Returns the [ZoneAction] for cell ([row], [col]) in a 3x3 grid
  /// (`row` and `col` in `0..2`).
  ZoneAction actionForCell(int row, int col) {
    assert(row >= 0 && row < 3 && col >= 0 && col < 3);
    switch (preset) {
      case TapZones.off:
        return ZoneAction.none;
      case TapZones.topBottom:
        if (row == 0) return ZoneAction.prev;
        if (row == 2) return ZoneAction.next;
        return ZoneAction.none;
      case TapZones.sides:
        if (col == 0) return isRtl ? ZoneAction.next : ZoneAction.prev;
        if (col == 2) return isRtl ? ZoneAction.prev : ZoneAction.next;
        return ZoneAction.none;
      case TapZones.edges:
        return col == 1 ? ZoneAction.none : ZoneAction.next;
      case TapZones.lShape:
        if (row == 0 || (row == 1 && col == 0)) return ZoneAction.prev;
        if (row == 2 || (row == 1 && col == 2)) return ZoneAction.next;
        return ZoneAction.none;
      case TapZones.auto:
        // Default 3x3 layout:
        // Next: Left (top & middle) + Right (top, middle & bottom)
        // Prev: Center bottom
        // Neutral: Center top & middle, bottom-left
        if (col == 1 && row == 2) return ZoneAction.prev;
        if (col == 2) return isRtl ? ZoneAction.prev : ZoneAction.next;
        if (col == 0 && row < 2) return ZoneAction.next;
        return ZoneAction.none;
    }
  }
}
