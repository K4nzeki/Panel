# Graph Report - Panel-master  (2026-12-03)

## Corpus Check
- 230 files · ~135,725 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 33 file(s) not represented in the graph (top: .xml 10, (none) 4, .plist 4)

## Summary
- 3672 nodes · 5768 edges · 153 communities (114 shown, 39 thin omitted)
- Extraction: 99% EXTRACTED · 1% INFERRED · 0% AMBIGUOUS · INFERRED: 30 edges (avg confidence: 0.82)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- Community 0
- Community 1
- Community 2
- Community 3
- Community 4
- Community 5
- Community 6
- Community 7
- Community 8
- Community 9
- Community 10
- Community 11
- Community 12
- Community 13
- Community 14
- Community 15
- Community 16
- Community 17
- Community 18
- Community 19
- Community 20
- Community 21
- Community 22
- Community 23
- Community 24
- Community 25
- Community 26
- Community 27
- Community 28
- Community 29
- Community 30
- Community 31
- Community 32
- Community 33
- Community 34
- Community 35
- Community 36
- Community 37
- Community 38
- Community 39
- Community 40
- Community 41
- Community 42
- Community 43
- Community 44
- Community 45
- Community 46
- Community 47
- Community 48
- Community 49
- Community 50
- Community 51
- Community 52
- Community 53
- Community 54
- Community 55
- Community 56
- Community 57
- Community 58
- Community 59
- Community 60
- Community 61
- Community 62
- Community 63
- Community 64
- Community 65
- Community 66
- Community 67
- Community 68
- Community 69
- Community 70
- Community 71
- Community 72
- Community 73
- Community 74
- Community 75
- Community 76
- Community 77
- Community 78
- Community 79
- Community 80
- Community 81
- Community 82
- Community 83
- Community 84
- Community 85
- Community 86
- Community 87
- Community 88
- Community 89
- Community 90
- Community 91
- Community 92
- Community 93
- Community 94
- Community 95
- Community 96
- Community 97
- Community 98
- Community 99
- Community 100
- Community 101
- Community 102
- Community 103
- Community 104
- Community 105
- Community 106
- Community 107
- Community 108
- Community 109
- Community 110
- Community 111
- Community 112
- Community 113
- Community 114
- Community 115
- Community 116
- Community 117
- Community 118
- Community 119
- Community 120
- Community 121
- Community 122
- Community 123
- Community 124
- Community 125
- Community 126
- Community 127
- Community 128
- Community 129
- Community 130
- Community 131
- Community 132
- Community 133
- Community 134
- Community 135
- Community 136
- Community 137
- Community 138
- Community 139
- Community 140
- Community 142
- Community 143
- Community 144
- Community 145
- Community 146

## God Nodes (most connected - your core abstractions)
1. `entriesProvider` - 41 edges
2. `HttpSource` - 40 edges
3. `sharedPrefsProvider` - 40 edges
4. `readingLinksProvider` - 40 edges
5. `SManga` - 39 edges
6. `SChapter` - 33 edges
7. `Source` - 27 edges
8. `MangasPage` - 27 edges
9. `Page` - 22 edges
10. `downloadsProvider` - 22 edges

## Surprising Connections (you probably didn't know these)
- `main` --references--> `downloadsProvider`  [EXTRACTED]
  test/incognito_downloads_test.dart → lib/state/downloads.dart
- `main` --references--> `privateEntriesProvider`  [EXTRACTED]
  test/grid_removal_test.dart → lib/state/reader.dart
- `_Api` --inherits--> `MangaDexService`  [EXTRACTED]
  test/chapter_refresh_test.dart → lib/services/mangadex.dart
- `_Reader` --implements--> `ReaderSource`  [EXTRACTED]
  test/genre_support_test.dart → lib/services/sources/reader_source.dart
- `_Src` --implements--> `BrowsableSource`  [EXTRACTED]
  test/genre_support_test.dart → lib/services/sources/reader_source.dart

## Import Cycles
- None detected.

## Communities (153 total, 39 thin omitted)

### Community 0 - "Community 0"
Cohesion: 0.01
Nodes (158): _active, _activity, _appendNext, _applyMode, aspect, _aspects, _attempt, _bankClock (+150 more)

### Community 1 - "Community 1"
Cohesion: 0.02
Nodes (108): 0, add, adoptCover, all, altTitles, _brokenTimer, bumpChapter, canReorder (+100 more)

