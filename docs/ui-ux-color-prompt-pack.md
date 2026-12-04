# Panel — UI / UX / Color Prompt Pack

Your generic Flutter prompts, rewritten against the real Panel codebase (v3.6.0+33).
Drop this file in `docs/` and paste prompts into your coding agent with the repo open
(Claude Code, Cursor, etc.). Your `SKILLS.md` already lists `/unslop` and `/frontend-design`;
if your agent supports them, start each prompt with those.

## How to use

1. Paste the Context block once at the start of every session.
2. Paste one prompt per session/branch, in the run order at the bottom.
3. Check the result in light + dark, a 360dp phone, an 840dp tablet, and 200% text size.

## What I measured in your code

| # | Finding | Evidence |
|---|---|---|
| 1 | **Light-mode text contrast fails WCAG AA (4.5:1)** | Primary amber `#B57414` on surface = **3.61:1**, on cards = 3.40:1. White label on a primary button = **3.84:1**. |
| 2 | **Light status colors too weak** | On cards: Finished green `#16A34A` = **2.92:1** (fails even the 3:1 graphics minimum), To Read `#8B5CF6` = 3.75, Cancelled 4.22, Dropped 4.28. |
| 3 | Dark theme is healthy | Primary 10.8:1, secondary text 6.5–7.0:1, all status colors 6.6–10.4:1. No change needed. |
| 4 | No spacing/radius tokens | 9 different radii in use: 8, 10, 12, 14, 16, 18, 20, 22, 999. |
| 5 | Almost no accessibility semantics | `Semantics(` appears in 1 file. The bottom bar is hand-built from `GestureDetector`. |
| 6 | No tablet / landscape layout | No `NavigationRail`, no width breakpoints outside `CoverGrid`. |
| 7 | Icon doesn't match the UI | Launcher icon is blue `#2563EB`; the app theme is amber. No monochrome layer (Android 13+ themed icons). |
| 8 | No global error handling | No `FlutterError.onError`, `runZonedGuarded` or `PlatformDispatcher.onError` anywhere. |

