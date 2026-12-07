# Panel UX, Usability & Visual Design Audit

**App version audited:** `3.7.1+35`  
**Scope:** End-to-end walkthrough of all primary screens, navigation, shared components, theme tokens, accessibility, error copy, and repository hygiene. No application code was modified during this audit.

---

## 1. Screen-by-Screen Friction List

### `home_shell.dart` (Navigation Shell & First Launch)
- **Blocking legal gate on cold start:** `HomeShell.initState` immediately triggers `showLegalNoticeOnce` (`legal_screen.dart:117`), an un-dismissible `AlertDialog` (`barrierDismissible: false`, `canPop: false`). A brand-new user is greeted by a legal gavel dialog before seeing the app or understanding what Panel does.
- **No onboarding path:** After dismissing the legal dialog, the user drops into an empty Library with no guidance on adding a first title, discovering series, or how reading sources and extensions work.
- **Hardcoded bottom bar sizing:** The custom `NavigationBar` replacement (`home_shell.dart:187-244`) hardcodes `height: 56` and `fontSize: 10`, clipping labels at large system font scales (up to 200%) and bypassing `NavigationBarThemeData` defined in `theme.dart`.
- **Naming drift:** The Settings tab (`Settings`) renders `ProfileScreen` (`profile_screen.dart`), while `app.dart` defines `MyReadListApp` and `README.md` still opens with `# MyReadList (Flutter)` and refers to the `Profile` tab.

### `list_screen.dart` & `entry_card.dart` (Library & To Read)
- **Overloaded header:** When the library has at least one title, the header displays greeting + title + Updates bell + (if offline) cloud-off icon + random dice + grid/list toggle + sort menu (up to 5 action icons in `SliverAppBar`), followed immediately by a pinned search bar and a horizontal filter row (`All`, up to 4 status chips, and `All types` menu). First-time users face ~9–11 controls above the fold.
- **Weak empty states:**
  - Empty Library (`list_screen.dart:173-185`) offers only one action (`Add your first title`), with no path to **Discover** or **Import** and no explanation of sources.
  - Filtered-empty state (`list_screen.dart:200-210`) shows a generic `"No matches / Nothing fits these filters"` instead of context-aware copy (e.g., `"No finished titles yet"`).
- **Hidden gestures without visible affordances:**
  - **Multi-select** is only triggered by long-pressing a card (`entry_card.dart:80`, `292`); there is no `Select` action in a menu or bar.
  - **Deleting from Grid view** is intentionally disabled inside `EntrySheet` (`allowRemove: false` at `list_screen.dart:226` and `entry_card.dart:290`), forcing grid users to discover long-press multi-select or switch back to List view to remove a title.
  - **Drag-to-reorder** only works in List view when sorted by `My order` (`SortOption.custom`), with no hint explaining why drag handles are absent in other sorts or in Grid view.
  - **Copy title** is long-press-only on titles (and disabled whenever `selectScope != null` on cards, leaving no copy action on Library cards).
- **Inconsistent `ResumeButton` ergonomics:** List cards use a `52x52` squircle button (`entry_card.dart:243`), whereas Grid cards place a `44x44` floating circle over the cover's lower-right corner (`entry_card.dart:205-232`), overlapping artwork and falling under the 48 dp touch target floor.

### `add_title_sheet.dart` (Add Title)
- **AniList-only search without context:** Searches AniList directly (`_search`), which works well for manga/manhwa metadata, but users expecting to read right away may not realize adding a title does not automatically pick a reading source—they still have to pick a source on first `Resume` or `Chapters`.
- **Two-step status mental model:** Segmented control only offers `Reading now` and `To Read`; adding a previously finished or dropped title requires adding it first and then opening its sheet to change status.