### Community 2 - "Community 2"
Cohesion: 0.02
Nodes (80): aheadOfReader, apk, available, bumpChapter, _byId, caughtUp, chapter, chapterButtonLabel (+72 more)

### Community 3 - "Community 3"
Cohesion: 0.03
Nodes (70): all, _anchor, append, at, before, bookmarkAheadOf, byNumber, ChapterStrip (+62 more)

### Community 4 - "Community 4"
Cohesion: 0.03
Nodes (65): added, allSources, bad, BrowseHit, browseNotes, byName, child, _clearGenre (+57 more)

### Community 5 - "Community 5"
Cohesion: 0.03
Nodes (66): ApkBridge, ApkMangasPage, available, baseUrl, browse, browseWith, _cachedFilters, _call (+58 more)

### Community 6 - "Community 6"
Cohesion: 0.03
Nodes (57): _awaitingFile, _broken, bytes, client, CoverCache, _defaultClient, _dir, _download (+49 more)

### Community 7 - "Community 7"
Cohesion: 0.04
Nodes (53): _Activity, _activityKey, addBackgroundPatch, addBackgroundPatches, addReadingSeconds, applyPatch, applyPatches, b (+45 more)

### Community 8 - "Community 8"
Cohesion: 0.04
Nodes (46): _anim, _animateTo, build, child, _clamp, clampZoomOffset, content, createState (+38 more)

### Community 9 - "Community 9"
Cohesion: 0.04
Nodes (43): _animateTo, applyPhysicsToUserOffset, applyTo, AppMotion, base, build, carriedMomentum, child (+35 more)

### Community 10 - "Community 10"
Cohesion: 0.04
Nodes (47): activeDone, activeId, activeTotal, _cancel, cancelAll, chapter, chaptersToAutoDownload, _client (+39 more)

### Community 11 - "Community 11"
Cohesion: 0.06
Nodes (4): DeviceAuth, BiometricPrompt.AuthenticationCallback, MainActivity, NetworkState

### Community 12 - "Community 12"
Cohesion: 0.04
Nodes (46): action, animation, blur, c, child, children, color, copyTitle (+38 more)

### Community 13 - "Community 13"
Cohesion: 0.04
Nodes (46): activityAt, author, averageScore, banked, chapter, chaptersBanked, copyWith, coverUrl (+38 more)

### Community 14 - "Community 14"
Cohesion: 0.04
Nodes (48): _adultName, apkUrl, _b, baseUrl, bytes, _client, ContentRating, ExtensionRepoException (+40 more)

### Community 15 - "Community 15"
Cohesion: 0.04
Nodes (48): attempt, browsable, browse, browseFiltered, browseGenres, BrowsePage, browseWith, bytes (+40 more)

### Community 16 - "Community 16"
Cohesion: 0.05
Nodes (44): ReadingLink, action, active, allOn, build, chapter, _ChaptersBody, _ChapterTile (+36 more)

### Community 17 - "Community 17"
Cohesion: 0.04
Nodes (46): altTitles, _api, chapter, chapterFeed, chapterPages, _client, _coverFileName, coverHost (+38 more)

### Community 18 - "Community 18"
Cohesion: 0.04
Nodes (46): ApkExtensions, addRepo, apk, ApkExtensionsNotifier, _autoRefreshInterval, _cacheFile, _channel, _client (+38 more)

### Community 19 - "Community 19"
Cohesion: 0.05
Nodes (39): a, apkSize, apkUrl, AppRelease, _channel, checkForUpdate, _client, currentVersion (+31 more)

### Community 20 - "Community 20"
Cohesion: 0.06
Nodes (38): SourceSeries, build, DiscoverScreen, _DiscoverScreenState, loadMore, _source, _add, build (+30 more)

### Community 21 - "Community 21"
Cohesion: 0.05
Nodes (39): _adapter, base, browse, chapters, _client, fetchPage, fromExt, genreSlug (+31 more)

### Community 23 - "Community 23"
Cohesion: 0.07
Nodes (38): _add, _AddRepoDialog, _AddRepoDialogState, build, _busy, createState, dispose, error (+30 more)

### Community 24 - "Community 24"
Cohesion: 0.06
Nodes (35): SearchResult, _added, _AddTitleSheet, _AddTitleSheetState, _author, _chapter, controller, createState (+27 more)

### Community 25 - "Community 25"
Cohesion: 0.05
Nodes (37): dependencies, archive, file_picker, flutter, flutter_local_notifications, flutter_riverpod, html, http (+29 more)

