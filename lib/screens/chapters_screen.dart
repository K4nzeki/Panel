import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/entry.dart';
import '../models/reader.dart';
import '../services/downloads.dart';
import '../services/mangadex.dart';
import '../services/sources/reader_source.dart' show ReaderSource;
import '../services/sources/mangadex_source.dart';
import '../state/downloads.dart';
import '../state/extensions.dart' show incognitoSourceIdsProvider;
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/motion.dart';
import '../utils/dates.dart';
import '../widgets/common.dart';
import '../widgets/entry_sheet.dart' show confirm, promptNumber;
import 'reader_screen.dart';
import 'source_picker_screen.dart';

// ---------------------------------------------------------------------------
// Entry points used by cards, sheets and lists
// ---------------------------------------------------------------------------

/// The Resume button: opens the reader where you stopped. Picks a source
/// first if the title doesn't have one yet. Works offline from the saved
/// chapter list and downloaded chapters.
Future<void> resumeReading(BuildContext context, WidgetRef ref, Entry entry) async {
  if (ref.read(readingLinksProvider)[entry.id] == null) {
    final picked = await pickReadingSource(context, ref, entry);
    if (!picked || !context.mounted) return;
  }
  final list = await _withSpinner(
      context, ref.read(chaptersProvider(entry.id).notifier).ready());
  if (!context.mounted) return;
  final link = ref.read(readingLinksProvider)[entry.id];
  final current = (ref.read(entriesProvider).value ?? const <Entry>[])
          .where((e) => e.id == entry.id)
          .firstOrNull ??
      entry;
  final target = link == null ? null : resolveResume(current, link, list.chapters);
  if (target == null) {
    // Nothing to open (offline with no saved list, or a filter hides all):
    // the chapter screen explains why.
    await openChapters(context, entry.id);
    return;
  }
  if (target.caughtUp) {
    showSnack(context, "You're caught up — opening the latest chapter.");
  }
  await openReader(context, entry.id, target.order, target.index,
      page: target.page, offset: target.offset);
}

Future<void> openChapters(BuildContext context, String entryId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ChaptersScreen(entryId: entryId)));

/// Previews [series] from Discover: opens its chapters without adding it to
/// any list ([main]: the main list, else Incognito's; that is where Save on
/// the banner puts it). Leaving the chapters screen drops the preview unless it
/// was saved from the banner. Needs the Incognito stand-in only in memory
/// (see [PreviewEntryNotifier]).
Future<void> openPreview(BuildContext context, ReaderSource source,
    SourceSeries series, EntryType type,
    {bool main = false}) async {
  // The caller's own ref may be gone by the time the screen closes.
  final container = ProviderScope.containerOf(context);
  final notifier = container.read(previewEntryProvider.notifier);
  final e = notifier.start(source, series, type, main: main);
  try {
    await openChapters(context, e.id);
  } finally {
    // Only drops it if it is still this preview (a save clears it first).
    if (container.read(previewEntryProvider)?.id == e.id) notifier.discard();
  }
}

/// Opens the reader at [order][index], on [page] and [offset] (0..1 down
/// that page) — the exact spot you stopped at when resuming.
Future<void> openReader(BuildContext context, String entryId,
        List<ChapterInfo> order, int index,
        {int page = 0, double offset = 0}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ReaderScreen(
          entryId: entryId,
          order: order,
          index: index,
          startPage: page,
          startOffset: offset),
    ));

bool _pickerOpen = false;

/// Lets you choose where [entry] is read from. Returns true if one was
/// picked.
Future<bool> pickReadingSource(
    BuildContext context, WidgetRef ref, Entry entry) async {
  // A double tap on "Choose another source" would open two pickers.
  if (_pickerOpen || !context.mounted) return false;
  _pickerOpen = true;
  PickedSource? picked;
  try {
    picked = await Navigator.of(context).push<PickedSource>(
        MaterialPageRoute(builder: (_) => SourcePickerScreen(entry: entry)));
  } finally {
    _pickerOpen = false;
  }
  // The screen that opened the picker may be gone (title removed, list
  // rebuilt): its ref can't be used any more.
  if (picked == null || !context.mounted) return false;
  try {
    ref
        .read(readingLinksProvider.notifier)
        .choose(entry.id, picked.source, picked.series);
  } catch (e) {
    if (context.mounted) showSnack(context, friendlyError(e), error: true);
    return false;
  }
  // No cover yet (or a broken one): take the one from the source it's now
  // read from — the picker already showed it, so no extra lookup.
  unawaited(ref
      .read(entriesProvider.notifier)
      .fillCoverFromSource(entry.id, known: picked.series.coverUrl)
      .catchError((_) {}));
  // Reading on MangaDex also turns on new-chapter alerts for it.
  if (picked.source.id == MangaDexSource.sourceId && !entry.isLinked) {
    unawaited(ref.read(entriesProvider.notifier).linkSource(
          entry,
          SourceManga(
              id: picked.series.key,
              title: picked.series.title,
              coverUrl: picked.series.coverUrl),
          keepCover: entry.coverUrl != null && entry.coverUrl!.isNotEmpty,
        ).catchError((_) {}));
  }
  return true;
}