### `discover_screen.dart` & `discover_source_browser.dart` (Discover)
- **Unclear multi-source scope & silent skips:** `All` searches MangaDex plus all non-incognito installed extensions in the reading language. Language-hidden or non-filterable sources appear only as dense `labelSmall` text lines under the heading (`discover_source_browser.dart:519-522`).
- **Partial-failure messaging is buried:** When some sources fail in `All` mode, `_failed` is appended as a single plain-text note (`Couldn't load: X, Y.`) with no inline **Retry** button unless *all* sources fail (`discover_source_browser.dart:529-540`).
- **One-tap add friction:** Tapping a Discover cover opens `showSourceSeriesPreview`, which stacks up to 5–6 buttons vertically (`Preview`, `Read privately`, `To Read`, `Quick add`, `Start reading`, `Open in browser`) (`discover_source_browser.dart:785-835`). Confirming what happened (`Quick add` vs `To Read` vs `Start reading`) takes reading multiple labels.
- **Filter sheet (`metadata_filter_sheet.dart`) complexity:** Opens with a header containing only `Reset` and a pill `Filter` button (no title), followed by two `ExpansionTile`s (`Sort by`, `Types`) and 9 raw text fields (`Genres & tags`, `Artists`, `Circles`, `Characters`, `Collections`, `Scanlators`, `Conventions`, `Uploaded`, `Pages`). Fields specific to doujinshi/booru extensions (`Circles`, `Characters`, `Collections`, `Conventions`) sit alongside `Genres & tags` with equal visual weight even for standard manga browsing.
- **Genre syntax burden:** Requiring users to type `-ecchi` and syntax like `(>2024)` in plain text fields has steep learnability.

### `entry_sheet.dart` (Title Detail Sheet)
- **957-line flat scroll with mixed priority:** Every section is laid out linearly: Header → Read/Chapters → Chapter stepper → Status → Type → Rereads → Genres → New chapters (`SourceRow`) → Auto-download → Where you read it (`_ReadOnRow`) → Delete. Infrequently changed fields (`Type`, `Rereads`, external `Where you read it` URL) push `Auto-download` and `Delete` off-screen.
- **Confusing dual-source terminology:** `ReadRow` (`Reading on MangaDex`) tracks the *reader* source (`SourcePickerScreen`), while `SourceRow` under `New chapters` (`Find series (cover + new chapters)`) links *MangaDex update tracking* (`showSourcePicker`). Users frequently confuse the two and wonder why changing one does not change the other.
- **Duplicate/hidden rename & copy:** Inline title tap opens Rename, long-press copies title; neither is obvious unless the user notices the tiny `16px` pencil glyph next to the title.

### `chapters_screen.dart` (Chapters)
- **Scanlator filter discoverability:** Isolating a single scanlator relies on long-pressing a `FilterChip` (`chapters_screen.dart:550`), explained via a small helper sentence beneath the chips. No visible "Only this group" menu or clear active-filter summary pill when collapsed.
- **No jump-to-chapter affordance:** Series with 300+ chapters require manual scrolling to reach a specific chapter number.
- **Dense tile trailing actions:** Every chapter row places two `IconButton`s side-by-side in `trailing` (favorite star + download button, `chapters_screen.dart:683-686`), crowding narrow 360 dp screens and leaving little horizontal room for chapter titles/metadata.
- **Sticky FAB vs bottom content:** The extended FAB (`Resume` / `Read`) floats over the bottom of the list with `96 px` bottom padding, which works, though `Continue reading` could read clearer when a chapter is in progress.

### `source_picker_screen.dart` (Source Picker)
- **Per-source horizontal carousels:** Each source renders a horizontal strip of `110x156` covers (`source_picker_screen.dart:288`). With 10+ installed extensions, scanning vertically through horizontal carousels requires many scrolls, and failed sources render only plain red `Text` with no per-source **Retry** button (`source_picker_screen.dart:264-269`).
- **No loading skeleton:** Loading sources show a `2 px` `LinearProgressIndicator` rather than matching card skeletons, causing vertical layout jumps as each source completes (`source_picker_screen.dart:256-261`).
- **Cold-start extension hint points to Settings:** Tells users with 0 extensions to go to `Settings → Extension store` as plain text with no direct button (`source_picker_screen.dart:159-166`).