### Community 26 - "Community 26"
Cohesion: 0.07
Nodes (20): main, page, main, action, browse, calls, excludeOnly, main (+12 more)

### Community 27 - "Community 27"
Cohesion: 0.09
Nodes (10): ChapterCache, SChapter, SChapterImpl, SMangaUpdate, ResolvableSource, UriType, Chapter, Manga (+2 more)

### Community 28 - "Community 28"
Cohesion: 0.05
Nodes (34): BrowseSort, _all, _apply, _artists, build, _characters, children, _circles (+26 more)

### Community 29 - "Community 29"
Cohesion: 0.05
Nodes (35): activeCount, activeTagToken, CompareOp, completeTagToken, copyWith, empty, excludeTags, hashCode (+27 more)

### Community 30 - "Community 30"
Cohesion: 0.06
Nodes (31): _authenticating, _authError, _browser, build, controller, createState, dispose, entry (+23 more)

### Community 31 - "Community 31"
Cohesion: 0.06
Nodes (29): SourceManga, action, allowEmpty, allowRemove, confirm, controller, createState, destructive (+21 more)

### Community 32 - "Community 32"
Cohesion: 0.07
Nodes (24): MangaDexException, asked, fetchImage, id, image, main, _png, main (+16 more)

### Community 33 - "Community 33"
Cohesion: 0.06
Nodes (28): add, Background, _BatchedPatches, callbackDispatcher, _chapterChannel, chaptersProgressId, coversProgressId, downloadProgressId (+20 more)

### Community 34 - "Community 34"
Cohesion: 0.08
Nodes (35): build, MyReadListApp, pickReadingSource, resumeReading, _longPress, build, ProfileScreen, _run (+27 more)

### Community 35 - "Community 35"
Cohesion: 0.06
Nodes (27): _PinnedDiscoverSearchHeader, _anim, _body, child, counts, createState, dispose, initState (+19 more)

### Community 36 - "Community 36"
Cohesion: 0.07
Nodes (19): dir, main, make, names, now, card, incognito, list (+11 more)

### Community 37 - "Community 37"
Cohesion: 0.09
Nodes (29): _dismissTapGuide, _maybeShowInitialTapGuide, AutoDownloadNotifier, build, _readQueue, IncognitoExtensionsNotifier, _load, _saveUrls (+21 more)

### Community 38 - "Community 38"
Cohesion: 0.07
Nodes (21): deleted, pruneDir, _chapters, _entry, _link, main, c, ch (+13 more)

### Community 39 - "Community 39"
Cohesion: 0.12
Nodes (4): CatalogueSource, FilterList, MangasPage, awaitSingle()

### Community 40 - "Community 40"
Cohesion: 0.06
Nodes (29): _attr, buf, cellRe, _cellValue, clean, _columnIndex, _firstSheetPath, _joinText (+21 more)

### Community 41 - "Community 41"
Cohesion: 0.06
Nodes (30): all, approximate, byMs, dates, _day, due, fresh, gapDays (+22 more)

### Community 42 - "Community 42"
Cohesion: 0.06
Nodes (30): ChapterInfo, chapter, chapterDir, complete, delete, deleteAll, dir, downloadedAt (+22 more)

### Community 43 - "Community 43"
Cohesion: 0.06
Nodes (29): attempt, busyWithPriority, cache, _decode, _dir, dispose, _disposed, _fetch (+21 more)

### Community 44 - "Community 44"
Cohesion: 0.06
Nodes (30): chapter, _chapterNames, _Cols, delim, entries, errors, exact, field (+22 more)

### Community 45 - "Community 45"
Cohesion: 0.07
Nodes (15): AppScrollBehavior, getScrollPhysics, _, main, prefs, _ackKey, build, LegalScreen (+7 more)

### Community 46 - "Community 46"
Cohesion: 0.08
Nodes (22): _concurrency, entry, fillCovers, _inFlightRun, interval, isDue, lastCheck, _lastKey (+14 more)

### Community 47 - "Community 47"
Cohesion: 0.08
Nodes (21): _client, _cooldownDuration, empty, ExtensionCoverFinder, find, _find, _imageUrl, _inFlight (+13 more)

### Community 48 - "Community 48"
Cohesion: 0.09
Nodes (12): _bytes, _int, main, out, _str, _varint, x, main (+4 more)

### Community 49 - "Community 49"
Cohesion: 0.08
Nodes (24): _allTried, cancel, _cancelled, concurrency, count, done, edgeOrder, failed (+16 more)