/// Shows inline progress (a snack bar with a bar, not a blocking dialog) if
/// [f] takes more than a moment.
Future<T> _withSpinner<T>(BuildContext context, Future<T> f) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? shown;
  var done = false;
  final timer = Timer(const Duration(milliseconds: 350), () {
    if (done || messenger == null) return;
    messenger.hideCurrentSnackBar();
    shown = messenger.showSnackBar(const SnackBar(
        duration: Duration(days: 1),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Loading chapters…'),
            SizedBox(height: 8),
            LinearProgressIndicator(),
          ],
        ),
      ));
  });
  try {
    return await f;
  } finally {
    done = true;
    timer.cancel();
    shown?.close();
  }
}

// ---------------------------------------------------------------------------
// Chapters screen
// ---------------------------------------------------------------------------

/// A title's chapters on its source: pick the source, filter by scanlator,
/// read, and download for offline.
class ChaptersScreen extends ConsumerWidget {
  const ChaptersScreen({super.key, required this.entryId});
  final String entryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = findEntry(ref, entryId, watch: true);
    if (entry == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
            icon: Icons.search_off_rounded,
            title: 'Not in your list',
            message: 'This title was removed.'),
      );
    }
    final link = ref.watch(readingLinksProvider.select((m) => m[entryId]));
    if (link == null) {
      return Scaffold(
        appBar: AppBar(title: Text(entry.title)),
        body: EmptyState(
          icon: Icons.travel_explore_rounded,
          title: 'Choose where to read it',
          message: 'Pick MangaDex or one of your extension sites. Panel '
              'remembers your choice and where you stopped.',
          action: FilledButton.icon(
            onPressed: () => pickReadingSource(context, ref, entry),
            icon: const Icon(Icons.search_rounded),
            label: const Text('Choose source'),
          ),
        ),
      );
    }
    return _ChaptersBody(entry: entry, link: link);
  }
}

class _ChaptersBody extends ConsumerStatefulWidget {
  const _ChaptersBody({required this.entry, required this.link});
  final Entry entry;
  final ReadingLink link;

  @override
  ConsumerState<_ChaptersBody> createState() => _ChaptersBodyState();
}