### `reader_screen.dart` (Reader — 2,632 lines)
- **Overloaded monolithic screen:** Mixes page caching, strip windowing, scroll tracking, keyboard handling, tap-zone routing, settings bottom sheet, error copy mapping, and HUD layout in a single 2,632-line file.
- **Settings sheet organization:** `_openSettings()` (`reader_screen.dart:1022-1138`) mixes Reading mode, Continuous scrolling, Progress bar, Frosted bars (GPU warning), Tap zones dropdown, Double tap to zoom, and Show tap zones guide in one ungrouped list. It does not clearly state up front that Reading mode is remembered per title while Taps/Chrome settings are global. Missing explicit zoom/fit mode summary or keep-screen-on control if needed.
- **Error view missing "Choose another source":** `_ErrorView` (`reader_screen.dart:1707-1767`) offers only `Try again` and `Back`. `_chapterFailureCopy` tells users `"Try another source, or contact support if the problem persists."` (`reader_screen.dart:1645-1695`) without providing a button to switch sources! Mentioning `"contact support"` for third-party site outages misdirects users.
- **Tap-zone tutorial only auto-shows for paged modes:** `_maybeShowInitialTapGuide` (`reader_screen.dart:268`) returns early if `!_mode.paged`, so Long Strip readers never see how to toggle controls or jump.
- **End-of-chapter footer styling:** `_footer` (`reader_screen.dart:1456-1495`) uses plain stacked buttons on solid black instead of a cohesive end-of-chapter card (`Next: Ch. X · Continue`).

### `stats_screen.dart` (Stats)
- **Brand-new / empty user experience:** With 0 chapters, Stats still renders empty hero numbers (`0`), flat `0.0` averages, an empty bar chart of `3 px` zero bars, and all `0` breakdown bars—giving no encouragement or explanation of how active reading time and chapters are tracked.
- **Chart accessibility & units:** `SimpleBarChart` (`bar_chart.dart:130`) clamps text scaling at `1.3x`, uses tap-only bar inspection with no `Semantics` value per bar, and provides no Y-axis scale or accessible summary string for screen readers.
- **Time-read placement:** `Time reading` sits as a full-width secondary tile below the 3-up row rather than alongside the primary hero metrics (streak, chapters this week, time read).

### `updates_screen.dart` (Updates)
- **No date grouping:** Alerts render as one flat chronological list (`updates_screen.dart:133-155`), rather than grouping into `Today` and `Earlier`.
- **Single-purpose header:** Empty state mentions pulling down to check, with no explicit `Check now` button for users who do not discover pull-to-refresh.
- **Clear-all confirmation has generic copy:** `confirm(context, title: 'Clear all updates?', action: 'Clear')` omits explaining that clearing updates does not affect library progress.

### `profile_screen.dart` (Settings)
- **Class/file naming mismatch:** File is `profile_screen.dart` and class is `ProfileScreen`, even though the screen title is `Settings`.
- **Missing sections & buried settings:**
  - No **Reading** section: global reader preferences (`Continuous scrolling`, `Progress bar`, `Frosted bars`, `Tap zones`, `Double tap to zoom`) are hidden inside `ReaderScreen` and inaccessible from Settings.
  - No **Reading language** row in Settings: `contentLanguageProvider` can only be changed inside `ExtensionStoreScreen`!
  - **Subtitles don't reflect current state:** `Appearance` has no subtitle; `New chapter notifications` says `"Ask Android for notification access"` even if already enabled; `Incognito` doesn't reflect how many items/sources are hidden or lock state.
  - No search field to filter settings as sections grow.

### `extension_store_screen.dart` (Extension Store)
- **First-time friction:** When no repos are added, `EmptyState` asks users to `"Paste a repo link (for example Keiyoushi)"` (`extension_store_screen.dart:78-89`), without explaining clearly in plain language what third-party repos/extensions are, how trusted vs untrusted works, or offering a direct link to the Keiyoushi shortcut inside the empty state (the shortcut chip only appears *after* opening `Add repo` dialog).
- **Raw exception strings in snackbars/dialogs:** Lines `313`, `369`, and `513` display `e.toString()` directly to the user instead of `friendlyError(e)`!
- **Install/uninstall clarity:** On `uninstall(ext.pkg)` (`extension_store_screen.dart:332`), there is no confirmation or feedback snackbar confirming removal, and Android package installer cancellations fail silently or show generic instruction text.
- **Language filter side-effect is subtle:** The language dropdown sits as a small `Chip` and affects Discover and Source Picker globally; the explanation is small `bodySmall` text below the wrap.

