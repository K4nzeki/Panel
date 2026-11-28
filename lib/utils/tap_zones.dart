import 'dart:ui' show Offset, Size;

/// Where taps on the reader turn pages (Reader settings).
enum TapZones {
  /// Paged modes: left / right thirds turn pages. Long strip: taps only
  /// show and hide the controls (scrolling is the way to move on).
  auto('auto', 'Automatic'),

  /// Left 30% back, right 30% forward, the middle shows the controls.
  sides('sides', 'Left and right'),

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
