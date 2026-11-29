import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/entry.dart';
import '../state/extensions.dart' show incognitoSourceIdsProvider;
import '../state/privacy.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/fuzzy.dart';
import '../widgets/common.dart';
import '../widgets/pin_prompt.dart';
import 'chapters_screen.dart';
import 'discover_source_browser.dart';
import 'extension_store_screen.dart' show langName;
import 'privacy_screen.dart';

enum _IncognitoView { saved, discover }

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

  @override
  void dispose() {
    _savedSearch.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_authenticating) return;
    setState(() {
      _authenticating = true;
      _authError = null;
    });
    final res = await BiometricAuth.authenticate(
      title: 'Unlock Incognito',
      subtitle: 'Verify your fingerprint or device lock to access Incognito',
    );
    if (!mounted) return;
    if (res.ok) {
      ref.read(incognitoUnlockedProvider.notifier).unlock();
      setState(() => _authenticating = false);
      return;
    }
    // Fallback to Hide Lock PIN if device biometric is unavailable and PIN is enabled.
    final lock = ref.read(hideLockProvider);
    if (res.unavailable && lock.enabled) {
      setState(() => _authenticating = false);
      final pinOk = await askPin(context, ref,
          title: 'Enter Hide Lock PIN', unlock: false);
      if (!mounted) return;
      if (pinOk) {
        ref.read(incognitoUnlockedProvider.notifier).unlock();
      } else {
        setState(() => _authError = 'Incorrect PIN');
      }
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
                    'Authenticate with your fingerprint to view saved series '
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
        if (savedQuery.isEmpty ||
            FuzzySearch.matchesAny(
                savedQuery, [e.title, if (e.author != null) e.author!]))
          e,
    ]..sort((a, b) => (b.createdAt ?? DateTime(0))
        .compareTo(a.createdAt ?? DateTime(0)));

    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            toolbarHeight: 72,
            titleSpacing: 20,
            title: const Text('Incognito'),
            actions: [
              IconButton(
                tooltip: 'Privacy settings',
                icon: const Icon(Icons.tune_rounded),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const PrivacyScreen()),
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
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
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
          if (_view == _IncognitoView.saved) ...[
            if (savedMap.isNotEmpty)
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
                      : 'No saved series match “$savedQuery”.',
                  action: savedMap.isEmpty
                      ? FilledButton.icon(
                          onPressed: () =>
                              setState(() => _view = _IncognitoView.discover),
                          icon: const Icon(Icons.explore_rounded),
                          label: const Text('Open Incognito Discover'),
                        )
                      : null,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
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
          width: 44,
          height: 62,
          radius: 8,
        ),
        title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: sub.isEmpty
            ? null
            : Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    context.text.labelSmall?.copyWith(color: c.onSurfaceVariant)),
        trailing: IconButton(
          tooltip: 'Remove from Incognito',
          icon: Icon(Icons.close_rounded, color: c.onSurfaceVariant),
          onPressed: () =>
              ref.read(privateEntriesProvider.notifier).remove(entry.id),
        ),
        onTap: () => openChapters(context, entry.id),
      ),
    );
  }
}
