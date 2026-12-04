import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';


import '../models/entry.dart';
import '../state/providers.dart';
import '../theme.dart';
import '../utils/motion.dart';
import '../utils/dates.dart';
import '../widgets/add_title_sheet.dart';
import '../widgets/common.dart';
import '../widgets/entry_card.dart';
import '../state/selection.dart';
import '../widgets/entry_sheet.dart' show showEntrySheet;
import '../widgets/series_selection.dart';
import '../widgets/updates_button.dart';

/// Library tab (everything except To Read) and the To Read tab.
class ListScreen extends ConsumerStatefulWidget {
  const ListScreen({super.key, required this.tab});
  final ListTab tab;

  @override
  ConsumerState<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends ConsumerState<ListScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  static const _topButtonAfter = 600.0;
  bool _showTop = false;
  final _animatedEntryIds = <String>{};

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final show = _scroll.position.pixels > _topButtonAfter;
    if (show != _showTop) setState(() => _showTop = show);
  }

  void _toTop() {
    if (!_scroll.hasClients) return;
    if (AppMotion.reduceMotion(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 360),
          curve: AppMotion.ease);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  bool get _isLibrary => widget.tab == ListTab.library;

  ListQueryNotifier get _query =>
      ref.read(listQueryProvider(widget.tab).notifier);

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(entriesProvider);
    final query = ref.watch(listQueryProvider(widget.tab));
    final visible = ref.watch(visibleEntriesProvider(widget.tab));
    final counts = ref.watch(statusCountsProvider);

    final totalInTab = _isLibrary
        ? counts.entries
            .where((e) => e.key != EntryStatus.toRead)
            .fold<int>(0, (a, e) => a + e.value)
        : counts[EntryStatus.toRead] ?? 0;

    final all = async.value ?? const <Entry>[];
    pruneSelection(ref, widget.tab.name, {for (final e in all) e.id});
    final selecting =
        ref.watch(selectedSeriesProvider(widget.tab.name)).isNotEmpty;

    return Scaffold(
      bottomNavigationBar: selecting
          ? SeriesSelectionBar(
              scope: widget.tab.name, all: all, visible: visible)
          : null,
      floatingActionButton: selecting ? null : Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IgnorePointer(
            ignoring: !_showTop,
            child: AnimatedOpacity(
              opacity: _showTop ? 1 : 0,
              duration: AppMotion.fadeDur(context),
              curve: AppMotion.ease,
              child: AnimatedScale(
                scale: _showTop ? 1 : 0.92,
                duration: AppMotion.dur(context, AppMotion.fast),
                curve: AppMotion.ease,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FloatingActionButton.small(
                    heroTag: 'list-top-${widget.tab.name}',
                    tooltip: 'Scroll to top',
                    onPressed: _showTop ? _toTop : null,
                    child: const Icon(Icons.vertical_align_top_rounded),
                  ),
                ),
              ),
            ),
          ),
          TactilePress(
            pressedScale: 0.96,
            child: FloatingActionButton.extended(
              heroTag: 'fab-${widget.tab.name}',
              onPressed: () => showAddTitleSheet(context,
                  status: _isLibrary ? EntryStatus.reading : EntryStatus.toRead),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add title'),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(entriesProvider.notifier).refresh(manual: true);
          // Pulled to refresh with no connection: say why nothing changed.
          if (context.mounted && !ref.read(onlineProvider)) {
            showOfflineToast(context, force: true);
          }
        },
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            _Header(
                tab: widget.tab,
                query: query,
                total: totalInTab,
                visible: visible),
            // Checking chapters, finding covers and downloads show as quiet
            // notifications; being offline is a small icon in the header
            // plus a short toast when the connection drops. Reading /
            // Finished / Chapters totals live on the Stats tab.
            if (totalInTab > 0) ...[
              SliverPersistentHeader(
                pinned: true,
                delegate: _PinnedSearchHeader(
                  child: Container(
                    color: Theme.of(context).colorScheme.surface,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    alignment: Alignment.center,
                    child: TextField(
                      controller: _search,
                      onChanged: (v) => _query.setSearch(v),
                      decoration: InputDecoration(
                        hintText: _isLibrary
                            ? 'Search your library'
                            : 'Search your To Read pile',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: query.search.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _search.clear();
                                  _query.setSearch('');
                                },
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _FilterBar(tab: widget.tab, query: query, counts: counts),
              ),
            ],
            ..._body(context, async, query, visible, totalInTab),
            const SliverToBoxAdapter(child: SizedBox(height: 96)),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context, AsyncValue<List<Entry>> async,
      ListQuery query, List<Entry> visible, int totalInTab) {
    if (async.isLoading && !async.hasValue) {
      return [const SliverToBoxAdapter(child: SkeletonList(count: 6, hasCover: true))];
    }
    if (async.hasError && !async.hasValue) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.error_outline_rounded,
            title: "Couldn't load your list",
            message: friendlyError(async.error!),
            action: FilledButton(
              onPressed: () => ref.invalidate(entriesProvider),
              child: const Text('Try again'),
            ),
          ),
        ),
      ];
    }
    if (totalInTab == 0) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _isLibrary
              ? EmptyState(
                  icon: Icons.auto_stories_rounded,
                  title: 'Start your library',
                  message:
                      'Add what you’re reading, then tap Resume to read it here — online or from downloads.',
                  action: FilledButton.icon(
                    onPressed: () => showAddTitleSheet(context),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add your first title'),
                  ),
                )
              : EmptyState(
                  icon: Icons.bookmark_add_outlined,
                  title: 'Nothing queued up',
                  message:
                      'Save titles you want to read later. Find ideas in Discover.',
                  action: FilledButton.icon(
                    onPressed: () =>
                        showAddTitleSheet(context, status: EntryStatus.toRead),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add to To Read'),
                  ),
                ),
        ),
      ];
    }
    if (visible.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.filter_alt_off_rounded,
            title: 'No matches',
            message: 'Nothing fits these filters.',
            action: OutlinedButton(
              onPressed: () {
                _search.clear();
                _query.clearFilters();
              },
              child: const Text('Clear filters'),
            ),
          ),
        ),
      ];
    }

    if (query.grid) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          sliver: CoverGrid(
            maxExtent: 160,
            itemCount: visible.length,
            itemBuilder: (_, i) =>
                EntryGridCard(entry: visible[i], selectScope: widget.tab.name),
          ),
        ),
      ];
    }

    if (query.canReorder) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          sliver: SliverReorderableList(
            itemCount: visible.length,
            onReorderStart: (_) => HapticFeedback.mediumImpact(),
            onReorderEnd: (_) => HapticFeedback.selectionClick(),
            // Lift: a hair bigger with a shadow (it floats while dragged).
            proxyDecorator: (child, index, animation) => AnimatedBuilder(
              animation: animation,
              builder: (context, child) {
                final t = AppMotion.reduceMotion(context)
                    ? 0.0
                    : Curves.easeOut.transform(animation.value);
                return Transform.scale(
                  scale: 1 + 0.02 * t,
                  child: Material(
                    type: MaterialType.transparency,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: AppMotion.squircle(12),
                        shadows: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35 * t),
                            blurRadius: 18 * t,
                            offset: Offset(0, 8 * t),
                          ),
                        ],
                      ),
                      child: child,
                    ),
                  ),
                );
              },
              child: child,
            ),
            // onReorderItem already adjusts newIndex for the removed item.
            onReorderItem: (oldIndex, newIndex) async {
              if (newIndex == oldIndex) return;
              try {
                await ref
                    .read(entriesProvider.notifier)
                    .reorder(visible[oldIndex].id, visible[newIndex].id);
              } catch (e) {
                if (context.mounted) {
                  showSnack(context, friendlyError(e), error: true);
                }
              }
            },
            itemBuilder: (context, i) {
              final e = visible[i];
              return Padding(
                key: ValueKey(e.id),
                padding: const EdgeInsets.only(bottom: 10),
                child: StaggerIn(
                  index: i,
                  animate: i < 10 && _animatedEntryIds.add(e.id),
                  child: EntryTile(
                    entry: e,
                    selectScope: widget.tab.name,
                    dragHandle: ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Icon(Icons.drag_indicator_rounded,
                            color: context.colors.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        sliver: SliverList.builder(
          itemCount: visible.length,
          itemBuilder: (_, i) => Padding(
            key: ValueKey(visible[i].id),
            padding: const EdgeInsets.only(bottom: 10),
            child: StaggerIn(
              index: i,
              animate: i < 10 && _animatedEntryIds.add(visible[i].id),
              child: EntryTile(entry: visible[i], selectScope: widget.tab.name),
            ),
          ),
        ),
      ),
    ];
  }
}

class _PinnedSearchHeader extends SliverPersistentHeaderDelegate {
  const _PinnedSearchHeader({required this.child});
  final Widget child;

  @override
  double get minExtent => 64;

  @override
  double get maxExtent => 64;

  @override
  Widget build(
          BuildContext context, double shrinkOffset, bool overlapsContent) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border(
            bottom: BorderSide(
              color: overlapsContent
                  ? context.colors.outlineVariant
                  : Colors.transparent,
            ),
          ),
        ),
        child: child,
      );

  @override
  bool shouldRebuild(covariant _PinnedSearchHeader oldDelegate) => true;
}