Already good (don't "fix"): squircle shapes, `TactilePress`, reduced-motion support, tabular digits,
predictive back, frosted bottom bar, skeleton loaders, edge-to-edge system bars.

### Proposed light-theme color fixes (all computed, not guessed)

| Token | Now | Proposed | Contrast on card |
|---|---|---|---|
| `primary` (light) | `#B57414` (3.40) | `#9A6208` | 4.51 (4.79 on surface; white on it 5.09) |
| Finished | `#16A34A` (2.92) | `#166534` | 6.32 |
| To Read | `#8B5CF6` (3.75) | `#6D28D9` | 6.29 |
| Reading | `#2563EB` (4.58) | `#1D4ED8` | 5.94 |
| Dropped | `#DC2626` (4.28) | `#B91C1C` | 5.73 |
| Cancelled | `#64748B` (4.22) | `#475569` | 6.71 |

Trade-off: a darker amber reads slightly more "bronze" in light mode. Prompt 2 has an Option B
that keeps your golden amber for fills and icons and only darkens it where it is text.

## Context block (paste first, every session)

```text
You are working in Panel, a Flutter (Dart >=3.7, Flutter >=3.32) Android-first manga/comic
tracker. It is local-only: no accounts, no login, no server of ours.

Conventions (from SKILLS.md; obey them):
- UI imports package:material_ui/material_ui.dart, never package:flutter/material.dart.
- State is Riverpod (Notifier, FutureProvider). Screens read providers and call notifiers; they
  do no I/O. lib/services and lib/state never import widgets.
- Read theme through context.colors / context.text / context.statusColors (lib/theme.dart).
  No hard-coded colors outside theme.dart (reader_screen.dart is the only exception; do not
  restyle the reader).
- Shapes: AppMotion.squircle(r), RoundedSuperellipseBorder or SquircleClip. Never
  RoundedRectangleBorder or ClipRRect.
- Motion: AppMotion.fast / base / ease, SpringCurve, TactilePress. Every animation must honor
  AppMotion.reduceMotion(context) / AppMotion.dur(context, ...).
- Numbers and counters use .tabular.
- Reuse before creating: CoverGrid, CoverCardFrame, CoverImage, EmptyState, SectionLabel,
  SkeletonList/Grid, FrostedBar, showPanelSheet, showSnack.
- Use const constructors (const SizedBox, const EdgeInsets, const Icon) wherever possible.
- NO new dependencies. Prefer deleting code to adding options.
- Invariants: Incognito series never appear in the main list, history or Stats. Android
  extension code never throws into Flutter. Caches and prefetchers keep their size caps.

Definition of done: `flutter analyze && flutter test` pass. New tests are named for the
feature (e.g. window_class_test.dart). Bump with `dart run tool/bump_version.dart minor`.

Output format: full contents of every changed file with its path, plus a 5-line summary of
what changed and anything you chose not to do. Change only the files I name. If a request
conflicts with a convention above, stop and tell me instead of working around it.
```

## Prompts

### Prompt 1 — Design tokens

Your theme already themes filled / outlined / text buttons (heights 50 / 50 / 44), so a new
button component would be redundant. The real gap is tokens.

```text
Files: lib/theme.dart, then lib/widgets/common.dart and lib/widgets/entry_card.dart.

1. In lib/theme.dart add two abstract final classes:
   AppRadius { sm = 12, md = 14 (controls, matches controlRadius), lg = 18 (cards, cover
   frames), xl = 22 (dialogs), sheet = 26, pill = 999 }
   AppSpace { xs = 4, sm = 8, md = 12, lg = 16, xl = 24 }
   Use them inside AppTheme._build in place of the literals.
2. In common.dart and entry_card.dart replace magic radii and paddings with the tokens.
   Existing radii 10 -> sm, 16 -> md, 20 -> lg. LIST every call site where a value changes
   and by how much, so I can review the visual impact.
3. Do NOT add a new button widget. Only if the same "tonal/ghost" button styling is
   duplicated at 3 or more call sites, extract one small widget and show me the call sites first.
4. Behavior must be identical apart from the listed radius snaps.
```

### Prompt 2 — Color and contrast

```text
Files: lib/theme.dart, test/theme_contrast_test.dart (new).

Goal: every text/background pair in AppTheme.light() reaches WCAG AA (4.5:1 for text, 3:1 for
icons and graphics). Dark theme stays untouched.

Option A (default): in AppTheme.light() set primary to #9A6208; in StatusColors.light use
toRead #6D28D9, reading #1D4ED8, finished #166534, dropped #B91C1C, cancelled #475569.
Option B (ask me first, only if I say so): keep primary #B57414 for fills, icons and the FAB,
and add a darker "primary as text" color (#9A6208) used only where primary colors TEXT
(links, selected nav label, TextButton, chips).

Then write test/theme_contrast_test.dart: for light and dark, compute WCAG contrast with a small
helper in the test (no package) and assert:
- onSurface, onSurfaceVariant on surface and surfaceContainerLow >= 4.5
- primary on surface and surfaceContainerLow >= 4.5; onPrimary on primary >= 4.5
- every StatusColors entry on surfaceContainerLow >= 4.5
- outline is allowed to be lower (decorative) but must be >= 1.4 on surface

Finally list every place a status color or primary is used as TEXT versus as a fill, so I
can see where the change is visible. Do not touch reader_screen.dart.
```

### Prompt 3 — Responsive covers + width classes

```text
Files: lib/utils/window_class.dart (new), lib/widgets/common.dart (CoverGrid),
lib/screens/list_screen.dart, lib/screens/discover_screen.dart, lib/screens/stats_screen.dart,
lib/screens/profile_screen.dart.

1. window_class.dart: enum WindowClass { compact (<600dp), medium (600-839), expanded (>=840) }
   and WindowClass windowClassOf(BuildContext) using MediaQuery.sizeOf (not LayoutBuilder
   where the screen already owns the width).
2. CoverGrid: keep the API. Add an optional columnsHint OR derive maxExtent from the window
   class so phones show 2-3 columns, medium 4, expanded 5-6, and a cover is never narrower
   than ~110dp. Cover aspect stays kCoverAspect.
3. On medium/expanded, cap content width to 840dp and center it on Stats and Settings
   (single-column screens), so lines don't run 1000dp wide. Library/Discover grids use the full width.
4. Keep SliverAppBar pinned search bars and scroll-to-top behavior unchanged.
5. test/window_class_test.dart: boundaries at 599/600/839/840, and a CoverGrid test at
   360dp, 600dp and 840dp widths using tester.view.physicalSize.
```

### Prompt 4 — Adaptive navigation

```text
File: lib/screens/home_shell.dart (+ test/adaptive_nav_test.dart).

Keep: IndexedStack with TickerMode, the _built lazy-build set, HapticFeedback.selectionClick,
the To Read badge, the Stats invalidate-on-open, notification handling, the snack/toast listeners.
Do NOT add a center FAB or a PageController.

Change:
- compact (<600dp): the current FrostedBar + TactilePress bar, but each item gets proper
  semantics: Semantics(button: true, selected: ..., label: ...) and a >=48dp touch target.
- medium/expanded (>=600dp) or any landscape phone: replace the bottom bar with a NavigationRail
  on the leading edge (labelType: all, same icons/activeIcons, same badge, indicator uses the
  theme's primary at 0.14 alpha and a squircle shape), content takes the remaining width.
- Selecting a destination must behave identically in both modes (same _select()).
- Respect system insets (SafeArea) and the rail must not overlap the cutout in landscape.
- Test: pump HomeShell at 360x800 and 900x600; expect NavigationBar-like bar vs NavigationRail;
  tapping Settings shows ProfileScreen; the To Read badge shows in both. Use
  ProviderScope overrides with SharedPreferences.setMockInitialValues.
```

### Prompt 5 — Staggered list entrance

```text
Files: lib/widgets/entry_card.dart (EntryTile), a small helper in lib/utils/motion.dart.

Add a StaggerIn wrapper in motion.dart: fades + slides 16dp in from the trailing edge, each
item delayed index * 35ms, duration AppMotion.base, curve AppMotion.ease.
Rules:
- Only the first 10 items, and only ONCE per screen visit. It must not replay when scrolling
  back or when a provider rebuilds the list.
- Under reduced motion: no slide, just a short fade (AppMotion.fadeDur).
- Wrap OUTSIDE the existing swipe-to-act widget so the swipe background and gesture are untouched.
- Do not change the avatar/cover, title, progress or ResumeButton layout; do not add a trailing
  chevron (the tile already has a ResumeButton).
- test/list_performance_test.dart must still pass; add a test that an item built at index 20
  has no animation controller and that the animation does not replay on rebuild.
```

### Prompt 6 — Add-title form validation

```text
Files: lib/widgets/add_title_sheet.dart (_ManualForm), test/add_title_form_test.dart (new).

Improve _ManualForm: keep the Form/TextFormField structure and the existing validators, but
- validate on user interaction (AutovalidateMode.onUserInteraction), never on first paint;
- error text appears under each field using the theme's errorBorder, and the first invalid field
  scrolls into view and takes focus when Save is tapped;
- spacing from AppSpace (const SizedBox(height: AppSpace.lg) between fields);
- the sheet scrolls when the keyboard is open and in landscape (use MediaQuery.viewInsetsOf);
- the Save FilledButton is full width and disabled until the title is non-empty;
- text fields get autofillHints/keyboardType/textInputAction (next ... done) appropriate to each field.
No new packages. Test: empty title shows the error and focuses it, a valid title enables Save.
```

### Prompt 7 — Settings tiles

```text
Files: lib/widgets/common.dart (add SettingsGroup + SettingsTile), lib/screens/profile_screen.dart.

Profile has ~12 plain ListTiles. Create:
- SettingsGroup(title, children): a surfaceContainerLow card, AppRadius.lg squircle, hairline
  outlineVariant border, children separated by inset dividers (reuse SectionLabel for the title).
- SettingsTile(icon, title, subtitle?, trailing?, onTap?): leading icon in a 32dp squircle tinted
  with primary at 0.10 alpha, title/subtitle column (CrossAxisAlignment.start), const SizedBox
  width gaps from AppSpace, whole tile tappable with TactilePress, >=56dp tall, trailing is a
  Switch or a chevron.
- Semantics: the toggle tile is ONE merged semantics node ("<title>, <on/off>").
Regroup the existing items (Appearance, Reading, Privacy, Data, About). Do not change what any
item does, and keep the Incognito entry/biometric flow and the SegmentedButton<ThemeMode> as is.
```

### Prompt 8 — Master–detail on tablets (do this last)

```text
Files: lib/screens/list_screen.dart, lib/widgets/entry_sheet.dart, lib/screens/home_shell.dart.

On expanded (>=840dp) only: Library and To Read show the list/grid in a left pane (max ~420dp)
and the selected series' detail on the right. On compact/medium keep today's behavior (the
series opens in a bottom sheet via showPanelSheet).
- Reuse the existing entry sheet content as a widget; do NOT fork it.
- Selection lives in a Riverpod Notifier (lib/state), not in widget state; the empty right
  pane uses EmptyState.
- Back on a phone is unchanged; rotating the device must not lose the selected series.
- Incognito stays isolated: never show an Incognito series in this pane.
If extracting the entry sheet body needs more than ~40 lines of change, stop and show me a plan.
```

### Prompt 9 — Accessibility pass

```text
Files: widgets and screens listed per step; report before editing.

Step 1 (report only): list every tappable widget built from GestureDetector/InkWell without
Semantics or a tooltip, every icon-only button without a tooltip, and every fixed-height text
container that would clip at 200% text scale. Output a table: file:line, problem, fix.
Step 2 (after I approve): apply the fixes. Minimum 48x48dp touch targets, tooltips on icon
buttons, Semantics(button/selected/label) on custom controls, StatusBadge announces its status in
words (color is never the only signal), CoverImage gets the series title as its semantic label.
Step 3: test/a11y_test.dart using tester.ensureSemantics() and meetsGuideline(
androidTapTargetGuideline) and textContrastGuideline on Library, Settings and the Add-title
sheet in light and dark.
```

### Prompt 10 — Android polish

```text
Files: pubspec.yaml (flutter_launcher_icons section), android/app/src/main/res/values/colors.xml,
assets/ (new monochrome icon asset).

1. Decide the icon background with me first: keep blue #2563EB, or switch to the app's amber.
   (Reading status is already blue, so either is defensible. Show both as a before/after.)
2. Add a monochrome layer for Android 13+ themed icons: a single-color version of the open-book
   glyph in assets/ and adaptive_icon_monochrome: in the flutter_launcher_icons config
   (verify the installed 0.14.x supports it; if not, say so instead of hand-editing XML).
3. Do not change the in-app theme or Material You behavior. Dynamic color would need a new
   package, which conflicts with the no-new-dependencies rule, so just tell me the cost.
4. Regenerate with dart run flutter_launcher_icons, and list every file it changed.
```

### Prompt 11 — Widget tests

```text
Files: test/ only. Look at test/motion_theme_test.dart and test/multiselect_test.dart first and
copy their setup (ProviderScope + sharedPrefsProvider override, MaterialApp with
AppTheme.light()/dark()).

Write feature-named tests for the work done in this session, never "release_*_test.dart":
- state changes: tapping a status chip updates the badge and the Stats count
- empty state: an empty To Read list shows EmptyState with its action
- Incognito invariant: an Incognito series never appears in the main list or Stats
- layout: the screen at 360x800, 600x900 and 900x600 and at textScaler 2.0 has no overflow
  (tester.takeException() is null)
Use find.text / find.byType / find.bySemanticsLabel. No golden files.
```

### Prompt 12 — Friendly error screen

```text
Files: lib/main.dart, lib/widgets/common.dart (ErrorPanel).

- Install FlutterError.onError and PlatformDispatcher.instance.onError in main(); keep the
  existing rule that Background.init failures never stop the app.
- ErrorWidget.builder shows a themed ErrorPanel (EmptyState-style card: icon, "Something went
  wrong", a Retry/Close button). In debug mode show the exception + stack in a scrollable code
  block; in release show nothing technical.
- Logging is LOCAL ONLY (a capped ring buffer, e.g. last 50 entries, in memory or a size-capped
  file). Nothing is sent anywhere, and no series titles, URLs or Incognito data may be written
  to the log.
- Test: a widget that throws in build shows ErrorPanel, and the log stays capped.
```

## Article prompts I skipped, and why

| Prompt | Why it doesn't apply to Panel |
|---|---|
| 16 — Onboarding with OTP / profile setup | Panel opens straight into the library: no accounts, no OTP. |
| 18 — Play Store deployment config | Already done: `productFlavors` (play/sideload), signing scaffold in `build.gradle.kts`, `docs/play-store/*`. |
| 19 — Apple App Store | You said Android; `ios/` is out of scope for this pass. |
| 20 — CI/CD pipeline | No `.github/` in the zip. Ask for a workflow that runs `flutter analyze && flutter test` on PRs and I'll write it. |

## Run order

1. Prompt 1 (tokens) → 2. Prompt 2 (colors + contrast test) → 3. Prompt 3 (width classes)
→ 4. Prompt 4 (adaptive nav) → 5. Prompts 5, 6, 7 (any order) → 6. Prompt 9 (a11y)
→ 7. Prompt 10 (icon) → 8. Prompt 11 (tests, run after each step too) → 9. Prompt 8 (master–detail, optional)
→ 10. Prompt 12 (error screen, optional).

One branch and one version bump per prompt. Screenshots to compare: light + dark, 360x800,
900x600, text scale 2.0.

## Tips from the article that still apply

- One layer per prompt (UI vs state vs data): the prompts above each name their files.
- Constraints sharpen output: "no new dependencies", "no deprecated APIs", "reuse CoverGrid".
- Never ask for "a complete redesign" in one prompt; it will hallucinate details.