### Community 50 - "Community 50"
Cohesion: 0.08
Nodes (25): _Banner, _SavedPill, _ChapterBreak, _EdgeError, _EdgeNote, _ErrorView, _HudSlide, SquircleClip (+17 more)

### Community 51 - "Community 51"
Cohesion: 0.08
Nodes (25): AniListException, AniListService, apiValue, _client, discover, DiscoverPage, _discoverQuery, DiscoverSort (+17 more)

### Community 52 - "Community 52"
Cohesion: 0.08
Nodes (18): chapters, forUrl, pages, search, SiteAdapter, chapters, _clean, _closest (+10 more)

### Community 53 - "Community 53"
Cohesion: 0.08
Nodes (21): at, ChapterCache, ChapterPagesCache, clear, _dir, _entries, _file, fileKey (+13 more)

### Community 54 - "Community 54"
Cohesion: 0.15
Nodes (8): HttpException, asObservable(), Producer, asObservableSuccess(), await(), Callback, awaitSuccess(), newCachelessCallWithProgress()

### Community 56 - "Community 56"
Cohesion: 0.08
Nodes (20): _api, browse, browseWith, chapters, genres, id, imageHeaders, implements (+12 more)

### Community 57 - "Community 57"
Cohesion: 0.12
Nodes (23): Entry, ChaptersScreen, _ScanlatorFilter, _IncognitoEntryTile, _IncognitoGridCard, _IncognitoSeriesMenu, _peekPageList, _mangaDexIdOf (+15 more)

### Community 58 - "Community 58"
Cohesion: 0.08
Nodes (19): _BreakdownRow, child, color, contextLine, count, fraction, icon, label (+11 more)

### Community 59 - "Community 59"
Cohesion: 0.08
Nodes (20): alignLeft, chapterLabel, color, compact, confirmRemoveFromList, context, count, dragHandle (+12 more)

### Community 61 - "Community 61"
Cohesion: 0.11
Nodes (21): _openFromNotification, build, openSeries, UpdatesScreen, inboxProvider, aniListProvider, coverFillProvider, _coverFromCurrentSource (+13 more)

### Community 62 - "Community 62"
Cohesion: 0.09
Nodes (11): e, main, p, 0, line, main, main, change (+3 more)

### Community 63 - "Community 63"
Cohesion: 0.11
Nodes (11): FilterCodec, Filter, CheckBox, Group, Header, Select, Separator, Sort (+3 more)

### Community 65 - "Community 65"
Cohesion: 0.09
Nodes (14): AppTheme, _build, colors, copyWith, dark, lerp, light, of (+6 more)

### Community 66 - "Community 66"
Cohesion: 0.09
Nodes (13): _busy, _bytes, createState, dispose, errors, _fileName, _folderLabel, _import (+5 more)

### Community 67 - "Community 67"
Cohesion: 0.09
Nodes (21): EntryStatus, EntryType, c, chapter, entries, errors, exportPipeLines, lines (+13 more)

### Community 68 - "Community 68"
Cohesion: 0.10
Nodes (13): main, _launch, main, prefs, build, entry, initial, main (+5 more)

### Community 69 - "Community 69"
Cohesion: 0.10
Nodes (14): alert, _AlertTile, context, entry, entryId, list, onDismissed, onTap (+6 more)

### Community 70 - "Community 70"
Cohesion: 0.14
Nodes (3): ProgressListener, ProgressResponseBody, ForwardingSource

### Community 71 - "Community 71"
Cohesion: 0.10
Nodes (11): _built, createState, dispose, _index, initState, _libraryTab, _onNotificationTap, _openedAt (+3 more)

### Community 72 - "Community 72"
Cohesion: 0.13
Nodes (20): build, build, _FilterBar, _Header, ListScreen, _ListScreenState, build, StatsScreen (+12 more)

### Community 73 - "Community 73"
Cohesion: 0.15
Nodes (6): MangaCache, SManga, SMangaImpl, UpdateStrategy, ALWAYS_UPDATE, ONLY_FETCH_ONCE

### Community 75 - "Community 75"
Cohesion: 0.12
Nodes (6): Flutter, AppDelegate, SceneDelegate, RunnerTests, Testing, UIKit

### Community 76 - "Community 76"
Cohesion: 0.13
Nodes (9): build, _IncognitoSources, _PrivacyPolicyCard, PrivacyScreen, incognitoExtensionsProvider, nsfwTipDismissedProvider, AdultExtensionsTip, adultExtensionsToHide (+1 more)