### `incognito_screen.dart` & `privacy_screen.dart` (Incognito)
- **Visual parity & subtle distinction:** Once unlocked, `IncognitoScreen` mimics `ListScreen` + `DiscoverScreen` closely, which is good, though a subtle persistent badge/banner reminding the user they are in Incognito (and what stays hidden from Library/History/Stats) only exists when empty or inside `ChaptersScreen` banners.
- **Duplicated widgets:** `_IncognitoGridCard`, `_IncognitoEntryTile`, and `_IncognitoSeriesMenu` (`incognito_screen.dart:415-730`) duplicate large chunks of `entry_card.dart` and `entry_sheet.dart` with minor differences (e.g., `IncognitoSeriesMenu` lacks `AppMotion.squircle` on the stepper container and uses raw `Border.all` instead of `ShapeDecoration` with `RoundedSuperellipseBorder`).

---

## 2. Visual Inconsistencies

| Area | Current State | Location(s) |
|---|---|---|
| **Spacing scale** | `AppSpace` (`4, 8, 12, 16, 24`) is defined in `theme.dart:61-68`, but most screens hardcode `20`, `14`, `10`, `6`, `18`, `28`, `32`, `40`. | `list_screen.dart`, `entry_sheet.dart`, `profile_screen.dart`, `discover_source_browser.dart` |
| **Radii & corners** | `AppRadius` (`12, 14, 18, 22, 26, 999`) is bypassed for hardcoded `8`, `10`, `16`, `20`; `incognito_screen.dart:593`, `extension_store_screen.dart:118,342`, `source_picker_screen.dart:288` use `BorderRadius` / `ClipRRect` instead of `RoundedSuperellipseBorder` / `ClipRSuperellipse`. | `incognito_screen.dart`, `extension_store_screen.dart`, `source_picker_screen.dart` |
| **AppBar hierarchy** | `list_screen`, `discover_screen`, `stats_screen`, `updates_screen` use `SliverAppBar(toolbarHeight: 84)` with a 2-line `labelLarge` subtitle + `headlineSmall` title. `profile_screen.dart:44` uses `SliverAppBar(toolbarHeight: 72, title: Text('Settings'))` with no subtitle. `incognito_screen.dart:243` uses `toolbarHeight: 72` with a 2-line header. | `profile_screen.dart`, `incognito_screen.dart`, `list_screen.dart` |
| **Font weights** | `theme.dart` mixes `w400`, `w500`, `w600`, `w700`; `stats_screen.dart`, `entry_sheet.dart`, and `bar_chart.dart` add `w800`. Exceeds the 2-weight hierarchy target per screen. | `theme.dart`, `stats_screen.dart`, `entry_sheet.dart`, `bar_chart.dart` |
| **Iconography** | Mixed outline and rounded/filled styles in the same action groups (e.g. `Discover` uses `Icons.new_releases_outlined`, `Icons.local_fire_department_outlined`, `Icons.favorite_outline_rounded`, `Icons.star_outline_rounded` alongside `Icons.filter_list_rounded`; `ListScreen` mixes `Icons.casino_outlined`, `Icons.view_agenda_outlined`, `Icons.grid_view_rounded`). | `discover_source_browser.dart`, `list_screen.dart`, `profile_screen.dart` |
| **Chip & badge styles** | Five different chip patterns: Material `ChoiceChip`, `FilterChip`, `ActionChip`, custom `StatusBadge`, custom `TagChip`, and custom `GenreChips`. Some have `AppRadius.sm`, others `999` (`_SavedPill`), and `FilterBar` wraps a `PopupMenuButton` around a `Chip` with custom alpha tint. | `common.dart`, `list_screen.dart`, `discover_source_browser.dart` |
| **Empty & error states** | `EmptyState` is used in most places, but `Stats` uses `_PanelError` (`TextButton('Retry')`), `SourcePickerScreen` uses raw `Text(friendlyError)` in red, and `ReaderScreen` uses `_ErrorView` + `_EdgeError` with custom button styling. | `stats_screen.dart`, `source_picker_screen.dart`, `reader_screen.dart` |
| **Loading states** | `ListScreen`, `ChaptersScreen`, `Discover`, `Stats` use skeletons (`SkeletonList`, `SkeletonGrid`, `SkeletonChart`), while `SourcePickerScreen` uses `LinearProgressIndicator(minHeight: 2)` and `ProfileScreen` folder path shows `'…'`. | `source_picker_screen.dart`, `profile_screen.dart` |
| **Navigation chrome** | `HomeShell` builds a custom `Row` inside `FrostedBar` (`home_shell.dart:187`) with `fontSize: 10`, ignoring `AppTheme.navigationBarTheme` (`height: 64`, `labelSmall`). | `home_shell.dart`, `theme.dart` |

