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
  const ListScreen({super.key, required this.tab, this.onOpenDiscover});
  final ListTab tab;
  final VoidCallback? onOpenDiscover;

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
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 360),
        curve: AppMotion.ease,
      );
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

    final totalInTab =
        _isLibrary
            ? counts.entries
                .where((e) => e.key != EntryStatus.toRead)
                .fold<int>(0, (a, e) => a + e.value)
            : counts[EntryStatus.toRead] ?? 0;

    final all = async.value ?? const <Entry>[];
    pruneSelection(ref, widget.tab.name, {for (final e in all) e.id});
    final selecting =
        ref.watch(selectedSeriesProvider(widget.tab.name)).isNotEmpty;
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    final searchExtent = math.max(64.0, 50.0 * scale + 14.0);

    return Scaffold(
      bottomNavigationBar:
          selecting
              ? SeriesSelectionBar(
                scope: widget.tab.name,
                all: all,
                visible: visible,
              )
              : null,
      floatingActionButton:
          selecting
              ? null
              : Column(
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
                      onPressed:
                          () => showAddTitleSheet(
                            context,
                            status:
                                _isLibrary
                                    ? EntryStatus.reading
                                    : EntryStatus.toRead,
                          ),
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
              visible: visible,
              onStartSelect:
                  visible.isEmpty
                      ? null
                      : () => ref
                          .read(selectedSeriesProvider(widget.tab.name).notifier)
                          .state = {visible.first.id},
            ),
            if (totalInTab > 0) ...[
              SliverPersistentHeader(
                pinned: true,
                delegate: _PinnedSearchHeader(
                  extent: searchExtent,
                  child: Container(
                    color: Theme.of(context).colorScheme.surface,
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.lg,
                      AppSpace.xs,
                      AppSpace.lg,
                      AppSpace.sm,
                    ),
                    alignment: Alignment.center,
                    child: TextField(
                      controller: _search,
                      onChanged: (v) => _query.setSearch(v),
                      decoration: InputDecoration(
                        hintText:
                            _isLibrary
                                ? 'Search your library'
                                : 'Search your To Read pile',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon:
                            query.search.isEmpty
                                ? null
                                : IconButton(
                                  tooltip: 'Clear search',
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

  List<Widget> _body(
    BuildContext context,
    AsyncValue<List<Entry>> async,
    ListQuery query,
    List<Entry> visible,
    int totalInTab,
  ) {
    if (async.isLoading && !async.hasValue) {
      return [
        const SliverToBoxAdapter(child: SkeletonList(count: 6, hasCover: true)),
      ];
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
          child:
              _isLibrary
                  ? EmptyState(
                    icon: Icons.auto_stories_rounded,
                    title: 'Start your library',
                    message:
                        'Add titles to track, or browse Discover and extensions to read chapters right here.',
                    action: FilledButton.icon(
                      onPressed: () => showAddTitleSheet(context),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add title'),
                    ),
                    secondaryAction:
                        widget.onOpenDiscover != null
                            ? OutlinedButton.icon(
                              onPressed: widget.onOpenDiscover,
                              icon: const Icon(Icons.explore_outlined),
                              label: const Text('Browse Discover'),
                            )
                            : null,
                  )
                  : EmptyState(
                    icon: Icons.bookmark_add_outlined,
                    title: 'Nothing queued up',
                    message:
                        'Save titles you want to read later, or discover something new.',
                    action: FilledButton.icon(
                      onPressed:
                          () => showAddTitleSheet(
                            context,
                            status: EntryStatus.toRead,
                          ),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add to To Read'),
                    ),
                    secondaryAction:
                        widget.onOpenDiscover != null
                            ? OutlinedButton.icon(
                              onPressed: widget.onOpenDiscover,
                              icon: const Icon(Icons.explore_outlined),
                              label: const Text('Browse Discover'),
                            )
                            : null,
                  ),
        ),
      ];
    }
    if (visible.isEmpty) {
      final hasSearch = query.search.trim().isNotEmpty;
      final status = query.status;
      final title =
          hasSearch
              ? 'No matches for “${query.search.trim()}”'
              : status != null
              ? 'No ${status.label.toLowerCase()} titles yet'
              : 'No matching titles';
      final message =
          hasSearch
              ? 'Try another spelling or clear your active filters.'
              : status != null
              ? 'Titles marked ${status.label} will show up here.'
              : 'Nothing fits the active filters.';
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.filter_alt_off_rounded,
            title: title,
            message: message,
            action: OutlinedButton(
              onPressed: () {
                _search.clear();
                _query.clearFilters();
              },
              child: const Text('Clear filters'),
            ),
            secondaryAction: TextButton.icon(
              onPressed: () => showAddTitleSheet(
                context,
                status: status ?? (_isLibrary ? EntryStatus.reading : EntryStatus.toRead),
              ),
              icon: const Icon(Icons.add_rounded),
              label: Text(status != null ? 'Add ${status.label} title' : 'Add title'),
            ),
          ),
        ),
      ];
    }

    if (query.grid) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.xs,
            AppSpace.lg,
            0,
          ),
          sliver: CoverGrid(
            maxExtent: 160,
            itemCount: visible.length,
            itemBuilder:
                (_, i) => EntryGridCard(
                  entry: visible[i],
                  selectScope: widget.tab.name,
                ),
          ),
        ),
      ];
    }

    if (query.canReorder) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              0,
              AppSpace.lg,
              AppSpace.sm,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.drag_indicator_rounded,
                  size: 16,
                  color: context.colors.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpace.xs),
                Expanded(
                  child: Text(
                    'Drag the handle to reorder your list',
                    style: context.text.bodySmall?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.xs,
            AppSpace.lg,
            0,
          ),
          sliver: SliverReorderableList(
            itemCount: visible.length,
            onReorderStart: (_) => HapticFeedback.mediumImpact(),
            onReorderEnd: (_) => HapticFeedback.selectionClick(),
            // Lift: a hair bigger with a shadow (it floats while dragged).
            proxyDecorator:
                (child, index, animation) => AnimatedBuilder(
                  animation: animation,
                  builder: (context, child) {
                    final t =
                        AppMotion.reduceMotion(context)
                            ? 0.0
                            : Curves.easeOut.transform(animation.value);
                    return Transform.scale(
                      scale: 1 + 0.02 * t,
                      child: Material(
                        type: MaterialType.transparency,
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: AppMotion.squircle(AppRadius.sm),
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
                    dragHandle: Tooltip(
                      message: 'Drag to reorder',
                      child: ReorderableDragStartListener(
                        index: i,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: Icon(
                              Icons.drag_indicator_rounded,
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                        ),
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
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.xs,
          AppSpace.lg,
          0,
        ),
        sliver: SliverList.builder(
          itemCount: visible.length,
          itemBuilder:
              (_, i) => Padding(
                key: ValueKey(visible[i].id),
                padding: const EdgeInsets.only(bottom: 10),
                child: StaggerIn(
                  index: i,
                  animate: i < 10 && _animatedEntryIds.add(visible[i].id),
                  child: EntryTile(
                    entry: visible[i],
                    selectScope: widget.tab.name,
                  ),
                ),
              ),
        ),
      ),
    ];
  }
}

class _PinnedSearchHeader extends SliverPersistentHeaderDelegate {
  const _PinnedSearchHeader({required this.child, required this.extent});
  final Widget child;
  final double extent;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.surface,
      border: Border(
        bottom: BorderSide(
          color:
              overlapsContent
                  ? context.colors.outlineVariant
                  : Colors.transparent,
        ),
      ),
    ),
    child: child,
  );

  @override
  bool shouldRebuild(covariant _PinnedSearchHeader oldDelegate) =>
      oldDelegate.extent != extent || oldDelegate.child != child;
}

class _Header extends ConsumerWidget {
  const _Header({
    required this.tab,
    required this.query,
    required this.total,
    required this.visible,
    this.onStartSelect,
  });

  final ListTab tab;
  final ListQuery query;
  final int total;

  /// What the filters show now: "Open random" picks from these.
  final List<Entry> visible;
  final VoidCallback? onStartSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final isLibrary = tab == ListTab.library;
    final online = ref.watch(onlineProvider);
    final checking = ref.watch(updateCheckingProvider);
    final hasActiveOptions =
        query.type != null || query.sort != SortOption.custom || query.grid;

    return PanelSliverAppBar(
      title: isLibrary ? 'Your library' : 'To Read',
      subtitle: isLibrary ? timeGreeting() : '$total saved for later',
      bottom:
          checking
              ? PreferredSize(
                preferredSize: const Size.fromHeight(24),
                child: Container(
                  color: c.surfaceContainerLow,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.lg,
                    vertical: AppSpace.xs,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Text(
                        'Checking for new chapters…',
                        style: context.text.labelSmall?.copyWith(
                          color: c.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              )
              : null,
      actions: [
        IconButton(
          tooltip: isLibrary ? 'Add title' : 'Add to To Read',
          onPressed: () => showAddTitleSheet(
            context,
            status: isLibrary ? EntryStatus.reading : EntryStatus.toRead,
          ),
          icon: const Icon(Icons.add_rounded),
        ),
        const UpdatesButton(),
        if (!online)
          IconButton(
            tooltip: 'Offline — tap to try again',
            onPressed: () async {
              await ref.read(entriesProvider.notifier).refresh();
              if (context.mounted && !ref.read(onlineProvider)) {
                showOfflineToast(context, force: true);
              }
            },
            icon: Icon(
              Icons.cloud_off_rounded,
              size: 20,
              color: c.onSurfaceVariant,
            ),
          ),
        if (total > 0)
          IconButton(
            tooltip: 'View, sort & options',
            onPressed:
                () => _showViewOptionsSheet(
                  context,
                  ref,
                  tab: tab,
                  visible: visible,
                  onStartSelect: onStartSelect,
                ),
            icon: Badge(
              isLabelVisible: hasActiveOptions,
              smallSize: 8,
              child: const Icon(Icons.tune_rounded),
            ),
          ),
        const SizedBox(width: AppSpace.sm),
      ],
    );
  }
}

Future<void> _showViewOptionsSheet(
  BuildContext context,
  WidgetRef ref, {
  required ListTab tab,
  required List<Entry> visible,
  VoidCallback? onStartSelect,
}) {
  return showPanelSheet<void>(
    context: context,
    builder:
        (sheetCtx) => Consumer(
          builder: (ctx, ref, _) {
            final q = ref.watch(listQueryProvider(tab));
            final query = q;
            final ctrl = ref.read(listQueryProvider(tab).notifier);
            final c = ctx.colors;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  0,
                  AppSpace.lg,
                  AppSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PanelSheetHeader(
                      title: 'View & sort',
                      trailing:
                          (q.type != null || q.sort != SortOption.custom)
                              ? TextButton(
                                onPressed: () {
                                  ctrl.setType(null);
                                  ctrl.setSort(SortOption.custom);
                                },
                                child: const Text('Reset'),
                              )
                              : null,
                    ),
                    const SectionLabel('Layout'),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.view_agenda_outlined),
                          label: Text('List'),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.grid_view_rounded),
                          label: Text('Grid'),
                        ),
                      ],
                      selected: {q.grid},
                      onSelectionChanged: (s) {
                        if (s.first != q.grid) ctrl.toggleGrid();
                      },
                    ),
                    const SectionLabel('Type'),
                    Wrap(
                      spacing: AppSpace.sm,
                      runSpacing: AppSpace.sm,
                      children: [
                        ChoiceChip(
                          label: const Text('All types'),
                          selected: q.type == null,
                          onSelected: (_) => ctrl.setType(null),
                        ),
                        for (final t in EntryType.values)
                          ChoiceChip(
                            label: Text(t.label),
                            selected: q.type == t,
                            onSelected:
                                (sel) => ctrl.setType(sel ? t : null),
                          ),
                      ],
                    ),
                    const SectionLabel('Sort by'),
                    Card(
                      child: Column(
                        children: [
                          for (final s in SortOption.values)
                            ListTile(
                              leading: Icon(
                                s.icon,
                                color:
                                    s == q.sort
                                        ? c.primary
                                        : c.onSurfaceVariant,
                              ),
                              title: Text(
                                s.labelFor(
                                  reversed: s == q.sort && q.reversed,
                                ),
                                style: TextStyle(
                                  fontWeight:
                                      s == q.sort
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                ),
                              ),
                              trailing:
                                  s == q.sort
                                      ? Icon(
                                        s == SortOption.custom
                                            ? Icons.check_rounded
                                            : Icons.swap_vert_rounded,
                                        color: c.primary,
                                      )
                                      : null,
                              onTap: () => ctrl.setSort(s),
                            ),
                        ],
                      ),
                    ),
                    const SectionLabel('Tools'),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              if (visible.isEmpty) {
                                showSnack(context, 'Nothing here to pick from');
                                return;
                              }
                              showEntrySheet(
                                context,
                                visible[math.Random().nextInt(visible.length)]
                                    .id,
                                allowRemove: !query.grid,
                              );
                            },
                            icon: const Icon(Icons.casino_outlined),
                            label: const Text('Open random'),
                          ),
                        ),
                        if (onStartSelect != null) ...[
                          const SizedBox(width: AppSpace.sm),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                onStartSelect();
                              },
                              icon: const Icon(Icons.checklist_rounded),
                              label: const Text('Select titles'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
  );
}

