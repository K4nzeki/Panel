import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/entry.dart';
import '../models/release_prediction.dart' show nextChapterLabel;
import '../state/extensions.dart' show incognitoSourceIdsProvider;
import '../state/privacy.dart';
import '../state/reader.dart';
import '../state/smart_updates.dart';
import '../theme.dart';
import '../utils/fuzzy.dart';
import '../widgets/common.dart';
import 'chapters_screen.dart';
import 'discover_source_browser.dart';
import 'extension_store_screen.dart' show langName;
import 'privacy_screen.dart';

enum _IncognitoView { saved, discover }

enum _SavedSort {
  recent('Recent activity', Icons.history_rounded),
  added('Recently added', Icons.schedule_rounded),
  title('Title A–Z', Icons.sort_by_alpha_rounded);

  const _SavedSort(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Private Incognito tab: gated by fingerprint/biometric authentication,
/// with a private Saved list and a Secret Discover view restricted to
/// Incognito-enabled extensions.
class IncognitoScreen extends ConsumerStatefulWidget {
  const IncognitoScreen({super.key});

  @override
  ConsumerState<IncognitoScreen> createState() => _IncognitoScreenState();
}

class _IncognitoScreenState extends ConsumerState<IncognitoScreen> {
  _IncognitoView _view = _IncognitoView.saved;
  final _savedSearch = TextEditingController();
  final _scroll = ScrollController();
  final _browser = GlobalKey<SourceBrowserState>();
  String? _selectedSourceId;
  String? _authError;
  bool _authenticating = false;

  // View options, like the main list: grid or list, sort, type.
  _SavedSort _sort = _SavedSort.recent;
  EntryType? _type;

  static const _topButtonAfter = 600.0;
  bool _showTop = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _openIfNoLock();
    // Smart Update: once Incognito is open, check the Reading titles that
    // are due on their predicted schedule.
    ref.listenManual<bool>(incognitoUnlockedProvider, (_, open) {
      if (open) unawaited(ref.read(smartUpdateRunnerProvider)());
    }, fireImmediately: true);
  }

  /// No screen lock (or no platform auth): nothing to verify, so open.
  Future<bool> _openIfNoLock() async {
    if (await BiometricAuth.canAuthenticate()) return false;
    if (mounted) ref.read(incognitoUnlockedProvider.notifier).unlock();
    return true;
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final show = pos.pixels > _topButtonAfter;
    if (show != _showTop) setState(() => _showTop = show);
    if (_view == _IncognitoView.discover && pos.extentAfter < 600) {
      _browser.currentState?.loadMore();
    }
  }

  void _toTop() {
    if (!_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _savedSearch.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_authenticating || await _openIfNoLock()) return;
    setState(() {
      _authenticating = true;
      _authError = null;
    });
    final res = await BiometricAuth.authenticate(
      title: 'Unlock Incognito',
      subtitle: 'Verify your fingerprint or device lock to access Incognito',
    );
    if (!mounted) return;
    // Biometrics, else the phone's PIN / pattern / password (native side).
    // Nothing available to verify with: open instead of locking you out.
    if (res.ok || res.unavailable) {
      ref.read(incognitoUnlockedProvider.notifier).unlock();
      setState(() => _authenticating = false);
      return;
    }
    setState(() {
      _authenticating = false;
      _authError = res.error ?? 'Authentication failed';
    });
  }

  @override
  Widget build(BuildContext context) {
    final unlocked = ref.watch(incognitoUnlockedProvider);
    final c = context.colors;

    if (!unlocked) {
      return Scaffold(
        appBar: AppBar(title: const Text('Incognito')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: ShapeDecoration(
                      color: c.surfaceContainerHigh,
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: c.outlineVariant),
                      ),
                    ),
                    child: Icon(Icons.fingerprint_rounded,
                        size: 34, color: c.primary),
                  ),
                  const SizedBox(height: 18),
                  Text('Incognito is locked', style: context.text.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    'Verify with your fingerprint or screen lock to view saved series '
                    'and browse Incognito extensions.',
                    textAlign: TextAlign.center,
                    style: context.text.bodySmall
                        ?.copyWith(color: c.onSurfaceVariant),
                  ),
                  if (_authError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _authError!,
                      textAlign: TextAlign.center,
                      style:
                          context.text.labelMedium?.copyWith(color: c.error),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _authenticating ? null : _unlock,
                    icon: const Icon(Icons.fingerprint_rounded),
                    label: Text(
                        _authenticating ? 'Verifying…' : 'Unlock Incognito'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final incognitoIds = ref.watch(incognitoSourceIdsProvider);
    final incognitoSources = [
      for (final s in ref.watch(readerSourcesProvider).primary)
        if (incognitoIds.contains(s.id)) s,
    ];
    final selectedSource =
        incognitoSources.where((s) => s.id == _selectedSourceId).firstOrNull;
    final savedMap = ref.watch(privateEntriesProvider);
    final savedQuery = _savedSearch.text.trim();
    final savedList = [
      for (final e in savedMap.values)
        if ((_type == null || e.type == _type) &&
            (savedQuery.isEmpty ||
                FuzzySearch.matchesAny(
                    savedQuery, [e.title, if (e.author != null) e.author!])))
          e,
    ]..sort((a, b) => switch (_sort) {
        _SavedSort.title =>
          a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        _SavedSort.added => (b.createdAt ?? DateTime(0))
            .compareTo(a.createdAt ?? DateTime(0)),
        _SavedSort.recent => (b.lastReadAt ?? b.createdAt ?? DateTime(0))
            .compareTo(a.lastReadAt ?? a.createdAt ?? DateTime(0)),
      });
    final grid = ref.watch(incognitoGridProvider);
    final saved = _view == _IncognitoView.saved;

    void openRandom() {
      if (saved) {
        if (savedList.isEmpty) {
          showSnack(context, 'Nothing saved to pick from');
          return;
        }
        openChapters(
            context, savedList[math.Random().nextInt(savedList.length)].id);
      } else {
        _browser.currentState?.openRandom();
      }
    }

    return Scaffold(
      // The Saved / Discover switch sits in the app bar, so it stays in view
      // however far the page is scrolled.
      appBar: AppBar(
        toolbarHeight: 72,
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(saved ? '${savedMap.length} saved privately' : 'Private browsing',
                style:
                    context.text.labelLarge?.copyWith(color: c.onSurfaceVariant)),
            const SizedBox(height: 2),
            Text('Incognito', style: context.text.headlineSmall),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Open random',
            icon: const Icon(Icons.casino_outlined),
            onPressed: openRandom,
          ),
          if (saved && savedMap.isNotEmpty) ...[
            IconButton(
              tooltip: grid ? 'List view' : 'Grid view',
              onPressed: () => ref
                  .read(incognitoGridProvider.notifier)
                  .set(!grid),
              icon: Icon(grid
                  ? Icons.view_agenda_outlined
                  : Icons.grid_view_rounded),
            ),
            PopupMenuButton<_SavedSort>(
              tooltip: 'Sort: ${_sort.label}',
              icon: const Icon(Icons.swap_vert_rounded),
              initialValue: _sort,
              onSelected: (v) => setState(() => _sort = v),
              itemBuilder: (_) => [
                for (final o in _SavedSort.values)
                  PopupMenuItem(
                    value: o,
                    child: Row(children: [
                      Icon(o.icon,
                          size: 20,
                          color: o == _sort ? c.primary : c.onSurfaceVariant),
                      const SizedBox(width: 12),
                      Text(o.label,
                          style: TextStyle(
                              fontWeight: o == _sort
                                  ? FontWeight.w600
                                  : FontWeight.w400)),
                    ]),
                  ),
              ],
            ),
          ],
          IconButton(
            tooltip: 'Privacy settings',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PrivacyScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Lock Incognito',
            icon: const Icon(Icons.lock_outline_rounded),
            onPressed: () =>
                ref.read(incognitoUnlockedProvider.notifier).lock(),
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_IncognitoView>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: _IncognitoView.saved,
                    icon: const Icon(Icons.bookmark_outline_rounded),
                    label: Text('Saved (${savedMap.length})'),
                  ),
                  ButtonSegment(
                    value: _IncognitoView.discover,
                    icon: const Icon(Icons.explore_outlined),
                    label: Text('Discover (${incognitoSources.length})'),
                  ),
                ],
                selected: {_view},
                onSelectionChanged: (s) => setState(() => _view = s.first),
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: AnimatedScale(
        scale: _showTop ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: FloatingActionButton.small(
          heroTag: 'incognito-top',
          tooltip: 'Scroll to top',
          onPressed: _showTop ? _toTop : null,
          child: const Icon(Icons.vertical_align_top_rounded),
        ),
      ),
      body: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (saved) ...[
            if (savedMap.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: TextField(
                    controller: _savedSearch,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search saved in Incognito',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _savedSearch.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _savedSearch.clear();
                                setState(() {});
                              },
                            ),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    children: [
                      PopupMenuButton<String>(
                        tooltip: 'Filter by type',
                        onSelected: (v) =>
                            setState(() => _type = EntryType.tryParse(v)),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                              value: 'all', child: Text('All types')),
                          for (final t in EntryType.values)
                            PopupMenuItem(value: t.label, child: Text(t.label)),
                        ],
                        child: Chip(
                          avatar: Icon(Icons.category_outlined,
                              size: 16,
                              color: _type != null ? c.primary : null),
                          label: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(_type?.label ?? 'All types'),
                            const Icon(Icons.arrow_drop_down_rounded, size: 20),
                          ]),
                          backgroundColor: _type != null
                              ? c.primary.withValues(alpha: 0.18)
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (savedList.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.visibility_off_outlined,
                  title: savedMap.isEmpty
                      ? 'Nothing saved privately'
                      : 'No matches',
                  message: savedMap.isEmpty
                      ? 'Browse Incognito Discover to save and read series '
                          'without adding them to your main library.'
                      : 'Nothing fits these filters.',
                  action: savedMap.isEmpty
                      ? FilledButton.icon(
                          onPressed: () =>
                              setState(() => _view = _IncognitoView.discover),
                          icon: const Icon(Icons.explore_rounded),
                          label: const Text('Open Incognito Discover'),
                        )
                      : OutlinedButton(
                          onPressed: () => setState(() {
                            _savedSearch.clear();
                            _type = null;
                          }),
                          child: const Text('Clear filters'),
                        ),
                ),
              )
            else if (grid)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                sliver: CoverGrid(
                  maxExtent: 160,
                  itemCount: savedList.length,
                  itemBuilder: (_, i) =>
                      _IncognitoGridCard(entry: savedList[i]),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                sliver: SliverList.separated(
                  itemCount: savedList.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _IncognitoEntryTile(entry: savedList[i]),
                ),
              ),
          ] else ...[
            if (incognitoSources.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.extension_off_outlined,
                  title: 'No Incognito extensions',
                  message: 'Mark an extension as Incognito in Privacy '
                      'settings to browse it privately here.',
                  action: FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => const PrivacyScreen()),
                    ),
                    icon: const Icon(Icons.shield_outlined),
                    label: const Text('Manage Incognito extensions'),
                  ),
                ),
              )
            else ...[
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          avatar: const Icon(Icons.all_inclusive_rounded,
                              size: 18),
                          label: Text('All  ${incognitoSources.length}'),
                          selected: selectedSource == null,
                          onSelected: (_) =>
                              setState(() => _selectedSourceId = null),
                        ),
                      ),
                      for (final s in incognitoSources)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: const Icon(Icons.visibility_off_outlined,
                                size: 18),
                            label: Text(s.lang != 'all'
                                ? '${s.name} · ${langName(s.lang)}'
                                : s.name),
                            selected: selectedSource?.id == s.id,
                            onSelected: (_) =>
                                setState(() => _selectedSourceId = s.id),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SourceBrowser(
                key: _browser,
                sources: selectedSource == null
                    ? incognitoSources
                    : [selectedSource],
                allSources: selectedSource == null,
                incognitoMode: true,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Grid card for a saved Incognito series: 2:3 cover, title over it.
class _IncognitoGridCard extends ConsumerWidget {
  const _IncognitoGridCard({required this.entry});
  final Entry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final link = ref.watch(readingLinksProvider.select((m) => m[entry.id]));
    final last = link?.lastChapterNumber;
    return GestureDetector(
      // Tap or long-press: the series menu. Grid view can't remove.
      onTap: () => showIncognitoSeriesMenu(context, entry, allowRemove: false),
      onLongPress: () =>
          showIncognitoSeriesMenu(context, entry, allowRemove: false),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: kCoverAspect,
          child: Stack(fit: StackFit.expand, children: [
            CoverImage(
                url: entry.coverUrl,
                title: entry.title,
                entryId: entry.id,
                radius: 0),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.45, 1],
                  colors: [Colors.transparent, Color(0xE6000000)],
                ),
              ),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                    color: c.primary, borderRadius: BorderRadius.circular(999)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.bookmark_rounded, size: 12, color: c.onPrimary),
                  const SizedBox(width: 3),
                  Text('Saved',
                      style: context.text.labelSmall?.copyWith(
                          color: c.onPrimary, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelLarge
                          ?.copyWith(color: Colors.white, height: 1.15)),
                  if (last != null) ...[
                    const SizedBox(height: 4),
                    Text(
                        'Ch ${last == last.roundToDouble() ? last.toInt() : last}',
                        style: context.text.labelSmall
                            ?.copyWith(color: Colors.white70)),
                  ],
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _IncognitoEntryTile extends ConsumerWidget {
  const _IncognitoEntryTile({required this.entry});
  final Entry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final link = ref.watch(readingLinksProvider)[entry.id];
    final last = link?.lastChapterNumber;
    final sub = [
      if (link != null) link.sourceName,
      if (last != null)
        'Ch ${last == last.roundToDouble() ? last.toInt() : last}',
    ].join(' · ');

    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
        leading: CoverImage(
          url: entry.coverUrl,
          title: entry.title,
          entryId: entry.id,
          width: 56,
          height: 84,
          radius: 8,
        ),
        title: Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const TagChip('Saved', icon: Icons.bookmark_rounded),
            TagChip(entry.type.label),
            if (sub.isNotEmpty)
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelSmall
                      ?.copyWith(color: c.onSurfaceVariant)),
            // Smart Update guess, Reading titles only.
            if (entry.status == EntryStatus.reading &&
                nextChapterLabel(entry.nextRelease()) != null)
              Text(nextChapterLabel(entry.nextRelease())!,
                  style: context.text.labelSmall
                      ?.copyWith(color: c.onSurfaceVariant)),
          ],
        ),
        onLongPress: () =>
            showIncognitoSeriesMenu(context, entry, allowRemove: true),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: 'Remove from Incognito',
            icon: Icon(Icons.close_rounded, color: c.onSurfaceVariant),
            onPressed: () =>
                ref.read(privateEntriesProvider.notifier).remove(entry.id),
          ),
        ]),
        onTap: () => showIncognitoSeriesMenu(context, entry, allowRemove: true),
      ),
    );
  }
}