### Community 77 - "Community 77"
Cohesion: 0.11
Nodes (14): _browser, createState, dispose, initState, language, _onScroll, _scroll, selected (+6 more)

### Community 78 - "Community 78"
Cohesion: 0.11
Nodes (17): add, at, ChapterAlert, copyWith, coverUrl, entryId, fromJson, Inbox (+9 more)

### Community 79 - "Community 79"
Cohesion: 0.11
Nodes (16): authenticate, BiometricAuth, BiometricAuthResult, build, canAuthenticate, _channel, dismiss, error (+8 more)

### Community 82 - "Community 82"
Cohesion: 0.12
Nodes (15): BarDatum, build, color, createState, data, height, highlight, label (+7 more)

### Community 83 - "Community 83"
Cohesion: 0.12
Nodes (14): pruneSelection, selectedSeriesProvider, all, build, child, incognito, radius, scope (+6 more)

### Community 84 - "Community 84"
Cohesion: 0.11
Nodes (13): _cacheTtl, _channel, _check, ConnectivityService, _inFlight, invalidate, isOnline, _lastChecked (+5 more)

### Community 86 - "Community 86"
Cohesion: 0.12
Nodes (12): compact, editDistance, FuzzySearch, _genreAliases, knownTags, matchesAny, matchGenreTag, maxTyposForLength (+4 more)

### Community 87 - "Community 87"
Cohesion: 0.12
Nodes (14): byKey, current, existing, ImportPlan, ImportUpdate, incoming, isEmpty, mergedInFile (+6 more)

### Community 88 - "Community 88"
Cohesion: 0.12
Nodes (13): BrowseCache, capacity, clear, dedupe, incognito, _inFlight, _items, key (+5 more)

### Community 89 - "Community 89"
Cohesion: 0.12
Nodes (14): checked, due, isSmartUpdateActive, n, p, since, smartCheckDue, smartCheckQueue (+6 more)

### Community 90 - "Community 90"
Cohesion: 0.25
Nodes (3): WebViewInterceptor, setDefaultSettings(), setUserAgent()

### Community 91 - "Community 91"
Cohesion: 0.17
Nodes (6): getDefaultUserAgentString(), getWebViewMajorVersion(), isOutdated(), isRequestHeaderSafe(), toWebViewHeaders(), WebViewUtil

### Community 92 - "Community 92"
Cohesion: 0.16
Nodes (3): awaitOne(), Subscriber, unsubscribeOnCancellation()

### Community 93 - "Community 93"
Cohesion: 0.13
Nodes (12): dl, downloadCounts, fav, favs, incognitoScope, keep, n, removeSeries (+4 more)

### Community 94 - "Community 94"
Cohesion: 0.13
Nodes (12): AppConfig, downloadsFolder, supportEmail, cleanTags, _key, _load, _m, _max (+4 more)

### Community 95 - "Community 95"
Cohesion: 0.13
Nodes (12): c, ch, chapters, dir, dl, entryId, have, main (+4 more)

### Community 98 - "Community 98"
Cohesion: 0.14
Nodes (10): build, clear, InboxNotifier, _lifecycle, markAllRead, markRead, reload, remove (+2 more)

### Community 99 - "Community 99"
Cohesion: 0.14
Nodes (9): compareTo, _extra, GenreIndex, has, _Item, _items, names, search (+1 more)

### Community 100 - "Community 100"
Cohesion: 0.14
Nodes (10): c, calls, chapterFeed, fail, feed, gate, link, main (+2 more)

### Community 101 - "Community 101"
Cohesion: 0.18
Nodes (12): build, SourceBrowser, SourceBrowserState, HomeShell, _HomeShellState, IncognitoScreen, _ImportSheet, _ImportSheetState (+4 more)

### Community 102 - "Community 102"
Cohesion: 0.19
Nodes (12): _SkeletonList, _SkeletonListState, _PageImage, _PageImageState, SpringValue, _SpringValueState, TactilePress, _TactilePressState (+4 more)

### Community 103 - "Community 103"
Cohesion: 0.14
Nodes (10): Extension on String, build, _code, contains, ContentLanguageNotifier, hidden, _key, l (+2 more)

### Community 104 - "Community 104"
Cohesion: 0.14
Nodes (13): actionForCell, fromKey, isRtl, key, label, preset, _sides, TapAction (+5 more)

