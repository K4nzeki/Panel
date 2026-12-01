import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/entry.dart';
import '../models/release_prediction.dart' show nextChapterLabel;
import '../state/extensions.dart' show incognitoSourceIdsProvider;
import '../state/language_filter.dart';
import '../state/privacy.dart';
import '../state/providers.dart';
import '../state/reader.dart';
import '../state/smart_updates.dart';
import '../theme.dart';
import '../services/downloads.dart' show DownloadStore;
import '../utils/dates.dart';
import '../utils/fuzzy.dart';
import '../widgets/common.dart';
import '../widgets/entry_sheet.dart';
import 'package:url_launcher/url_launcher.dart';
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
    final lang = ref.watch(contentLanguageProvider);
    final split = splitByLanguage(
        [
          for (final s in ref.watch(readerSourcesProvider).primary)
            if (incognitoIds.contains(s.id)) s
        ],
        lang,
        (s) => s.lang);
    final incognitoSources = split.shown;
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
                languageHidden: split.hidden,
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

/// The detail bottom sheet for an Incognito series, matching the main entry sheet
/// layout (without status and type selectors).
Future<void> showIncognitoSeriesMenu(BuildContext context, Entry entry,
    {required bool allowRemove}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, controller) => _IncognitoSeriesMenu(
          entryId: entry.id, controller: controller, allowRemove: allowRemove),
    ),
  );
}

class _IncognitoSeriesMenu extends ConsumerWidget {
  const _IncognitoSeriesMenu(
      {required this.entryId,
      required this.controller,
      required this.allowRemove});

  final String entryId;
  final ScrollController controller;
  final bool allowRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = findEntry(ref, entryId, watch: true);
    if (entry == null) return const SizedBox(height: 200);
    final e = entry;
    final c = context.colors;
    final notifier = ref.read(privateEntriesProvider.notifier);

    ref.listen<bool>(incognitoUnlockedProvider, (_, open) {
      if (!open && context.mounted) Navigator.of(context).maybePop();
    });

    Future<void> run(Future<void> Function() op) async {
      try {
        await op();
      } catch (err) {
        if (context.mounted) showSnack(context, friendlyError(err), error: true);
      }
    }