---

## 3. Accessibility Problems

1. **Tap targets below 48 dp:**
   - `EntryGridCard` compact `ResumeButton` (`entry_card.dart:212-231`): `44x44` hit box (`< 48 dp`).
   - `RoundIconButton(small: true)` (`entry_sheet.dart:495`): `44x44` hit box (`< 48 dp`).
   - `ListScreen` / `IncognitoScreen` `PopupMenuButton<String>` wrapping a bare `Chip` (`list_screen.dart:437`): default `Chip` height is ~32–40 dp without `materialTapTargetSize: MaterialTapTargetSize.padded` on the trigger.
   - `ExtensionStoreScreen` language `PopupMenuButton` wrapping `Chip` (`extension_store_screen.dart:152`).
2. **Color-only status & state meaning:**
   - `EntryGridCard` (`entry_card.dart:287-298`) communicates reading status exclusively with a `10x10` colored circle in the top-left corner—no icon, no text, and no semantics label.
   - `StatusBadge` (`common.dart:149`) and `_StatusChoice` (`entry_sheet.dart:445`) pair text with a colored dot, but the dot itself has no distinct status icon.
   - `UpdatesScreen` (`updates_screen.dart:231`) uses an `8x8` colored dot + weight shift for unread status (needs an explicit unread label/icon for screen readers and low vision).
   - `SimpleBarChart` (`bar_chart.dart:80`) distinguishes "Today" only via bar opacity (`1.0` vs `0.8`).
3. **Missing or incomplete `Semantics`:**
   - `CoverImage` / `CoverCardFrame` do not expose semantic labels or exclude decorative initial letters from screen readers.
   - `SimpleBarChart` bars (`bar_chart.dart:54`) and `StackedBar` (`bar_chart.dart:158`) have no semantic labels/values or chart summaries for TalkBack.
   - `ReaderScreen` progress bar (`reader_screen.dart:1291`), scrub pill (`reader_screen.dart:1389`), and `TapZoneOverlay` cells (`tap_zone_overlay.dart:55`) lack screen-reader descriptions.
4. **200% font scaling & overflow risks:**
   - `HomeShell` bottom bar (`home_shell.dart:210-241`) hardcodes `height: 56` and `fontSize: 10`, which fails to scale cleanly or clips at 200% text size.
   - `SimpleBarChart` clamps text scaling (`maxScaleFactor: 1.3`, `bar_chart.dart:119`).
   - `ListScreen` / `Discover` horizontal `SizedBox(height: 52)` filter chip bars (`list_screen.dart:446`, `discover_screen.dart:164`, `discover_source_browser.dart:470`) clip taller chips when text is scaled to 200%.
   - `StatsScreen` `_BreakdownRow` (`stats_screen.dart:245`) hardcodes `width: 72` for status/type labels and `width: 44` for counts, truncating `"Cancelled"` or 4-digit counts at 200% scale.