class _Header extends ConsumerWidget {
  const _Header(
      {required this.tab,
      required this.query,
      required this.total,
      required this.visible});

  final ListTab tab;
  final ListQuery query;
  final int total;

  /// What the filters show now: "Open random" picks from these.
  final List<Entry> visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final isLibrary = tab == ListTab.library;
    final controller = ref.read(listQueryProvider(tab).notifier);
    final online = ref.watch(onlineProvider);
    final checking = ref.watch(updateCheckingProvider);

    return SliverAppBar(
      floating: true,
      snap: true,
      toolbarHeight: 84,
      titleSpacing: 20,
      bottom: checking
          ? PreferredSize(
              preferredSize: const Size.fromHeight(22),
              child: Container(
                color: c.surfaceContainerLow,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: c.primary),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Checking for new chapters…',
                      style: context.text.labelSmall?.copyWith(color: c.primary),
                    ),
                  ],
                ),
              ),
            )
          : null,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            isLibrary
                ? timeGreeting()
                : '$total saved for later',
            style: context.text.labelLarge?.copyWith(color: c.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          Text(isLibrary ? 'Your library' : 'To Read',
              style: context.text.headlineSmall),
        ],
      ),
      actions: [
        const UpdatesButton(),
        if (!online)
          IconButton(
            tooltip: "Offline — tap to try again",
            onPressed: () async {
              await ref.read(entriesProvider.notifier).refresh();
              if (context.mounted && !ref.read(onlineProvider)) {
                showOfflineToast(context, force: true);
              }
            },
            icon: Icon(Icons.cloud_off_rounded,
                size: 20, color: c.onSurfaceVariant),
          ),
        if (total > 0) ...[
          IconButton(
            tooltip: 'Open random',
            icon: const Icon(Icons.casino_outlined),
            onPressed: () {
              if (visible.isEmpty) {
                showSnack(context, 'Nothing here to pick from');
                return;
              }
              showEntrySheet(
                  context, visible[math.Random().nextInt(visible.length)].id,
                  allowRemove: !query.grid);
            },
          ),
          IconButton(
            tooltip: query.grid ? 'List view' : 'Grid view',
            onPressed: controller.toggleGrid,
            icon: AnimatedSwitcher(
              duration: AppMotion.fadeDur(context),
              child: Icon(
                query.grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded,
                key: ValueKey(query.grid),
              ),
            ),
          ),
          PopupMenuButton<SortOption>(
            tooltip: 'Sort: ${query.sort.labelFor(reversed: query.reversed)}',
            icon: const Icon(Icons.swap_vert_rounded),
            initialValue: query.sort,
            onSelected: controller.setSort,
            itemBuilder: (_) => [
              for (final s in SortOption.values)
                PopupMenuItem(
                  value: s,
                  child: Row(children: [
                    Icon(s.icon,
                        size: 20,
                        color: s == query.sort ? c.primary : c.onSurfaceVariant),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                          s.labelFor(reversed: s == query.sort && query.reversed),
                          style: TextStyle(
                              fontWeight: s == query.sort
                                  ? FontWeight.w600
                                  : FontWeight.w400)),
                    ),
                    // The chosen sort: tap it again to flip the order.
                    if (s == query.sort && s != SortOption.custom)
                      Icon(Icons.swap_vert_rounded,
                          size: 18, color: c.onSurfaceVariant),
                  ]),
                ),
            ],
          ),
        ],
        const SizedBox(width: 8),
      ],
    );
  }
}