class _ChaptersBodyState extends ConsumerState<_ChaptersBody> {
  final _scroll = ScrollController();
  String? _highlightedKey;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _jumpToChapter(List<ChapterInfo> visible) async {
    if (visible.isEmpty) return;
    final n = await promptNumber(
      context,
      title: 'Jump to chapter',
      initial: widget.entry.chapter > 0 ? widget.entry.chapter : null,
    );
    if (n == null || !mounted) return;
    var bestIdx = -1;
    var bestDiff = double.infinity;
    for (var i = 0; i < visible.length; i++) {
      final num = visible[i].number;
      if (num == null) continue;
      final diff = (num - n).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        bestIdx = i;
      }
    }
    if (bestIdx < 0) {
      showSnack(context, 'Chapters here have no numbers to jump to');
      return;
    }
    final ch = visible[bestIdx];
    setState(() => _highlightedKey = ch.key);
    if (_scroll.hasClients) {
      // Approximate offset past header/cards (~120 dp) + ~72 dp per row.
      final target = (120.0 + bestIdx * 72.0)
          .clamp(0.0, _scroll.position.maxScrollExtent);
      if (AppMotion.reduceMotion(context)) {
        _scroll.jumpTo(target);
      } else {
        unawaited(_scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 350),
          curve: AppMotion.ease,
        ));
      }
    }
    showSnack(context, 'Jumped to ${ch.name}');
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final link = widget.link;
    final c = context.colors;
    final list = ref.watch(chaptersProvider(entry.id));
    final notifier = ref.read(chaptersProvider(entry.id).notifier);
    // Only what this screen shows: not every download progress tick (each
    // tile watches its own chapter's download).
    final waitingForConnection =
        ref.watch(downloadsProvider.select((s) => s.waitingForConnection));
    // Read privately (Discover, Incognito extension): not in your list.
    final private = entry.id.startsWith(privateEntryPrefix);
    final preview = isPreviewId(entry.id);
    final inIncognito = private ||
        ref.watch(incognitoSourceIdsProvider.select((s) => s.contains(link.sourceId)));
    final hasDownloads = !inIncognito &&
        ref.watch(downloadsProvider.select((s) => s.forEntry(entry.id).isNotEmpty));
    final autoDownload =
        ref.watch(autoDownloadProvider.select((s) => s.contains(entry.id)));

    final counts = <String, int>{};
    for (final ch in list.chapters) {
      counts[ch.scanlatorLabel] = (counts[ch.scanlatorLabel] ?? 0) + 1;
    }
    final groups = counts.keys.toList()..sort();
    // A saved filter for a group that's gone would hide everything.
    final active = link.scanlators.where(counts.containsKey).toSet();
    final shown = filterByScanlator(list.chapters, active);
    final favorites = ref.watch(favoriteChaptersProvider
        .select((m) => m[entry.id] ?? const <String>{}));
    final favoritesOnly = ref.watch(favoritesOnlyProvider(entry.id));
    // What the list shows. Reading still moves through every chapter in
    // [shown] (the favorites filter is only for finding chapters).
    final visible = favoritesOnly ? filterFavorites(shown, favorites) : shown;
    final unread = [
      for (final ch in shown)
        if (ch.number == null || ch.number! > entry.chapter) ch,
    ];

    Future<void> download(Iterable<ChapterInfo> chapters) async {
      try {
        final n = ref.read(downloadsProvider.notifier).enqueue(entry, link, chapters);
        if (context.mounted) {
          showSnack(context, n == 0
              ? 'Already downloaded'
              : 'Downloading $n chapter${n == 1 ? '' : 's'}');
        }
      } catch (e) {
        if (context.mounted) showSnack(context, friendlyError(e), error: true);
      }
    }

    // ---- Multi-select ----
    final selected = ref.watch(selectedChaptersProvider(entry.id));
    final selecting = selected.isNotEmpty && !preview;
    final picked = [
      for (final ch in shown)
        if (selected.contains(ch.key)) ch,
    ];
    void clearSelection() =>
        ref.read(selectedChaptersProvider(entry.id).notifier).state = {};
    final selectionBar = AppBar(
      leading: IconButton(
          tooltip: 'Cancel',
          onPressed: clearSelection,
          icon: const Icon(Icons.close_rounded)),
      title: Text('${picked.length} selected'),
      actions: [
        IconButton(
          tooltip: 'Select all',
          onPressed: () => ref
              .read(selectedChaptersProvider(entry.id).notifier)
              .state = {for (final ch in shown) ch.key},
          icon: const Icon(Icons.select_all_rounded),
        ),
        IconButton(
          tooltip: 'Favorite',
          onPressed: () {
            favoriteChapters(ref, entry.id, picked);
            clearSelection();
          },
          icon: const Icon(Icons.star_outline_rounded),
        ),
        IconButton(
          tooltip: 'Mark as read',
          onPressed: () async {
            final n = await markChaptersRead(ref, entry.id, picked);
            clearSelection();
            if (context.mounted) {
              showSnack(context, n == 0
                  ? 'Marked as read'
                  : 'Marked as read · $n download${n == 1 ? '' : 's'} removed');
            }
          },
          icon: const Icon(Icons.done_all_rounded),
        ),
        IconButton(
          tooltip: 'Mark as unread',
          onPressed: () async {
            await markChaptersUnread(ref, entry, picked,
                allSelected: picked.length >= shown.length);
            clearSelection();
            if (context.mounted) showSnack(context, 'Marked as unread');
          },
          icon: const Icon(Icons.remove_done_rounded),
        ),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) async {
            if (v != 'delete') return;
            final have = [
              for (final ch in picked)
                if (ref.read(downloadsProvider).find(entry.id, ch.key) != null)
                  ch.key,
            ];
            if (have.isEmpty) {
              showSnack(context, 'None of these are downloaded');
              return;
            }
            final ok = await confirm(context,
                title: 'Delete ${have.length} download${have.length == 1 ? '' : 's'}?',
                message: 'They are removed from this phone, favorites '
                    'included. The chapters stay in the list.',
                action: 'Delete',
                destructive: true);
            if (ok != true) return;
            final dl = ref.read(downloadsProvider.notifier);
            for (final k in have) {
              await dl.delete(entry.id, k);
            }
            clearSelection();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'delete', child: Text('Delete downloads')),
          ],
        ),
      ],
    );

    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) clearSelection();
      },
      child: Scaffold(
      appBar: selecting ? selectionBar : AppBar(
        title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (visible.isNotEmpty)
            IconButton(
              tooltip: 'Jump to chapter',
              onPressed: () => _jumpToChapter(visible),
              icon: const Icon(Icons.tag_rounded),
            ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'unread':
                  await download(unread.reversed);
                case 'all':
                  await download(shown.reversed);
                case 'delete':
                  final ok = await confirm(context,
                      title: 'Delete downloaded chapters?',
                      message: 'They are removed from this phone.',
                      action: 'Delete',
                      destructive: true);
                  if (ok == true) {
                    await ref.read(downloadsProvider.notifier).deleteEntry(entry.id);
                  }
                case 'auto':
                  final on = !ref.read(autoDownloadProvider).contains(entry.id);
                  await ref.read(autoDownloadProvider.notifier).set(entry.id, on);
                  if (context.mounted) {
                    showSnack(context, on
                        ? 'New chapters of this series download on their own'
                        : 'Auto-download off');
                  }
                case 'source':
                  if (context.mounted) await pickReadingSource(context, ref, entry);
                case 'web':
                  final url = link.seriesUrl;
                  if (url != null) {
                    await launchUrl(Uri.parse(url),
                        mode: LaunchMode.externalApplication);
                  }
              }
            },
            itemBuilder: (_) => [
              if (DownloadStore.supported && !preview) ...[
                PopupMenuItem(
                    value: 'unread',
                    enabled: unread.isNotEmpty,
                    child: Text('Download unread (${unread.length})')),
                PopupMenuItem(
                    value: 'all',
                    enabled: shown.isNotEmpty,
                    child: Text('Download all (${shown.length})')),
                PopupMenuItem(
                    value: 'delete',
                    enabled: hasDownloads,
                    child: const Text('Delete downloads')),
                if (!private)
                  CheckedPopupMenuItem(
                      value: 'auto',
                      checked: autoDownload,
                      child: const Text('Auto-download new chapters')),
                const PopupMenuDivider(),
              ],
              if (!preview)
                const PopupMenuItem(value: 'source', child: Text('Change source')),
              if (link.seriesUrl != null)
                const PopupMenuItem(value: 'web', child: Text('Open in browser')),
            ],
          ),
        ],
      ),
      floatingActionButton: shown.isEmpty || selecting
          ? null
          : FloatingActionButton.extended(
              onPressed: () => resumeReading(context, ref, entry),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(readButtonLabel(entry, link, list.chapters)),
            ),
      body: RefreshIndicator(
        onRefresh: notifier.refresh,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Card(
                  child: ListTile(
                    leading: Icon(Icons.public_rounded, color: c.primary),
                    title: Text(link.sourceName),
                    subtitle: Text(
                      [
                        link.seriesTitle,
                        if (list.fetchedAt != null)
                          'updated ${relativeTime(list.fetchedAt!)}',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TextButton(
                      onPressed: () => pickReadingSource(context, ref, entry),
                      child: const Text('Change'),
                    ),
                  ),
                ),
              ),
            ),
            if (preview)
              SliverToBoxAdapter(
                child: _Banner(
                  icon: Icons.visibility_outlined,
                  text: 'Preview: nothing is saved, not even where you stop. '
                      'Leaving drops it.',
                  action: TextButton(
                    onPressed: () async {
                      final nav = Navigator.of(context);
                      final saved =
                          await ref.read(previewEntryProvider.notifier).save();
                      if (saved == null) return;
                      nav.pushReplacement(MaterialPageRoute<void>(
                          builder: (_) => ChaptersScreen(entryId: saved.id)));
                    },
                    child: const Text('Save'),
                  ),
                ),
              )
            else if (inIncognito)
              SliverToBoxAdapter(
                child: _Banner(
                  icon: Icons.visibility_off_outlined,
                  text: private
                      ? 'Reading privately: not added to your list, history '
                          'or Stats. Only where you stop is remembered.'
                      : 'Incognito source: reading here isn’t added to your '
                          'history or Stats. Only where you stop is remembered.',
                ),
              ),
            if (list.error != null)
              SliverToBoxAdapter(
                child: _Banner(
                  icon: list.error!.offline
                      ? Icons.cloud_off_rounded
                      : Icons.error_outline_rounded,
                  text: switch (list) {
                    final l when l.downloadedOnly =>
                      "You're offline. Showing your downloaded chapters.",
                    final l when l.error!.offline && l.chapters.isNotEmpty =>
                      "You're offline. Showing the chapter list saved on this phone.",
                    final l => l.error!.message,
                  },
                  action: TextButton(
                      onPressed: notifier.refresh, child: const Text('Retry')),
                ),
              ),
            if (waitingForConnection)
              SliverToBoxAdapter(
                child: _Banner(
                  icon: Icons.download_rounded,
                  text: 'Downloads are paused until you are back online.',
                  action: TextButton(
                      onPressed: ref.read(downloadsProvider.notifier).resume,
                      child: const Text('Retry')),
                ),
              ),
            if (groups.length > 1)
              SliverToBoxAdapter(
                child: _ScanlatorFilter(
                  entryId: entry.id,
                  groups: groups,
                  counts: counts,
                  active: active,
                ),
              ),
            if (shown.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Wrap(spacing: 8, children: [
                    FilterChip(
                      avatar: Icon(
                          favoritesOnly
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          size: 18,
                          color: favoritesOnly ? c.primary : null),
                      label: Text('Favorites  ${favorites.length}',
                          style: const TextStyle().tabular),
                      tooltip: 'Show only favorite chapters',
                      selected: favoritesOnly,
                      showCheckmark: false,
                      onSelected: (v) => ref
                          .read(favoritesOnlyProvider(entry.id).notifier)
                          .state = v,
                    ),
                  ]),
                ),
              ),
            if (list.loading && list.chapters.isEmpty)
              const SliverToBoxAdapter(
                child: SkeletonList(count: 8),
              )
            else if (shown.isNotEmpty && visible.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.star_outline_rounded,
                  title: 'No favorite chapters',
                  message: 'Tap the star next to a chapter (or in the '
                      'reader) to add it here.',
                  action: OutlinedButton(
                    onPressed: () => ref
                        .read(favoritesOnlyProvider(entry.id).notifier)
                        .state = false,
                    child: const Text('Show all chapters'),
                  ),
                ),
              )
            else if (shown.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: list.error != null
                    ? EmptyState(
                        icon: list.error!.offline
                            ? Icons.cloud_off_rounded
                            : Icons.error_outline_rounded,
                        title: 'Unable to load chapters.',
                        message: list.error!.offline
                            ? 'The page could not be loaded. Please check your internet connection.\n\nTap Try again when you have a connection, or choose another source.'
                            : '${list.error!.message}\n\nTap Try again, or choose another source if the problem persists.',
                        action: Wrap(
                          spacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton(
                              onPressed: notifier.refresh,
                              child: const Text('Try again'),
                            ),
                            OutlinedButton(
                              onPressed: () =>
                                  pickReadingSource(context, ref, entry),
                              child: const Text('Choose another source'),
                            ),
                          ],
                        ),
                      )
                    : EmptyState(
                        icon: Icons.menu_book_outlined,
                        title: 'No chapters',
                        message:
                            'This source has no chapters for this title yet.',
                        action: OutlinedButton(
                          onPressed: () =>
                              pickReadingSource(context, ref, entry),
                          child: const Text('Choose another source'),
                        ),
                      ),
              )
            else ...[
              if (list.loading)
                const SliverToBoxAdapter(
                    child: LinearProgressIndicator(minHeight: 2)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 96),
                sliver: SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (_, i) => _ChapterTile(
                    entry: entry,
                    link: link,
                    chapter: visible[i],
                    shown: shown,
                    showGroup: groups.length > 1,
                    highlighted: visible[i].key == _highlightedKey,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    );
  }
}