5. **Contrast concerns:**
   - `ReaderScreen` uses `Colors.white54` (`~4.0:1` on black, lower over translucent bars) and `Colors.white60` for helper text and action prompts (`_ErrorView`, `_EdgeError`, `_PageImage` error).
   - `StatusBadge` (`common.dart:154`) places `statusColors.of(status)` text on a `14%` tinted surface over `surfaceContainerLow`; `test/theme_contrast_test.dart` tests `StatusColors` against solid `surfaceContainerLow`, not against the tinted `14%` background (which lowers contrast slightly in both light and dark modes).
6. **Hidden gesture-only flows:**
   - Multi-select (Library & Incognito), delete from Grid, drag-to-reorder discovery, scanlator isolation (`_ScanlatorFilter` long-press), and title copying all lack visible button/menu alternatives.

---

## 4. Specific Checks

### 4.1 Settings (`profile_screen.dart`)
- Settings is already divided into `SectionLabel` cards (`Appearance`, `Sources & extensions`, `Privacy`, `Notifications`, `Downloads`, `Your data`, `About`), which is a strong foundation.
- **Gaps:** Missing **Reading** (global reader defaults currently buried inside `ReaderScreen` settings) and **Reading language** (currently buried inside `ExtensionStoreScreen`). Subtitles do not reflect current values (e.g., `Appearance` has no active label; `Notifications` does not indicate whether permission is granted; `Incognito` does not summarize hidden sources/saved count). Adding a lightweight filter/search bar at the top will keep it fast to navigate once **Reading** and **Language** rows are added.

### 4.2 Naming Inconsistency
- `README.md` title is `# MyReadList (Flutter)` and its feature table still calls the 5th tab `Profile` (and prose says `Profile → Extensions`).
- `lib/app.dart` names the root widget `MyReadListApp`.
- `lib/screens/profile_screen.dart` defines `ProfileScreen`, while the UI displays `Settings`.
- All user-facing copy and docs should standardize on **Panel** and **Settings** (and rename `ProfileScreen` → `SettingsScreen` / `settings_screen.dart` in Phase 3 if safe, or keep an alias).

### 4.3 First-Run Experience
- First launch immediately blocks the user with `showLegalNoticeOnce` (`AlertDialog`, `barrierDismissible: false`), followed by an empty Library showing a single `"Add your first title"` button.
- There is no concise 2–3 step welcome explaining:
  1. What Panel is (offline-first tracker & reader, stored on device).
  2. How to add a first title (Search / Import / Discover).
  3. How reading works (MangaDex built-in + optional extensions to read chapters).
- Legal terms should be concise and accessible separately from the welcome flow (with acknowledgement recorded cleanly without trapping the user in a heavy modal before seeing the app).

### 4.4 Library Header Density (`list_screen.dart`)
- Currently stacks 3 vertical tiers above content: `SliverAppBar` (greeting + title + up to 5 action icons) + pinned `TextField` + horizontal filter chips (`All`, statuses, `All types`).
- Moving secondary view controls (**Layout**, **Sort**, **Type filter**, **Select**, **Pick random**) into a single **View options** sheet/button (keeping Search, Updates bell, Offline indicator when offline, and View options in the top bar) reduces visual clutter to ≤5 primary controls while making Reorder and Multi-select discoverable.

### 4.5 Hidden Long-Press & Swipe Features
- **Multi-select:** Add a `Select` option in the View/Overflow menu (in addition to long-press).
- **Delete from Grid:** Either enable `Delete` inside `EntrySheet` from Grid too (with confirmation + Undo, matching List) or expose `Select` in the header menu so Grid users are not locked out of deleting titles.
- **Drag-to-reorder:** When `My order` is active, show a brief inline hint (`Drag handles to reorder`) or switch to List automatically if `My order` is chosen while in Grid mode.
- **Copy title:** Add a `Copy title` button/menu item in `EntrySheet` alongside long-press.
- **Only this scanlator:** Add a visible `"Only"` action or tap-chip sheet/menu option in `_ScanlatorFilter` alongside long-press.

