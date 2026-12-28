# MyReadList (Flutter)

Track and read the manga, manhwa, manhua and comics you follow. Started as a
Flutter rebuild of the MyReadList web app; since 2.0 it works fully on the
phone with no account, and can read chapters in the app.

## Versioning

The version is set in one place: `version:` in `pubspec.yaml`. Android's
`versionName` / `versionCode` and the APK name (`Panel-<version>.apk`) come
from it. The format is `MAJOR.MINOR.PATCH+BUILD`. Bump it in every release:

| What changed | Bump | Example (from 2.1.1+12) |
|---|---|---|
| Major update: big redesign, breaking change (old data or links need migrating) | +1.0.0 | 3.0.0+13 |
| Minor update: a new feature | +0.1.0 | 2.2.0+13 |
| Bugs & errors fixed only | +0.0.1 | 2.1.2+13 |

- A bigger bump resets the numbers after it to 0 (2.1.1 → 2.2.0, not 2.2.1).
- If a release has a mix of changes, use the biggest one.
- `BUILD` (the number after `+`) always goes up by 1, whatever changed.
  Android refuses to install an update whose build number isn't higher than
  the installed one.

Current: **3.9.15+53**. New: Fix wrong chapter counts, stuck reading progress, and automatic library repair.

Previous: **3.9.14+52**. New: (describe this release)

Previous: **3.9.13+51**. New: (describe this release)

Previous: **3.9.12+50**. New: (describe this release)

Previous: **3.9.11+49**. New: (describe this release)

Previous: **3.9.10+48**. New: Fix background chapter list refreshing for linked titles regardless of status to ensure total and latest chapters update automatically.

Previous: **3.9.9+47**. New: Fix chapter removal and lowering accounting in Stats: resetting chapter to 0 keeps Stats and adds a reread, while lowering to a value above 0 takes chapters off Stats.

Previous: **3.9.8+46**. New: Add automatic transient-load retry in reader, fix source picker scrolling with reduced motion, and add Mark as unread to chapter multi-select.

Previous: **3.9.7+45**. New: Add automatic transient-load retry in reader to prevent false chapter errors.

Previous: **3.9.7+45**. New: Add automatic transient-load retry in reader to prevent false chapter errors.

Previous: **3.9.6+44**. New: Add smooth tab change transition.

Previous: **3.9.5+43**. New: Format reading time as 00d 00h 00m.

Previous: **3.9.4+42**. New: Format reading time as 00Hr:00Mins and center it in its stats box.

Previous: **3.9.3+41**. New: Suppress Cupertino deprecation warnings and clean up code.

Previous: **3.9.2+40**. New: Clean up unused imports and fields.

Previous: **3.9.1+39**. New: Removed annoying new-chapter snackbar alerts.

Previous: **3.9.0+38**. New: iOS 17/18 native design system, colors, shared components, and navigation.

Previous: **3.8.1+37**. New: iOS-style colors and critically damped motion.

Previous: **3.8.0+36**. New: EntrySheet chapter counter refactoring and chapter capping unit test.

Previous: **3.7.1+35**. New: Fix chapter notification delivery, reader background resume loading, stats and legal terms tab visibility, and refresh indicators.

Previous: **3.7.0+34**. New: Design tokens, adaptive navigation, and WCAG contrast updates.

Previous: **3.6.0+33**. New: Play/sideload flavor split, Play-safe permissions and extension isolation, release signing/AAB scaffolding, and backup exclusions.

Previous: **3.5.0+31**. New: Native Apple iOS UI/UX overhaul featuring translucent frosted tab bar, tactile press micro-interactions with spring physics, splash-free NoSplash theme, tonal layering surfaces, and iOS-style navigation chrome.

Previous: **3.4.0+30**. New: Apple-inspired dark/light theme tokens, optical typography and tabular numbers, reduced-motion support across motion primitives and reader HUD, `ValueNotifier`-driven `ReaderZoom`, edge-to-edge system bars and launch backgrounds on Android and iOS, squircle surfaces, `TactilePress` micro-interactions, and safe-area sheet padding.

Previous: **3.3.3+29**. New: Apple-style navigation chrome with hairline top borders, UI motion and theme enhancements (`Panel-all.patch`), frosted glass reader bars, non-blocking chapter loading, tactile press effects, bug fixes for download directory existence checks, AppLifecycleListener safety in widget tests, and entry sheet title casing.