class _FilterBar extends ConsumerWidget {
  const _FilterBar(
      {required this.tab, required this.query, required this.counts});

  final ListTab tab;
  final ListQuery query;
  final Map<EntryStatus, int> counts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(listQueryProvider(tab).notifier);
    final c = context.colors;
    final sc = context.statusColors;

    final chips = <Widget>[];
    if (tab == ListTab.library) {
      chips.add(ChoiceChip(
        label: const Text('All'),
        selected: query.status == null,
        onSelected: (_) => controller.setStatus(null),
      ));
      for (final s in EntryStatus.library) {
        final n = counts[s] ?? 0;
        if (n == 0 && query.status != s) continue;
        chips.add(ChoiceChip(
          avatar: CircleAvatar(backgroundColor: sc.of(s), radius: 4),
          label: Text('${s.label}  $n', style: const TextStyle().tabular),
          selected: query.status == s,
          selectedColor: sc.of(s).withValues(alpha: 0.18),
          side: BorderSide(
              color: query.status == s ? sc.of(s) : c.outlineVariant),
          onSelected: (sel) => controller.setStatus(sel ? s : null),
        ));
      }
    }

    // Type filter as a compact dropdown chip.
    // (String values because PopupMenuButton treats a null value as "cancelled".)
    chips.add(PopupMenuButton<String>(
      tooltip: 'Filter by type',
      onSelected: (v) => controller.setType(EntryType.tryParse(v)),
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'all', child: Text('All types')),
        for (final t in EntryType.values)
          PopupMenuItem(value: t.label, child: Text(t.label)),
      ],
      child: Chip(
        avatar: Icon(Icons.category_outlined,
            size: 16, color: query.type != null ? c.primary : null),
        label: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(query.type?.label ?? 'All types'),
          const Icon(Icons.arrow_drop_down_rounded, size: 20),
        ]),
        backgroundColor:
            query.type != null ? c.primary.withValues(alpha: 0.18) : null,
      ),
    ));

    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => chips[i],
      ),
    );
  }
}