### 4.6 Entry Sheet Hierarchy (`entry_sheet.dart`)
- Currently 957 lines with flat priority. Reordering to:
  1. **Header** (Cover, Title + explicit Rename/Copy action, Status + Type badges)
  2. **Primary Actions** (`Resume` / `Start reading` + `Chapters`)
  3. **Progress** (Large thumb-friendly `−` / `+` chapter stepper, `+5` / tap-to-set, progress bar, release prediction)
  4. **Status** (Icon + label chips)
  5. **Tracking & Source** (`New chapters` / MangaDex alerts + `Auto-download`, clearly labeled vs reading source)
  6. **More details (collapsible `ExpansionTile` / collapsed section):** `Type`, `Rereads`, `Genres`, `Where you read it` link, `Delete from list`.

### 4.7 Technical Error Messages
- `extension_store_screen.dart:313, 369, 513` passes raw `e.toString()` to `SnackBar` / `errorText`.
- `reader_source.dart:253` passes raw `'$sourceName: ${s.replaceFirst('Exception: ', '')}'` for non-socket/timeout failures (exposing HTTP status/HTML/Cloudflare details).
- `reader_screen.dart` `_ErrorView` and `_EdgeError` tell users to `"Try another source, or contact support"` without offering a **"Choose another source"** button right on the error screen.
- Error formatting should map Cloudflare/403/503/SSL/parsing failures to calm, plain-English explanations with one primary action (`Try again`) and one contextual secondary action (`Choose another source` / `Check connection`).

### 4.8 Repository Hygiene
- `android/build/` currently exists in the workspace tree (along with `android/hs_err_pid4535.log`, `android/hs_err_pid13851.log`, `android/hs_err_pid18857.log`, `android/replay_pid13851.log`).
- Root `.gitignore` only ignores `/build/` (not `android/build/` or `android/*.log`), though `android/.gitignore` ignores `/build/`. Root `.gitignore` should exclude `android/build/` and `hs_err_pid*.log` / `replay_pid*.log`, and `android/build/` must be cleaned/excluded from any archive or commit.

---

## 5. Prioritised Action Plan (3 Releases)

### Release 1 — Design System, First Run, Error Copy & Core Library Polish
*Focus: Establish shared tokens/components, eliminate high-friction onboarding & Library clutter, fix raw errors and repo hygiene.*

| Item | Impact | Effort | Details |
|---|---|---|---|
| **Repo hygiene cleanup** | High | S | Add `android/build/` and `android/*.log` exclusions to root `.gitignore`; verify `android/build/` is untracked/clean. |
| **Design system tokens & shared widgets** (`lib/theme.dart`, `lib/widgets/common.dart`, `docs/DESIGN_SYSTEM.md`) | High | M | Consolidate spacing (`AppSpace`), radii (`AppRadius`), 2-weight type roles, icon-paired `StatusBadge` (no color-only status), shared `PanelEmptyState`, `PanelErrorState`, `PanelSectionHeader`, `PanelSheetScaffold`, and fix `HomeShell` bottom bar to scale cleanly up to 200% text size. |
| **Concise 2–3 step Onboarding + separate Legal** (`home_shell.dart`, `legal_screen.dart`) | High | M | Replace the blocking legal gavel dialog with a concise 3-step welcome (What Panel is → Add/Discover titles → How sources/extensions work + brief legal summary & link). Keep `legal_terms_ack_v` compatible or bump cleanly. |
| **Library & To Read cleanup** (`list_screen.dart`, `entry_card.dart`) | High | M | Collapse Layout, Sort, Type filter, Select, and Pick random into a single **View options** sheet; keep Search, Bell, Offline indicator, and View button in header; add filter-specific empty states; ensure `48 dp` `ResumeButton` targets, status icons + labels on grid cards, and discoverable Multi-select + Reorder hints. |
| **Entry Sheet hierarchy** (`entry_sheet.dart`) | High | M | Reorder by frequency (Resume/Chapters → Stepper → Status → Source/Updates → collapsible Advanced for Type, Rereads, Genres, Reading link); clarify Reading source vs Update alerts; add visible Copy/Rename actions. |
| **Human error copy & raw exception cleanup** (`reader_source.dart`, `providers.dart`, `extension_store_screen.dart`) | High | S | Map Cloudflare/403/5xx/parsing errors to plain English + next steps; replace raw `e.toString()` calls in `extension_store_screen.dart`. |