Previous: **3.2.0+24**. New: Discover has one **Filters** sheet (genres and tags included) instead of separate Genre and Filters chips, in both Main and Incognito; sources hidden by your language filter are named as such instead of as "can’t filter by genre", and repeated source names are listed once; Incognito Discover follows your reading language.

Previous: **3.1.0+23**. New: redesigned Incognito series detail bottom sheet with full entry management capabilities (cover display, inline title renaming, chapter stepper, rereads counter, new chapters tracking, auto-download, and reading links, fully isolated in Incognito mode).

Previous: **3.0.0+22**. New: metadata filtering (tags, exclusions, numeric range filter sheet), smart release predictions & Smart Updates for Incognito series, native biometric auth/network refactoring, extension memory limits & JS engine safety, directory auto-pruning utility, reader performance & caching optimizations (`BrowseCache`, active page priority), continue-reading sync improvements, and updated legal/privacy terms & contact email (`kanzeki69@gmail.com`).

Previous: **2.9.1+21**. New: Incognito remembers your grid or list choice across restarts. Previously (2.9.0): edge tap zones (tap either side edge for the next page), reading progress (chapter · page · %) shown at the bottom of the reader, moved Incognito from the bottom bar into Settings (no tab switch), and removed the PIN lock (Hide Lock) and the Finished per month stats.

Previous: **2.8.0+19** — genre search with clear button and shorthand support, hide Incognito tab switch in Privacy settings, 18+ extension detection with "Move to Incognito" or "Dismiss" tips, 2:3 CoverGrid ratio across UI, refined Stats tiles and progress line status bars, duplicate entry prevention, move to Incognito from entry sheet, saved badges in Discover and saved views, quick-add button in preview sheet, pinned Saved/Discover switcher in app bar and Incognito scroll-to-top, chapter page count display, infinite scrolling and result counts in Incognito browser, Incognito layout controls (grid/list, sort, type filter, search), Open random dice button on all four views, long-press title copying, and reader progress bar option.

Previous: **2.7.0+18** — typo-tolerant search and genre/tag discovery, pinned search bars on Library/To Read/Discover with Scroll-to-Top, Latest default sort across sources, Incognito tab with fingerprint/biometric lock, secret saving, secret Discover, and all-languages Incognito scope (with reading timer accounting), RTL default for doujinshi/artist categories, seamless paged next-chapter advance, real-time scroll/scrub position feedback, auto-hide reader menu, auto-mark Reread on manual reset to 0, skeleton loading placeholders, interactive 3x3 Tapping Guide Overlay, and refined dark neutral UI craft with one flat accent.

Previous: **2.5.0+16** — New performance and reader enhancements: startup speed and loading screen optimization with deferred background initialization, strict concurrency limits and rate-limiting on network requests and background cover scanning to prevent FPS drops and phone heating, optimized update and cover discovery with batching and timestamps, lazy chapter loading during reading with aggressive off-screen cache eviction to conserve RAM and GPU, refined reader tapping zones (left/right tap for page turning, center tap for toggling UI/controls), enhanced pinch-to-zoom support with smooth panning and double-tap reset, persistent cover art across quits and logins, tactile UI interactions with smooth continuous corners (squircles), momentum/inertial glide and rubber-band edge resistance scroll physics.