    return ListView(
      controller: controller,
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      children: [
        // ---- Header ----
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoverImage(
                url: e.coverUrl,
                title: e.title,
                entryId: e.id,
                width: 96,
                height: 144),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onLongPress: () => copyTitle(context, e.title),
                    onTap: () => run(() async {
                      final t = await promptText(context,
                          title: 'Rename title', initial: e.title);
                      if (t == null || t.trim().isEmpty || t.trim() == e.title) {
                        return;
                      }
                      await notifier.save(e, e.copyWith(title: t.trim()));
                    }),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: e.title),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(Icons.edit_rounded,
                                size: 16, color: c.onSurfaceVariant),
                          ),
                        ),
                      ]),
                      style: context.text.titleLarge?.copyWith(height: 1.2),
                    ),
                  ),
                  if (e.author != null && e.author!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(e.author!,
                        style: context.text.bodyMedium
                            ?.copyWith(color: c.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 14),
                  if (e.createdAt != null)
                    Text(
                      'Added ${relativeTime(e.createdAt!)}'
                      '${e.lastReadAt != null ? ' · read ${relativeTime(e.lastReadAt!)}' : ''}',
                      style: context.text.labelSmall
                          ?.copyWith(color: c.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ],
        ),

        // ---- Read ----
        const SizedBox(height: 20),
        ReadRow(entry: e),

        // ---- Chapter stepper ----
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.outlineVariant.withValues(alpha: 0.6)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  RoundIconButton(
                    icon: Icons.remove_rounded,
                    onTap: e.chapter > 0
                        ? () => run(() => notifier.bumpChapter(e, -1))
                        : null,
                  ),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => run(() async {
                        final v = await promptNumber(context,
                            title: 'Current chapter', initial: e.chapter);
                        if (v == null || v == e.chapter) return;
                        await notifier.bumpChapter(e, (v - e.chapter).toInt());
                      }),
                      child: Column(
                        children: [
                          Text('CHAPTER',
                              style: context.text.labelSmall?.copyWith(
                                  color: c.onSurfaceVariant,
                                  letterSpacing: 1.2)),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            transitionBuilder: (child, anim) => ScaleTransition(
                                scale: anim, child: child),
                            child: Text(
                              '${e.chapter}',
                              key: ValueKey(e.chapter),
                              style: context.text.displaySmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ),
                          Text(
                            e.knownChapters != null
                                ? 'of ${e.knownChapters}'
                                : 'tap to set',
                            style: context.text.labelMedium
                                ?.copyWith(color: c.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                  RoundIconButton(
                    icon: Icons.add_rounded,
                    onTap: () => run(() => notifier.bumpChapter(e, 1)),
                  ),
                ],
              ),
              if (e.progress != null) ...[
                const SizedBox(height: 14),
                ThinProgress(
                    value: e.progress, color: context.statusColors.of(e.status)),
              ],
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () => run(() => notifier.bumpChapter(e, 5)),
                    icon: const Icon(Icons.fast_forward_rounded, size: 18),
                    label: const Text('+5'),
                  ),
                ],
              ),
            ],
          ),
        ),

        // ---- Rereads ----
        const SectionLabel('Rereads'),
        Row(
          children: [
            RoundIconButton(
              icon: Icons.remove_rounded,
              small: true,
              onTap: e.reread > 0
                  ? () => run(() => notifier.save(
                      e, e.copyWith(reread: e.reread - 1)))
                  : null,
            ),
            SizedBox(
              width: 56,
              child: Text('${e.reread}',
                  textAlign: TextAlign.center,
                  style: context.text.titleLarge),
            ),
            RoundIconButton(
              icon: Icons.add_rounded,
              small: true,
              onTap: () => run(() => notifier.save(
                  e, e.copyWith(reread: e.reread + 1))),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Each reread counts as another finish in your stats.',
                style: context.text.bodySmall
                    ?.copyWith(color: c.onSurfaceVariant),
              ),
            ),
          ],
        ),

        // ---- New chapters ----
        if (e.type != EntryType.comic) ...[
          const SectionLabel('New chapters'),
          _IncognitoSourceRow(entry: e, run: run),
        ],

        // ---- Auto-download ----
        if (DownloadStore.supported &&
            ref.watch(readingLinksProvider.select((m) => m.containsKey(e.id))))
          AutoDownloadRow(entryId: e.id),

        // ---- Where you read it ----
        const SectionLabel('Where you read it'),
        _IncognitoReadOnRow(entry: e, run: run),

        // ---- Remove from Incognito ----
        if (allowRemove) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: c.error,
              side: BorderSide(color: c.error.withValues(alpha: 0.4)),
            ),
            onPressed: () async {
              final ok = await confirm(context,
                  title: 'Remove “${e.title}” from Incognito?',
                  message: 'This removes the series and its reading history.',
                  action: 'Remove',
                  destructive: true);
              if (ok != true || !context.mounted) return;
              Navigator.of(context).pop();
              ref.read(privateEntriesProvider.notifier).remove(e.id);
            },
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Remove from Incognito'),
          ),
        ] else ...[
          const SizedBox(height: 16),
          Text(
            'Switch to list view to remove',
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(color: c.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _IncognitoSourceRow extends ConsumerWidget {
  const _IncognitoSourceRow({required this.entry, required this.run});
  final Entry entry;
  final Future<void> Function(Future<void> Function()) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final notifier = ref.read(privateEntriesProvider.notifier);
    Future<void> pick() => run(() async {
          final m = await showSourcePicker(context, entry.title);
          if (m == null) return;
          await notifier.linkSource(entry, m);
          if (context.mounted) showSnack(context, 'Linked to “${m.title}”');
        });

    if (!entry.isLinked) {
      return OutlinedButton.icon(
        onPressed: pick,
        icon: const Icon(Icons.travel_explore_rounded),
        label: Text(entry.sourceId == noSourceFound
            ? 'No match found — pick the series'
            : 'Find series (cover + new chapters)'),
      );
    }

    final latest = entry.latestChapter;
    final checked = entry.latestCheckedAt;
    final unread = entry.unreadChapters;
    return Card(
      child: ListTile(
        leading: Icon(
          unread > 0 ? Icons.fiber_new_rounded : Icons.notifications_active_outlined,
          color: unread > 0 ? c.tertiary : c.primary,
        ),
        title: Text(latest == null
            ? 'MangaDex · no English chapters yet'
            : unread > 0
                ? 'Chapter $latest is out · $unread new'
                : 'Up to date · latest is Ch $latest'),
        subtitle: Text(checked == null
            ? 'Checked every 5 hours'
            : 'Checked ${relativeTime(checked)} · every 5 hours'),
        trailing: PopupMenuButton<String>(
          onSelected: (v) => switch (v) {
            'refresh' => run(() => notifier.refreshLatest(entry)),
            'change' => pick(),
            _ => run(() => notifier.unlinkSource(entry)),
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'refresh', child: Text('Check now')),
            PopupMenuItem(value: 'change', child: Text('Change series / cover')),
            PopupMenuItem(value: 'unlink', child: Text('Stop checking')),
          ],
        ),
      ),
    );
  }
}

class _IncognitoReadOnRow extends StatelessWidget {
  const _IncognitoReadOnRow({required this.entry, required this.run});
  final Entry entry;
  final Future<void> Function(Future<void> Function()) run;

  @override
  Widget build(BuildContext context) {
    final url = entry.readOnUrl;
    final c = context.colors;
    return Consumer(builder: (context, ref, _) {
      final notifier = ref.read(privateEntriesProvider.notifier);
      Future<void> edit() => run(() async {
            final v = await promptText(context,
                title: 'Where do you read this?',
                hint: 'https://…',
                initial: url ?? '',
                keyboard: TextInputType.url);
            if (v == null) return;
            var next = v.trim();
            if (next.isNotEmpty && !next.contains('://')) next = 'https://$next';
            final value = next.isEmpty ? null : next;
            if (value == url) return;
            await notifier.save(entry, entry.copyWith(readOnUrl: Nullable(value)));
          });

      if (url == null || url.isEmpty) {
        return OutlinedButton.icon(
          onPressed: edit,
          icon: const Icon(Icons.add_link_rounded),
          label: const Text('Add a reading link'),
        );
      }
      final host = Uri.tryParse(url)?.host ?? url;
      return Card(
        child: ListTile(
          leading: Icon(Icons.link_rounded, color: c.primary),
          title: Text(host, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: const Text('Tap to open'),
          onTap: () => launchUrl(Uri.parse(url),
              mode: LaunchMode.externalApplication),
          trailing: IconButton(
            tooltip: 'Edit link',
            icon: const Icon(Icons.edit_outlined),
            onPressed: edit,
          ),
        ),
      );
    });
  }
}
