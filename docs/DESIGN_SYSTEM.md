# Panel Design System

Panel pairs warm amber accents with calm tinted-neutral surfaces, continuous squircle corners, and quiet motion across Light, Dark, and System themes.

## Tokens (`lib/theme.dart`)

### Spacing (`AppSpace`)
Use `AppSpace` constants exclusively — avoid one-off padding values:
- `AppSpace.xs` (`4 dp`) — tight icon/label gaps
- `AppSpace.sm` (`8 dp`) — list item spacing, chip gaps
- `AppSpace.md` (`12 dp`) — card internal gaps, input padding
- `AppSpace.lg` (`16 dp`) — standard screen edge margin and card padding
- `AppSpace.xl` (`24 dp`) — section separation, empty-state horizontal inset
- `AppSpace.xxl` (`32 dp`) — generous vertical breathing room

### Shape (`AppRadius`)
All surfaces use continuous superellipse (`RoundedSuperellipseBorder` / `ClipRSuperellipse`) corners:
- `AppRadius.xs` (`8 dp`) — compact tags and chips
- `AppRadius.sm` (`12 dp`) — covers, inputs, segmented buttons
- `AppRadius.md` (`14 dp`) — buttons, list tiles, popups, snackbars
- `AppRadius.lg` (`18 dp`) — cards and cover frames
- `AppRadius.xl` (`22 dp`) — dialogs and empty-state emblems
- `AppRadius.sheet` (`26 dp`) — bottom sheet top corners
- `AppRadius.pill` (`999 dp`) — pills and floating bars

### Color & Contrast
- **Accent**: Warm amber (`primary`: `#9A6208` light / `#F5B54A` dark) reserved for primary actions and active selection.
- **Surfaces**: Tonal layering (`surface` → `surfaceContainerLow` → `surfaceContainer` → `surfaceContainerHigh`) instead of drop shadows.
- **Status (`StatusColors`)**: Never convey status by color alone. Always pair `StatusColors.of(status)` with `StatusColors.iconOf(status)` and/or `status.label`.
- **Contrast**: All text maintains `>= 4.5:1` contrast (`>= 3:1` for large headings and icons) in both themes, verified by `test/theme_contrast_test.dart`.

### Type Scale (`AppTheme`)
- Max two primary weights per screen: `w700` for display/screen titles and primary labels, `w600` for section/card headers, `w400` for body/captions.
- All numeric and heading styles enable tabular figures (`FontFeature.tabularFigures()` / `.tabular`) so counters, chapter numbers, and charts never jitter.
- Layouts must remain readable up to `200%` system font scaling without clipped text or overflowing bars.

### Motion (`lib/utils/motion.dart`)
- Short springs (`150–250 ms`) via `AppMotion.spring(...)`, `AppMotion.dur(...)`, and `TactilePress`.
- All non-essential transitions collapse when `MediaQuery.disableAnimationsOf(context)` is enabled. No decorative looping animations.

### Iconography
- Rounded outlined Material icons by default; filled variants indicate the currently selected navigation destination.
- Interactive icon controls must maintain at least a `48 × 48 dp` hit area.

## Shared Components (`lib/widgets/common.dart`)

| Component | Purpose | Do / Don't |
|---|---|---|
| `PanelSliverAppBar` | Primary tab header (`floating`, `snap`, font-scale safe height) | **Do** use on top-level tabs; **Don't** hardcode fixed 56 dp toolbars with subtitles |
| `PanelSheetHeader` | Consistent title + trailing actions at the top of modal sheets | **Do** pair with `showPanelSheet`; **Don't** invent custom header padding per sheet |
| `SectionLabel` | Group heading in settings, sheets, and stats | **Do** use sentence case; **Don't** add `ALL CAPS` or emoji prefixes |
| `StatusBadge` | Icon + label status pill (`StatusColors.iconOf` + text) | **Do** use wherever entry status appears; **Don't** draw color-only status dots |
| `TagChip` / `GenreChips` | Metadata & genre chips | **Do** use for non-status labels; **Don't** style with gradients |
| `CoverImage` / `CoverCardFrame` | Cached `2:3` superellipse cover with accessible label and fallback initial | **Do** keep `kCoverAspect` (`2/3`); **Don't** load uncached `Image.network` |
| `EmptyState` | Centered icon emblem, title, explanation, primary + optional secondary action | **Do** tailor copy & next action to the active filter; **Don't** show blank screens |
| `PanelInlineError` | Compact error card with `Try again` and optional fallback action | **Do** feed human copy from `friendlyError(...)`; **Don't** dump raw stack/exception text |
| `SkeletonGroup` / `SkeletonList` / `SkeletonGrid` / `SkeletonChart` | Synced pulse placeholders respecting reduced motion | **Do** match the shape of the loaded view; **Don't** use spinners for whole screens |
| `showPanelSheet` | Safe modal bottom sheet with spring physics and drag handle | **Do** use for all modal sheets; **Don't** allocate un-disposed `AnimationController`s |
| `showSnack` / `showOfflineToast` | Floating snackbar with optional Undo action | **Do** provide Undo on destructive actions |