class _FilterBar extends ConsumerWidget {
  const _FilterBar({
    required this.tab,
    required this.query,
    required this.counts,
  });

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
      chips.add(
        ChoiceChip(
          label: const Text('All'),
          selected: query.status == null,
          onSelected: (_) => controller.setStatus(null),
        ),
      );
      for (final s in EntryStatus.library) {
        final n = counts[s] ?? 0;
        if (n == 0 && query.status != s) continue;
        chips.add(
          ChoiceChip(
            avatar: Icon(
              StatusColors.iconOf(s),
              size: 16,
              color: sc.of(s),
            ),
            label: Text('${s.label}  $n', style: const TextStyle().tabular),
            selected: query.status == s,
            selectedColor: sc.of(s).withValues(alpha: 0.18),
            side: BorderSide(
              color: query.status == s ? sc.of(s) : c.outlineVariant,
            ),
            onSelected: (sel) => controller.setStatus(sel ? s : null),
          ),
        );
      }
    }

    if (query.type != null) {
      chips.add(
        InputChip(
          avatar: Icon(Icons.category_outlined, size: 16, color: c.primary),
          label: Text(query.type!.label),
          onDeleted: () => controller.setType(null),
          selected: true,
          selectedColor: c.primary.withValues(alpha: 0.16),
        ),
      );
    }

    if (chips.isEmpty) return const SizedBox.shrink();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Row(
        children: [
          for (var i = 0; i < chips.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpace.sm),
            chips[i],
          ],
        ],
      ),
    );
  }
}