/// The menu a tap or long-press on an Incognito series opens, in grid and
/// list view alike. [allowRemove] is false in grid view: removal is only
/// offered from list view (shown disabled here so it's clear why). The
/// menu closes itself if Incognito locks, so nothing stays on screen.
Future<void> showIncognitoSeriesMenu(BuildContext context, Entry entry,
    {required bool allowRemove}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _IncognitoSeriesMenu(entry: entry, allowRemove: allowRemove),
  );
}

class _IncognitoSeriesMenu extends ConsumerWidget {
  const _IncognitoSeriesMenu({required this.entry, required this.allowRemove});
  final Entry entry;
  final bool allowRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    ref.listen<bool>(incognitoUnlockedProvider, (_, open) {
      if (!open && context.mounted) Navigator.of(context).maybePop();
    });
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(entry.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleMedium),
        ),
        ListTile(
          leading: const Icon(Icons.menu_book_rounded),
          title: const Text('Open chapters'),
          onTap: () {
            Navigator.pop(context);
            openChapters(context, entry.id);
          },
        ),
        ListTile(
          leading: const Icon(Icons.copy_rounded),
          title: const Text('Copy title'),
          onTap: () {
            Navigator.pop(context);
            copyTitle(context, entry.title);
          },
        ),
        if (allowRemove)
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: c.error),
            title: Text('Remove from Incognito',
                style: TextStyle(color: c.error)),
            onTap: () {
              Navigator.pop(context);
              ref.read(privateEntriesProvider.notifier).remove(entry.id);
            },
          )
        else
          const ListTile(
            enabled: false,
            leading: Icon(Icons.delete_outline_rounded),
            title: Text('Remove from Incognito'),
            subtitle: Text('Switch to list view to remove'),
          ),
      ]),
    );
  }
}