### Community 105 - "Community 105"
Cohesion: 0.15
Nodes (10): activity, _banked, _gap, idle, _last, pause, pending, ReadingClock (+2 more)

### Community 106 - "Community 106"
Cohesion: 0.24
Nodes (13): build, initState, _onTapUp, _openSettings, _ReaderScreenState, _singleTap, blurChromeProvider, continuousScrollProvider (+5 more)

### Community 107 - "Community 107"
Cohesion: 0.15
Nodes (10): action, build, config, _neutralTint, _nextTint, onDismiss, _prevTint, TapZoneOverlay (+2 more)

### Community 108 - "Community 108"
Cohesion: 0.27
Nodes (3): ConfigurableSource, preferenceKey(), sourcePreferences()

### Community 110 - "Community 110"
Cohesion: 0.41
Nodes (4): DELETE(), GET(), POST(), PUT()

### Community 111 - "Community 111"
Cohesion: 0.17
Nodes (8): bytes, file, files, lower, name, PickedSheet, pickSheetFile, rows

### Community 112 - "Community 112"
Cohesion: 0.17
Nodes (11): d, diff, h, label, localDayKey, localMonthKey, months, n (+3 more)

### Community 113 - "Community 113"
Cohesion: 0.17
Nodes (11): build, c, ch, entry, fake, initial, link, main (+3 more)

### Community 114 - "Community 114"
Cohesion: 0.18
Nodes (10): analyzer, exclude, include, linter, rules, avoid_print, prefer_const_constructors, prefer_const_declarations (+2 more)

### Community 117 - "Community 117"
Cohesion: 0.29
Nodes (11): ApkSource, MangaDexSource, BrowsableSource, CoverSource, FilterableSource, GenreSource, ImageFetcher, ReaderSource (+3 more)

### Community 118 - "Community 118"
Cohesion: 0.18
Nodes (10): build, kind, m, main, major, next, old, pubspec (+2 more)

### Community 119 - "Community 119"
Cohesion: 0.18
Nodes (10): background_color, description, display, icons, name, orientation, prefer_related_applications, short_name (+2 more)

### Community 122 - "Community 122"
Cohesion: 0.20
Nodes (6): last, _lastRun, now, queue, resetSmartUpdateThrottle, runSmartUpdates

### Community 125 - "Community 125"
Cohesion: 0.22
Nodes (3): _ch, _e, main

### Community 126 - "Community 126"
Cohesion: 0.25
Nodes (5): _ago, _e, main, _now, _weekly

### Community 127 - "Community 127"
Cohesion: 0.29
Nodes (6): nativeNetworkFrom, resetForTest, coverIdOf, parseFeed, parseLatest, parseManga

### Community 129 - "Community 129"
Cohesion: 0.33
Nodes (6): State, DownloadImage, Error, LoadPage, Queue, Ready

### Community 134 - "Community 134"
Cohesion: 0.50
Nodes (3): CachedCoverProvider, CachedPageImage, FetchedImageProvider

### Community 136 - "Community 136"
Cohesion: 0.67
Nodes (3): seriesTagsProvider, build, SeriesTags

## Knowledge Gaps
- **2216 isolated node(s):** `Header`, `Separator`, `Select`, `Text`, `CheckBox` (+2211 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 2549 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **39 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `ExtensionBridge` connect `Community 80` to `Community 96`, `Community 97`, `Community 11`, `Community 60`?**
  _High betweenness centrality (0.065) - this node is a cross-community bridge._
- **What connects `Header`, `Separator`, `Select` to the rest of the system?**
  _2216 weakly-connected nodes found - possible missing edges._
- **Should `Community 0` be split into smaller, more focused modules?**
  _Cohesion score 0.011627906976744186 - nodes in this community are weakly interconnected._
- **Why does `HttpSource` connect `Community 22` to `Community 39`, `Community 81`, `Community 55`, `Community 27`, `Community 60`?**
  _High betweenness centrality (0.034) - this node is a cross-community bridge._
- **Should `Community 1` be split into smaller, more focused modules?**
  _Cohesion score 0.017857142857142856 - nodes in this community are weakly interconnected._
- **Why does `SManga` connect `Community 73` to `Community 39`, `Community 80`, `Community 22`, `Community 55`, `Community 27`, `Community 60`?**
  _High betweenness centrality (0.033) - this node is a cross-community bridge._
- **Should `Community 2` be split into smaller, more focused modules?**
  _Cohesion score 0.023255813953488372 - nodes in this community are weakly interconnected._