/// Stars [chapters], or un-stars them all when they are all starred.
void favoriteChapters(WidgetRef ref, String entryId, List<ChapterInfo> chapters) {
  final favs = ref.read(favoriteChaptersProvider.notifier);
  final allOn = chapters.every((c) => favs.isFavorite(entryId, c.key));
  for (final c in chapters) {
    if (favs.isFavorite(entryId, c.key) == allOn) favs.toggle(entryId, c.key);
  }
}

/// Marks [chapters] read, then removes their downloads (favorites stay).
/// Returns how many downloads were removed.
Future<int> markChaptersRead(
    WidgetRef ref, String entryId, List<ChapterInfo> chapters) async {
  final read = ref.read(readChaptersProvider.notifier);
  for (final c in chapters) {
    read.finish(entryId, c);
  }
  return ref
      .read(downloadsProvider.notifier)
      .deleteRead(entryId, keys: [for (final c in chapters) c.key]);
}

/// Marks [chapters] unread: they leave the finished set, and the library's
/// chapter goes back to just before the earliest of them that counted as
/// read (a title reads "up to chapter N", so everything after it would
/// still look read otherwise). Selecting every chapter lands on 0.
///
/// This is a correction, not a reread: no reread is added, and the chapters
/// come off Stats like any other drop in the chapter number.
Future<void> markChaptersUnread(
    WidgetRef ref, Entry entry, List<ChapterInfo> chapters,
    {bool allSelected = false}) async {
  ref.read(readChaptersProvider.notifier).unfinish(entry.id, chapters);
  final private = entry.id.startsWith(privateEntryPrefix);
  final current = private
      ? ref.read(privateEntriesProvider)[entry.id]
      : ref.read(entriesProvider).value
          ?.where((e) => e.id == entry.id)
          .firstOrNull;
  if (current == null) return;
  int target = 0;
  if (!allSelected) {
    double? first;
    for (final c in chapters) {
      final n = c.number;
      if (n != null && (first == null || n < first)) {
        first = n;
      }
    }
    if (first != null) {
      final prev = first.ceil() - 1;
      target = prev < 0 ? 0 : prev;
    }
  }
  if (target >= current.chapter) return;
  if (private) {
    await ref
        .read(privateEntriesProvider.notifier)
        .setChapter(current, target, countsAsReread: false);
  } else {
    await ref
        .read(entriesProvider.notifier)
        .setChapter(current, target, countsAsReread: false);
  }
}