Previous: **2.4.0+15** — Updates moved from the bottom bar to a bell
at the top of Library, To Read, Discover and Stats; Discover browses and
searches **all** your sources at once (MangaDex and installed extensions,
replacing the AniList view) with Trending / Popular / Top on every source,
a genre filter, a scroll-to-top button, and long-press (or the preview's
"Remove from list") to remove a title; chapters can be starred as
favorites and the chapter list filtered to them; opening the reader on a
To Read title moves it into your library; titles with no cover take the
one from the source they're read from; a Legal terms & disclaimer page
(Settings → About, also shown once on first run). Stats: deleting a title
or lowering its chapter count takes those chapters off (the totals and the
daily chart), while adding a reread and clearing the count keeps the
chapters already read. The Reading / Finished / Chapters cards above the
library were removed (they're on Stats).

Previous: **2.3.0+14** — the reader loads every page of a chapter in
the background as soon as you open it, so pages are ready before you reach
them; finishing a chapter records it as read exactly once (and marks
chapters without a number as read too); covers are decoded at the size
they're shown and long lists rebuild less, so scrolling uses less memory;
Updates is now the first tab (the app still opens on Library). Also: a slow
extension site now says "taking too long" instead of a raw error, and the
app opens faster.

Previous: **2.2.0+13** — Discover can search MangaDex or any installed
extension and add a title linked to it; the Extension store's language
filter is remembered and also applies to Installed, Discover and the source
picker. Also includes the 2.1.1 fixes ("Choose another source" crash,
"uses its own site layout" for downloaded extensions, zstd extensions such
as Asura Scans) and the file_picker 13 / flutter_local_notifications 23
updates.

## No account needed (2.0)

Panel 2.0 has **no accounts, passwords or app lock**. It opens straight into
your library and keeps everything on the phone: the list, progress, Stats,
the Updates tab, reading sources and downloads. Supabase, `env.json` and the
`--dart-define-from-file` flag are no longer needed (you can delete
`env.json`; `supabase_*.sql` are only kept for reference).

**Upgrading from 1.x:** on first launch Panel copies the list it had saved on
the phone for your account (including changes that hadn't synced) into local
storage, plus your Updates tab. Stats history that only existed on the server
isn't copied; new reading is counted from now on. If you used a different
phone, export from the web app and use Settings → Import titles.

## Offline mode

Everything works with no connection: browsing and editing the library,
Resume, chapter lists you've opened before (saved on the phone), the
scanlator filter, the extension store (last copy of each repo is saved) and
**reading downloaded chapters**. Online extras catch up automatically when
the connection is back: new-chapter checks, missing covers, fresh chapter
lists, repo updates and queued downloads. **Covers** are saved on the phone
the first time they load (every cover in your list is saved in the
background), so cover art shows offline too. When the connection drops a
short toast says so, and a small cloud icon sits in the library header
until it's back (tap it to try again).

## Reading modes (2.1)

The reader has three layouts, picked in reader settings (the button at the
top right of the reader): **Paged (Right to Left)**, **Paged (Left to
Right)** and **Long Strip**. In the paged modes, swipe, tap the left or
right side, or use the arrow keys to turn pages. Each title opens in the
default for its type (manga right to left; manhwa, manhua and webtoons as a
long strip; everything else left to right) until you pick a mode for it,
which is then remembered for that title.

## Reading in the app (2.0)

- **Resume** replaces the old +1 button on every card, grid card and the
  title sheet. It opens the reader at the chapter and page where you stopped.
  If you finished that chapter it opens the next one; if you never used the
  reader it opens the first chapter after the one your library says you're
  on (or chapter 1). Reaching the end of a chapter moves your library
  progress forward (and counts in Stats). The −/+ stepper in the title sheet
  is still there for fixing progress by hand.
- **Sources:** the first time, pick where to read a title. Panel searches
  MangaDex and the sites of your installed extensions side by side; "More
  sources" adds any other site from your repos. Change it any time from the
  title's Chapters screen. Your chapter number is kept when you switch.
- **Scanlator filter:** on the Chapters screen, tap groups to hide/show them
  (long-press = only that group). Resume and "next chapter" follow it, and
  when several groups did the same chapter the one you were reading wins.
- **How sources work:** Panel can't run Mihon/Tachiyomi extension APKs. It
  reads MangaDex through its public API, and reads extension *sites* directly
  when they use the common Madara or MangaThemesia themes (a large share of
  the Keiyoushi list). Sites behind Cloudflare checks or with app-only APIs
  show an error — pick another source for those titles.

## Downloads (2.0)

Download single chapters (the icon on each chapter, or in the reader) or
"Download unread / all" from the Chapters screen menu. Chapters go only to
the phone, in Panel's own folder:

```
Android/data/com.readlist.panel/files/Panel Downloads/<Title>/<Chapter (Group)>/001.jpg …
```

That folder belongs to the app, so **no storage permission is needed on any
Android version** (scoped-storage safe; nothing was added to the manifest).
A `.nomedia` file keeps pages out of the gallery. Android deletes this folder
if Panel is uninstalled. Downloads run one at a time with a quiet progress
notification, survive app restarts, and pause/resume with the connection.
Settings → Downloads shows space used and can delete everything.

## What changed from the web app (UI/UX)

| Before (web) | Now (Flutter) |
| --- | --- |
| Tabs + header buttons for stats/profile dialogs | Bottom navigation: Library · To Read · Discover · Stats · Profile |
| "New title" placeholder rows you rename inline | **Add title** sheet: search AniList (cover, author, chapters filled in) or add manually |
| Small +/- buttons in a table | **Resume** button on every card (opens the in-app reader where you stopped), full chapter stepper (+1 / +5 / type exact) in the detail sheet |
| Delete via menu | **Swipe left to delete, with Undo** |
| Status/type dropdowns | Colored status chips with counts, type filter chip, sort menu, list/grid toggle |
| Drag rows on desktop only | "My order" sort enables drag-to-reorder on phones |
| Stats in a dialog | Stats tab: headline numbers, 14-day chapters chart with streak, finished-per-month chart, status and type breakdowns |
| Discover grid | Trending / Popular / Top with Manga / Manhwa / Manhua filters, infinite scroll, rank and score badges, preview sheet with synopsis |
| — | Light / dark / system theme, offline cache for instant start, sync-error banner with retry, skeleton loading, empty states |

Small behavior niceties: reading a To Read title moves it to Reading;
marking a title Finished jumps the chapter to the total if it's known.

Stats follow the same rules as before (a move into Finished or an extra
reread counts as a finish; chapters going up count as read that day), now
saved on the phone.

## Project layout

```
lib/
  main.dart, app.dart        entry point, theme (opens straight to the library)
  config.dart                app settings (support email, downloads folder)
  theme.dart                 colors, typography, status colors
  models/entry.dart          Entry, EntryType, EntryStatus, SearchResult
  models/reader.dart         ChapterInfo, ReadingLink, reading order helpers
  services/local_store.dart  the list + stats, saved on the phone
  services/sources/          MangaDex + Madara/MangaThemesia site readers
  services/downloads.dart    downloads folder layout
  services/chapter_cache.dart  saved chapter lists (offline)
  state/providers.dart       Riverpod state (list, filters, stats)
  state/reader.dart          sources, per-title links, chapter lists, Resume
  state/downloads.dart       download queue
  screens/                   list (library + to read), discover, stats,
                             updates, settings, chapters, source picker, reader
  widgets/                   cards, sheets, charts, shared bits
test/                        parser, model and widget tests
```

## New chapters (1.8)

Titles you're **Reading** are linked to MangaDex (exact title match, or pick
the series yourself in a title's sheet → *New chapters*). Linking also gives
the accurate cover. Every 5 hours, only when the phone is online, Panel checks
the newest English chapter and:

- shows a **+N** badge on the card when you're behind
- sends a notification when a new chapter comes out

Runs in the background on Android (WorkManager — Android may delay it a little
to save battery) and also when the app is opened if 5 hours have passed.


## Updates tab and extension store (1.9)

- **Less clutter:** checking for new chapters, finding covers and slow syncs
  no longer show banners in the list. They show as a quiet notification with
  a progress bar (no sound) and disappear when done. Only "You're offline"
  still shows in the list.
- **Updates tab:** every new-chapter alert is saved here (one per series,
  newest first). Tap one — or the notification itself — to open that series.
  Swipe to remove, *Mark all as read*, pull down to check now. The tab shows
  a badge with the unread count.
- **Extension store** (Profile → Extensions): paste a repo link such as
  `https://github.com/keiyoushi/extensions/raw/repo/index.pb`, then browse,
  install, update or uninstall Mihon / Tachiyomi extensions (Android installs
  them as separate apps, like Mihon does).
- **Covers from extensions:** when AniList and MangaDex have no cover, Panel
  searches the sites of your installed extensions and uses the cover next to
  an exact title match. Panel can't run extension code itself, so this works
  on sites with a normal search page (most WordPress-style manga sites) and
  skips sites behind Cloudflare checks.

No database changes. Run `flutter pub get` once (adds the `html` package).

## Support, Contact & Legal Notices

- **Contact & Support Email:** `kanzeki69@gmail.com` ([mailto:kanzeki69@gmail.com](mailto:kanzeki69@gmail.com))
- **Attribution & Third-Party Code:** Ported extension loader and bridge interfaces (`eu.kanade.tachiyomi`, `mihon.core`) derived from [Mihon](https://github.com/mihonapp/mihon) (Copyright Mihon Open Source Project, Apache License 2.0).
- **Third-Party Services:** Content in Discover and reader chapters are provided directly by user-configured third-party sources and services (MangaDex, AniList, extension repositories).
- **Privacy & Disclaimer:** Panel operates strictly on-device with no remote servers or telemetry. Content legality, accuracy, and compliance remain the sole responsibility of user-selected sources.