### Release 2 — Reader, Discover & Chapters Ergonomics
*Focus: Streamline reading flow, source switching, chapter navigation, and Discover filtering without regressing reader performance.*

| Item | Impact | Effort | Details |
|---|---|---|---|
| **Reader error actions, HUD & settings cleanup** (`reader_screen.dart`, `tap_zone_overlay.dart`) | High | L | Add **Choose another source** directly in `_ErrorView`; upgrade end-of-chapter `_footer` into a crisp end-of-chapter card; group `_openSettings()` cleanly (Reading mode with "remembered per title" note, Layout & Progress, Taps & Zoom) without bloating memory or frame times; enable tap guide access for Long Strip too; improve dark-on-black contrast (`>= 4.5:1`). |
| **Discover scope, partial-failure retry & quick add** (`discover_screen.dart`, `discover_source_browser.dart`, `metadata_filter_sheet.dart`) | High | M | Surface clear active-source scope, add inline **Retry** on partial source failures, streamline `showSourceSeriesPreview` primary actions (1-tap Add vs Start reading), and group advanced doujinshi/booru metadata fields behind a collapsible section in `MetadataFilterSheet` with a proper sheet header and `Clear all`. |
| **Chapters screen jump-to-chapter & scanlator affordances** (`chapters_screen.dart`) | Med | M | Add quick jump-to-chapter button, visible active-scanlator filter pill + reset, clearer read/unread/downloaded icon+text badges, and less crowded trailing actions on 360 dp widths. |
| **Source picker skeletons & retry** (`source_picker_screen.dart`) | Med | S | Add loading skeletons, per-source **Retry** button on errors, and a direct button to open `ExtensionStoreScreen` when no extensions are installed. |

### Release 3 — Settings, Stats, Updates, Extensions, Incognito & Accessibility Pass
*Focus: Complete secondary screens, unify naming, verify TalkBack/200% font scale/tablet layouts, and add targeted widget tests.*

| Item | Impact | Effort | Details |
|---|---|---|---|
| **Settings grouping, Reading defaults & Search** (`profile_screen.dart` → Settings) | High | M | Group into **Appearance**, **Reading** (global reader defaults), **Reading language**, **Sources & Extensions**, **Downloads & Storage**, **Notifications** (live permission status), **Privacy (Incognito)**, **Data (Import/Export)**, **About**; show current-value subtitles on every row; add settings search; unify `Panel` / `Settings` naming (`README.md`, `app.dart`, `profile_screen.dart`). |
| **Stats hero clarity & accessibility** (`stats_screen.dart`, `bar_chart.dart`) | Med | M | Lead with Streak, Chapters (14d/total), and Time reading; add chart labels/units, empty/new-user guidance, flexible row widths for 200% text scaling, and `Semantics` for bars and breakdowns. |
| **Updates grouping & check button** (`updates_screen.dart`) | Med | S | Group alerts by `Today` and `Earlier`, add explicit `Check now` action in empty state/menu, and improve unread indicator beyond a color dot. |
| **Extension store clarity & feedback** (`extension_store_screen.dart`) | Med | S | Plain-language intro explaining third-party repos, Keiyoushi quick-add from empty state, clear Installed / Updates / Available states, and explicit uninstall confirmation/feedback. |
| **Incognito parity & indicator** (`incognito_screen.dart`, `privacy_screen.dart`) | Med | M | Align Incognito cards/sheet with `AppRadius`/`AppSpace` tokens and add a clear, discreet "Incognito active — hidden from Library, History & Stats" indicator. |
| **Full accessibility, 200% scale & tablet pass + tests** (`test/`) | High | M | Fix remaining `<48 dp` tap targets, add `Semantics` across covers/buttons/charts, verify `200%` text scale and `360 dp` → tablet layouts, and add widget tests for onboarding, empty states, settings grouping, entry sheet order, and reader HUD/error actions. |