class _ScanlatorFilter extends ConsumerWidget {
  const _ScanlatorFilter({
    required this.entryId,
    required this.groups,
    required this.counts,
    required this.active,
  });

  final String entryId;
  final List<String> groups;
  final Map<String, int> counts;

  /// Empty = all groups.
  final Set<String> active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(readingLinksProvider.notifier);
    bool on(String g) => active.isEmpty || active.contains(g);

    void toggle(String g) {
      final next = active.isEmpty ? groups.toSet() : {...active};
      if (next.contains(g)) {
        if (next.length == 1) return; // keep at least one
        next.remove(g);
      } else {
        next.add(g);
      }
      notifier.setScanlators(
          entryId, next.length == groups.length ? const {} : next);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Scanlators', style: context.text.labelLarge),
              if (active.isNotEmpty) ...[
                const SizedBox(width: AppSpace.sm),
                TagChip(
                  'Filtered · ${active.length}/${groups.length}',
                  icon: Icons.filter_alt_outlined,
                ),
              ],
              const Spacer(),
              if (active.isNotEmpty)
                TextButton(
                  onPressed: () => notifier.setScanlators(entryId, const {}),
                  child: const Text('Reset'),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              for (final g in groups)
                GestureDetector(
                  // Long-press: only this group.
                  onLongPress: () => notifier.setScanlators(entryId, {g}),
                  child: FilterChip(
                    label: Text(
                      '$g  ${counts[g]}',
                      style: const TextStyle().tabular,
                    ),
                    selected: on(g),
                    onSelected: (_) => toggle(g),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tap to toggle groups · Resume follows this filter.',
                  style: context.text.bodySmall?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Show only one group',
                onSelected: (g) => notifier.setScanlators(entryId, {g}),
                itemBuilder: (_) => [
                  for (final g in groups)
                    PopupMenuItem(
                      value: g,
                      child: Text('Only $g (${counts[g]})'),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.sm,
                    vertical: AppSpace.xs,
                  ),
                  child: Text(
                    'Only one…',
                    style: context.text.labelMedium?.copyWith(
                      color: context.colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChapterTile extends ConsumerWidget {
  const _ChapterTile({
    required this.entry,
    required this.link,
    required this.chapter,
    required this.shown,
    required this.showGroup,
    this.highlighted = false,
  });

  final Entry entry;
  final ReadingLink link;
  final ChapterInfo chapter;
  final List<ChapterInfo> shown;
  final bool showGroup;
  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final n = chapter.number;
    // Read: up to the library's chapter, or finished in the reader (that
    // also covers chapters without a number).
    final finished = ref.watch(readChaptersProvider
        .select((m) => m[entry.id]?.contains(chapter.key) ?? false));
    final read = (n != null && n <= entry.chapter) || finished;
    final selectedKeys = ref.watch(selectedChaptersProvider(entry.id));
    final selected = selectedKeys.contains(chapter.key);
    void toggleSelect() => ref
        .read(selectedChaptersProvider(entry.id).notifier)
        .state = selected
            ? ({...selectedKeys}..remove(chapter.key))
            : {...selectedKeys, chapter.key};
    final isLast = link.lastChapterKey == chapter.key;
    final favorite = ref.watch(favoriteChaptersProvider
        .select((m) => m[entry.id]?.contains(chapter.key) ?? false));
    final private = entry.id.startsWith(privateEntryPrefix);
    final inIncognito = private ||
        ref.watch(incognitoSourceIdsProvider.select((s) => s.contains(link.sourceId)));
    // Just this chapter's download, so other chapters' progress doesn't
    // rebuild every tile in the list.
    final id = downloadId(entry.id, chapter.key);
    final (:downloaded, :queued, :active, :failed, :progress) =
        ref.watch(downloadsProvider.select((dl) {
      final active = dl.activeId == id;
      return (
        downloaded: !inIncognito && dl.find(entry.id, chapter.key) != null,
        queued: dl.isQueued(entry.id, chapter.key),
        active: active,
        failed: dl.failed[id],
        progress: active && dl.activeTotal > 0
            ? dl.activeDone / dl.activeTotal
            : null,
      );
    }));

    void open() {
      final order = readingOrder(shown, preferred: chapter.scanlatorLabel);
      var i = order.indexWhere((x) => x.key == chapter.key);
      final o = i < 0 ? [chapter] : order;
      if (i < 0) i = 0;
      final resume = isLast && !link.lastFinished;
      openReader(context, entry.id, o, i,
          page: resume ? link.lastPage : 0,
          offset: resume ? link.lastPageOffset : 0);
    }

    // A preview saves nothing: no downloads, favorites or chapter menu.
    final preview = isPreviewId(entry.id);
    final Widget trailing;
    if (!DownloadStore.supported || preview) {
      trailing = const SizedBox.shrink();
    } else if (downloaded) {
      trailing = IconButton(
        tooltip: 'Downloaded · tap to delete',
        icon: Icon(Icons.download_done_rounded, color: c.primary),
        onPressed: () async {
          final ok = await confirm(context,
              title: 'Delete this download?', action: 'Delete', destructive: true);
          if (ok == true) {
            await ref.read(downloadsProvider.notifier).delete(entry.id, chapter.key);
          }
        },
      );
    } else if (active) {
      trailing = IconButton(
        tooltip: 'Cancel download',
        onPressed: () =>
            ref.read(downloadsProvider.notifier).cancel(entry.id, chapter.key),
        icon: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            value: progress,
          ),
        ),
      );
    } else if (queued) {
      trailing = IconButton(
        tooltip: 'Queued · tap to cancel',
        onPressed: () =>
            ref.read(downloadsProvider.notifier).cancel(entry.id, chapter.key),
        icon: Icon(Icons.schedule_rounded, color: c.onSurfaceVariant),
      );
    } else {
      trailing = IconButton(
        tooltip: failed ?? 'Download',
        onPressed: () {
          try {
            ref.read(downloadsProvider.notifier).enqueue(entry, link, [chapter]);
          } catch (e) {
            showSnack(context, friendlyError(e), error: true);
          }
        },
        icon: Icon(
            failed != null ? Icons.error_outline_rounded : Icons.download_outlined,
            color: failed != null ? c.error : c.onSurfaceVariant),
      );
    }

    final star = preview
        ? const SizedBox.shrink()
        : IconButton(
      tooltip: favorite ? 'Remove from favorites' : 'Add to favorites',
      onPressed: () => ref
          .read(favoriteChaptersProvider.notifier)
          .toggle(entry.id, chapter.key),
      icon: Icon(favorite ? Icons.star_rounded : Icons.star_outline_rounded,
          color: favorite ? c.tertiary : c.onSurfaceVariant),
    );

    final sub = [
      if (isLast) 'Current',
      if (read && !isLast) 'Read',
      if (downloaded) 'Downloaded',
      if (showGroup) chapter.scanlatorLabel,
      if (chapter.uploadedAt != null) relativeTime(chapter.uploadedAt!),
      if (isLast && link.lastPageCount != null)
        '${link.lastPageCount} pages'
            '${link.lastFinished ? '' : ' · on page ${link.lastPage + 1}'}',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: 2),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: selected
              ? c.primary.withValues(alpha: 0.12)
              : isLast
                  ? c.primary.withValues(alpha: 0.08)
                  : highlighted
                      ? c.secondaryContainer.withValues(alpha: 0.5)
                      : Colors.transparent,
          shape: AppMotion.squircle(
            AppRadius.md,
            side: isLast || highlighted
                ? BorderSide(color: c.primary.withValues(alpha: 0.35))
                : BorderSide.none,
          ),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: 2,
          ),
          selected: selected,
          onTap: selectedKeys.isNotEmpty ? toggleSelect : open,
          onLongPress: preview
              ? null
              : selectedKeys.isNotEmpty
                  ? toggleSelect
                  : () => _menu(context, ref, read, toggleSelect),
          leading: selected
              ? Icon(Icons.check_circle_rounded, color: c.primary)
              : isLast
                  ? Icon(Icons.bookmark_rounded, color: c.primary)
                  : Icon(
                      read ? Icons.check_circle_rounded : Icons.circle_outlined,
                      size: 20,
                      color: read ? c.onSurfaceVariant : c.outline,
                    ),
          title: Text(
            chapter.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: read && !isLast ? c.onSurfaceVariant : null,
              fontWeight: isLast ? FontWeight.w700 : null,
            ).tabular,
          ),
          subtitle: sub.isEmpty
              ? null
              : Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall
                      ?.copyWith(color: c.onSurfaceVariant)
                      .tabular,
                ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [star, trailing],
          ),
        ),
      ),
    );
  }

  void _menu(BuildContext context, WidgetRef ref, bool read,
      VoidCallback select) {
    final n = chapter.number;
    final entries = ref.read(entriesProvider.notifier);
    showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: AppMotion.sheet(context),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(chapter.name, maxLines: 2)),
          ListTile(
            leading: const Icon(Icons.checklist_rounded),
            title: const Text('Select'),
            onTap: () {
              Navigator.pop(ctx);
              select();
            },
          ),
          Consumer(builder: (_, ref, _) {
            final fav = ref.watch(favoriteChaptersProvider
                .select((m) => m[entry.id]?.contains(chapter.key) ?? false));
            return ListTile(
              leading: Icon(
                  fav ? Icons.star_rounded : Icons.star_outline_rounded),
              title: Text(fav ? 'Remove from favorites' : 'Add to favorites'),
              onTap: () {
                Navigator.pop(ctx);
                ref
                    .read(favoriteChaptersProvider.notifier)
                    .toggle(entry.id, chapter.key);
              },
            );
          }),
          if (n != null && !read)
            ListTile(
              leading: const Icon(Icons.done_all_rounded),
              title: const Text('Mark read up to here'),
              onTap: () {
                Navigator.pop(ctx);
                entries.setChapter(entry, n.floor());
                // Read now: its download (and earlier ones) go, favorites stay.
                unawaited(ref
                    .read(downloadsProvider.notifier)
                    .deleteRead(entry.id, upTo: n.floor()));
              },
            ),
          if (n != null && read)
            ListTile(
              leading: const Icon(Icons.remove_done_rounded),
              title: const Text('Mark unread from here'),
              onTap: () {
                Navigator.pop(ctx);
                final back = n.ceil() - 1;
                entries.setChapter(entry, back < 0 ? 0 : back);
              },
            ),
          if (chapter.url != null)
            ListTile(
              leading: const Icon(Icons.open_in_new_rounded),
              title: const Text('Open in browser'),
              onTap: () {
                Navigator.pop(ctx);
                launchUrl(Uri.parse(chapter.url!),
                    mode: LaunchMode.externalApplication);
              },
            ),
        ]),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: c.surfaceContainerLow,
          shape: AppMotion.squircle(
            14,
            side: BorderSide(color: c.outlineVariant),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(children: [
            Icon(icon, size: 20, color: c.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: context.text.bodySmall
                      ?.copyWith(color: c.onSurfaceVariant)),
            ),
            if (action != null) action!,
          ]),
        ),
      ),
    );
  }
}
