import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/entry.dart';
import '../models/release_prediction.dart' show nextChapterLabel;
import '../models/reader.dart';
import '../screens/chapters_screen.dart';
import '../services/downloads.dart' show DownloadStore;
import '../services/mangadex.dart';
import '../state/downloads.dart';
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/motion.dart';
import '../utils/dates.dart';
import '../utils/title_case.dart';
import 'common.dart';
import 'entry_card.dart';

/// The title's sheet. [allowRemove] false hides "Delete from list": the
/// grid views pass it, so a title can't be removed from the cover grid
/// (list view, and the sheet from there, still can).
Future<void> showEntrySheet(BuildContext context, String entryId,
    {bool allowRemove = true}) {
  return showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: AppMotion.sheet(context),
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      snap: true,
      snapSizes: const [0.82],
      builder: (context, controller) =>
          _EntrySheet(
              entryId: entryId,
              controller: controller,
              allowRemove: allowRemove),
    ),
  );
}

class _EntrySheet extends ConsumerWidget {
  const _EntrySheet(
      {required this.entryId,
      required this.controller,
      required this.allowRemove});

  final bool allowRemove;
  final String entryId;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(entriesProvider.select((s) {
      for (final x in s.value ?? const <Entry>[]) {
        if (x.id == entryId) return x;
      }
      return null;
    }));
    if (e == null) {
      return const SizedBox(height: 200);
    }
    final c = context.colors;
    final notifier = ref.read(entriesProvider.notifier);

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
          20,
          0,
          20,
          24 +
              MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom),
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AppRadius.xs),
                          onLongPress: () => copyTitle(context, e.title),
                          onTap: () => run(() async {
                            final t = await promptText(
                              context,
                              title: 'Rename title',
                              initial: e.title,
                            );
                            if (t == null ||
                                t.trim().isEmpty ||
                                t.trim() == e.title) {
                              return;
                            }
                            final newTitle =
                                e.isPrivate ? t.trim() : titleCase(t.trim());
                            await notifier.save(
                              e,
                              e.copyWith(title: newTitle),
                              {'title': newTitle},
                            );
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: e.title),
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 6),
                                      child: Icon(
                                        Icons.edit_rounded,
                                        size: 16,
                                        color: c.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              style: context.text.titleLarge?.copyWith(
                                height: 1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy title',
                        icon: Icon(
                          Icons.copy_rounded,
                          size: 18,
                          color: c.onSurfaceVariant,
                        ),
                        onPressed: () => copyTitle(context, e.title),
                      ),
                    ],
                  ),
                  if (e.author != null && e.author!.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      e.author!,
                      style: context.text.bodyMedium?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [StatusBadge(e.status), TagChip(e.type.label)],
                  ),
                  const SizedBox(height: 10),
                  if (e.createdAt != null)
                    Text(
                      'Added ${relativeTime(e.createdAt!)}'
                      '${e.lastReadAt != null ? ' · read ${relativeTime(e.lastReadAt!)}' : ''}',
                      style: context.text.labelSmall?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),

        // ---- Read ----
        const SizedBox(height: AppSpace.lg),
        ReadRow(entry: e),

        // ---- Chapter stepper (set progress by hand) ----
        const SizedBox(height: AppSpace.lg),
        Builder(builder: (context) {
          final info = ref.watch(filteredChaptersProvider(entryId));
          final list = ref.watch(chaptersProvider(entryId));
          if (info.isEmpty && !list.loading && list.chapters.isNotEmpty) {
            return Container(
              padding: const EdgeInsets.all(AppSpace.lg),
              decoration: ShapeDecoration(
                color: c.surfaceContainerLow,
                shape: AppMotion.squircle(
                  AppRadius.xl,
                  side: BorderSide(color: c.outlineVariant),
                ),
              ),
              child: Column(
                children: [
                  const Icon(Icons.filter_list_off_rounded, size: 32),
                  const SizedBox(height: 8),
                  const Text('No chapters match the active scanlator filter'),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => run(() async {
                      ref.read(readingLinksProvider.notifier).setScanlators(entryId, const {});
                    }),
                    child: const Text('Reset filter'),
                  ),
                ],
              ),
            );
          }

          final currentIndex = info.findCurrentIndex(e.chapter);
          final order = info.readingOrderList;
          final canPrev = !info.isEmpty && currentIndex > 0 && e.chapter > 0;
          final canNext = !info.isEmpty && order.isNotEmpty && currentIndex < order.length - 1;
          final maxCh = info.filteredTotal > 0 ? info.filteredTotal : e.knownChapters;
          final filteredProgress = info.filteredTotal > 0 && currentIndex >= 0
              ? ((currentIndex + 1) / info.filteredTotal).clamp(0.0, 1.0).toDouble()
              : e.progress;

          return Container(
            padding: const EdgeInsets.all(AppSpace.lg),
            decoration: ShapeDecoration(
              color: c.surfaceContainerLow,
              shape: AppMotion.squircle(
                AppRadius.xl,
                side: BorderSide(color: c.outlineVariant),
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    RoundIconButton(
                      icon: Icons.remove_rounded,
                      tooltip: 'Previous chapter (-1)',
                      onTap: canPrev
                          ? () => run(() => notifier.bumpFilteredChapter(e, -1))
                          : null,
                    ),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        onTap: () => run(() async {
                          if (info.readingOrderList.isEmpty) {
                            final v = await promptNumber(
                              context,
                              title: 'Current chapter',
                              initial: e.chapter,
                              max: maxCh,
                            );
                            if (v == null || v == e.chapter) return;
                            await notifier.setChapter(e, v);
                            return;
                          }
                          final selected = await showDialog<ChapterInfo>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Jump to chapter'),
                              content: SizedBox(
                                width: double.maxFinite,
                                height: 300,
                                child: ListView.builder(
                                  itemCount: info.readingOrderList.length,
                                  itemBuilder: (ctx, i) {
                                    final ch = info.readingOrderList[i];
                                    return ListTile(
                                      title: Text(ch.name),
                                      subtitle: ch.scanlatorLabel != 'Unknown' ? Text(ch.scanlatorLabel) : null,
                                      onTap: () => Navigator.pop(ctx, ch),
                                    );
                                  },
                                ),
                              ),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                              ],
                            ),
                          );
                          if (selected == null) return;
                          await notifier.setChapterInFilter(e, selected);
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpace.xs,
                          ),
                          child: Column(
                            children: [
                              Text(
                                'Chapter',
                                style: context.text.labelMedium?.copyWith(
                                  color: c.onSurfaceVariant,
                                ),
                              ),
                              AnimatedSwitcher(
                                duration: AppMotion.fadeDur(context),
                                switchInCurve: AppMotion.ease,
                                transitionBuilder:
                                    (child, anim) => FadeTransition(
                                      opacity: anim,
                                      child:
                                          AppMotion.reduceMotion(context)
                                              ? child
                                              : ScaleTransition(
                                                scale: Tween<double>(
                                                  begin: 0.92,
                                                  end: 1,
                                                ).animate(anim),
                                                child: child,
                                              ),
                                    ),
                                child: Text(
                                  '${e.chapter}',
                                  key: ValueKey(e.chapter),
                                  style:
                                      context.text.displaySmall
                                          ?.copyWith(fontWeight: FontWeight.w700)
                                          .tabular,
                                ),
                              ),
                              Text(
                                info.subtitleLabel,
                                style:
                                    context.text.labelMedium
                                        ?.copyWith(color: c.onSurfaceVariant)
                                        .tabular,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    RoundIconButton(
                      icon: Icons.add_rounded,
                      tooltip: 'Next chapter (+1)',
                      onTap: canNext
                          ? () => run(() => notifier.bumpFilteredChapter(e, 1))
                          : null,
                    ),
                  ],
                ),
                if (filteredProgress != null) ...[
                  const SizedBox(height: 14),
                  ThinProgress(
                    value: filteredProgress,
                    color: context.statusColors.of(e.status),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: canNext
                          ? () => run(() => notifier.bumpFilteredChapter(e, 5))
                          : null,
                      icon: const Icon(Icons.fast_forward_rounded, size: 18),
                      label: const Text('+5 chapters'),
                    ),
                  ],
                ),
                // Smart Update: when the next chapter is likely (Reading only).
                if (e.status == EntryStatus.reading &&
                    nextChapterLabel(e.nextRelease()) != null) ...[
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      nextChapterLabel(e.nextRelease())!,
                      style: context.text.labelMedium?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        }),

        // ---- Status ----
        const SectionLabel('Status'),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          children: [
            for (final s in EntryStatus.values)
              _StatusChoice(
                status: s,
                selected: s == e.status,
                onTap: () => run(() => notifier.setStatus(e, s)),
              ),
          ],
        ),

        // ---- Source & updates ----
        if (e.type != EntryType.comic) ...[
          const SectionLabel('New chapter updates'),
          SourceRow(entry: e, run: run),
        ],

        // ---- Auto-download (titles read in Panel) ----
        if (DownloadStore.supported &&
            ref.watch(readingLinksProvider.select((m) => m.containsKey(e.id))))
          AutoDownloadRow(entryId: e.id),

        // ---- Advanced / More details ----
        const SizedBox(height: AppSpace.lg),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            childrenPadding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              0,
              AppSpace.lg,
              AppSpace.lg,
            ),
            title: Text('More details', style: context.text.titleSmall),
            subtitle: Text(
              [
                e.type.label,
                if (e.reread > 0) '${e.reread} rereads',
                if (e.readOnUrl != null && e.readOnUrl!.isNotEmpty)
                  'Link saved',
              ].join(' · '),
              style: context.text.labelSmall?.copyWith(
                color: c.onSurfaceVariant,
              ),
            ),
            children: [
              // ---- Type ----
              const SectionLabel('Type'),
              SegmentedButton<EntryType>(
                showSelectedIcon: false,
                segments: [
                  for (final t in EntryType.values)
                    ButtonSegment(value: t, label: Text(t.label)),
                ],
                selected: {e.type},
                onSelectionChanged:
                    (sel) => run(
                      () => notifier.save(
                        e,
                        e.copyWith(type: sel.first),
                        {'type': sel.first.label},
                      ),
                    ),
              ),

              // ---- Rereads ----
              const SectionLabel('Rereads'),
              Row(
                children: [
                  RoundIconButton(
                    icon: Icons.remove_rounded,
                    tooltip: 'Decrease rereads',
                    small: true,
                    onTap:
                        e.reread > 0
                            ? () => run(
                              () => notifier.save(
                                e,
                                e.copyWith(reread: e.reread - 1),
                                {'reread': e.reread - 1},
                              ),
                            )
                            : null,
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      '${e.reread}',
                      textAlign: TextAlign.center,
                      style: context.text.titleLarge?.tabular,
                    ),
                  ),
                  RoundIconButton(
                    icon: Icons.add_rounded,
                    tooltip: 'Increase rereads',
                    small: true,
                    onTap: () => run(() => notifier.addReread(e)),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(
                      'Each reread counts as another finish in your stats. '
                      'Adding one starts the chapter over at 0; chapters you '
                      'already read stay in Stats.',
                      style: context.text.bodySmall?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),

              // ---- Genres / tags (from the source it's read on) ----
              SeriesTags(entryId: e.id),

              // ---- Read on ----
              const SectionLabel('Where you read it'),
              _ReadOnRow(entry: e, run: run),
            ],
          ),
        ),

        // ---- Danger ---- (not from the grid views)
        if (allowRemove) ...[
          const SizedBox(height: AppSpace.lg),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: c.error,
              side: BorderSide(color: c.error.withValues(alpha: 0.4)),
            ),
            onPressed: () async {
              final ok = await confirm(
                context,
                title: 'Delete “${e.title}”?',
                message: 'You can undo right after.',
                action: 'Delete',
                destructive: true,
              );
              if (ok != true || !context.mounted) return;
              Navigator.of(context).pop();
              await deleteWithUndo(context, ref, e);
            },
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Delete from list'),
          ),
        ],
      ],
    );
  }
}

/// Resume (opens the reader where you stopped) and the chapter list.
class ReadRow extends ConsumerWidget {
  const ReadRow({super.key, required this.entry});
  final Entry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final link = ref.watch(readingLinksProvider.select((m) => m[entry.id]));
    final downloaded = ref.watch(downloadsProvider.select(
        (s) => s.done.values.where((d) => d.entryId == entry.id).length));
    // The chapter list (saved copy first, then fresh) lets the button name
    // the exact chapter Resume opens, e.g. the next one after a finished one.
    final chapters = link == null
        ? const <ChapterInfo>[]
        : ref.watch(chaptersProvider(entry.id).select((l) => l.chapters));
    final label = readButtonLabel(entry, link, chapters);

    Future<void> resume() async {
      try {
        await resumeReading(context, ref, entry);
      } catch (err) {
        if (context.mounted) showSnack(context, friendlyError(err), error: true);
      }
    }

    final where = link == null ? null : _where(link, downloaded);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
              onPressed: resume,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: () => openChapters(context, entry.id),
            icon: const Icon(Icons.format_list_numbered_rounded),
            label: const Text('Chapters'),
          ),
        ]),
        if (where != null) ...[
          const SizedBox(height: 6),
          Text(where,
              textAlign: TextAlign.center,
              style: context.text.labelSmall?.copyWith(color: c.onSurfaceVariant)),
        ],
      ],
    );
  }

  /// "Reading on MangaDex · stopped at Ch 12 · 24 pages, on page 4 · 3 downloaded".
  static String _where(ReadingLink link, int downloaded) {
    final n = link.lastChapterNumber;
    final pages = link.lastPageCount;
    final stopped = n == null
        ? null
        : '${link.lastFinished ? 'finished' : 'stopped at'} Ch ${_num(n)}'
            '${pages != null ? ' · $pages page${pages == 1 ? '' : 's'}' : ''}'
            '${pages != null && !link.lastFinished ? ', on page ${link.lastPage + 1}' : ''}';
    return [
      'Reading on ${link.sourceName}',
      if (stopped != null) stopped,
      if (downloaded > 0) '$downloaded downloaded',
    ].join(' · ');
  }

  static String _num(double n) =>
      n == n.roundToDouble() ? '${n.toInt()}' : '$n';
}

class _ReadOnRow extends StatelessWidget {
  const _ReadOnRow({required this.entry, required this.run});
  final Entry entry;
  final Future<void> Function(Future<void> Function()) run;

  @override
  Widget build(BuildContext context) {
    final url = entry.readOnUrl;
    final c = context.colors;
    return Consumer(builder: (context, ref, _) {
      final notifier = ref.read(entriesProvider.notifier);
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
            await notifier.save(entry, entry.copyWith(readOnUrl: Nullable(value)),
                {'read_on_url': value});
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

class SourceRow extends ConsumerWidget {
  const SourceRow({
    super.key,
    required this.entry,
    required this.run,
    this.linkSource,
    this.refreshLatest,
    this.unlinkSource,
  });
  final Entry entry;
  final Future<void> Function(Future<void> Function()) run;

  /// Overrides for a different store (Incognito). Null = the main list;
  /// `??` keeps [entriesProvider] unread when an override is given.
  final Future<void> Function(Entry, SourceManga)? linkSource;
  final Future<void> Function(Entry)? refreshLatest;
  final Future<void> Function(Entry)? unlinkSource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final link = linkSource ?? ref.read(entriesProvider.notifier).linkSource;
    final refresh =
        refreshLatest ?? ref.read(entriesProvider.notifier).refreshLatest;
    final unlink =
        unlinkSource ?? ref.read(entriesProvider.notifier).unlinkSource;
    Future<void> pick() => run(() async {
          final m = await showSourcePicker(context, entry.title);
          if (m == null) return;
          await link(entry, m);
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

    final info = ref.watch(filteredChaptersProvider(entry.id));
    final latest = info.latestFilteredChapter?.round() ?? entry.latestChapter;
    final unread = info.latestFilteredChapter != null
        ? (info.latestFilteredChapter!.floor() - entry.chapter).clamp(0, 999999)
        : entry.unreadChapters;
    final isFilteredDiff = info.isFiltered &&
        info.latestFilteredChapter != null &&
        info.unfilteredLatest != null &&
        info.latestFilteredChapter != info.unfilteredLatest;
    final checked = entry.latestCheckedAt;
    return Card(
      child: ListTile(
        leading: Icon(
          unread > 0 ? Icons.fiber_new_rounded : Icons.notifications_active_outlined,
          color: unread > 0 ? c.tertiary : c.primary,
        ),
        title: Text(latest == null
            ? 'MangaDex · no English chapters yet'
            : unread > 0
                ? (isFilteredDiff
                    ? 'Chapter $latest is out (${info.unfilteredLatest} total) · $unread new'
                    : 'Chapter $latest is out · $unread new')
                : (isFilteredDiff
                    ? 'Up to date · latest is Ch $latest (${info.unfilteredLatest} total)'
                    : 'Up to date · latest is Ch $latest')),
        subtitle: Text(checked == null
            ? 'Checked every 5 hours'
            : 'Checked ${relativeTime(checked)} · every 5 hours'),
        trailing: PopupMenuButton<String>(
          onSelected: (v) => switch (v) {
            'refresh' => run(() => refresh(entry)),
            'change' => pick(),
            _ => run(() => unlink(entry)),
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

/// Lets the reader pick the right series on MangaDex (with covers, so the
/// correct one is easy to spot). Returns null if cancelled.
Future<SourceManga?> showSourcePicker(BuildContext context, String title) {
  return showModalBottomSheet<SourceManga>(
    context: context,
    sheetAnimationStyle: AppMotion.sheet(context),
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, controller) =>
          _SourcePicker(initial: title, controller: controller),
    ),
  );
}

class _SourcePicker extends ConsumerStatefulWidget {
  const _SourcePicker({required this.initial, required this.controller});
  final String initial;
  final ScrollController controller;

  @override
  ConsumerState<_SourcePicker> createState() => _SourcePickerState();
}

class _SourcePickerState extends ConsumerState<_SourcePicker> {
  late final _query = TextEditingController(text: widget.initial);
  Future<List<SourceManga>>? _results;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() => setState(() {
        _results = ref.read(mangaDexProvider).search(_query.text, limit: 20);
      });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Search MangaDex',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward_rounded),
                onPressed: _search,
              ),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<SourceManga>>(
            future: _results,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const SkeletonList(count: 5, hasCover: true);
              }
              if (snap.hasError) {
                return Center(child: Text(friendlyError(snap.error!)));
              }
              final list = snap.data ?? const [];
              if (list.isEmpty) {
                return const Center(child: Text('No series found. Try another name.'));
              }
              return ListView.builder(
                controller: widget.controller,
                padding: EdgeInsets.fromLTRB(
                    12, 0, 12, 24 + MediaQuery.paddingOf(context).bottom),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final m = list[i];
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).pop(m),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            CoverImage(
                                url: m.coverUrl, title: m.title, width: 56, height: 80),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(m.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.text.titleSmall),
                                  const SizedBox(height: 4),
                                  Text(
                                    [
                                      if (m.status != null) m.status!,
                                      if (m.year != null) '${m.year}',
                                    ].join(' · '),
                                    style: context.text.labelSmall
                                        ?.copyWith(color: c.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _StatusChoice extends StatelessWidget {
  const _StatusChoice({
    required this.status,
    required this.selected,
    required this.onTap,
  });

  final EntryStatus status;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = context.statusColors.of(status);
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Status: ${status.label}',
      child: TactilePress(
        pressedScale: 0.96,
        child: AnimatedContainer(
          duration: AppMotion.fadeDur(context),
          curve: AppMotion.ease,
          decoration: ShapeDecoration(
            color:
                selected ? color.withValues(alpha: 0.14) : c.surfaceContainerLow,
            shape: AppMotion.squircle(
              AppRadius.md,
              side: BorderSide(
                color: selected ? color : c.outlineVariant,
                width: selected ? 1.5 : 1,
              ),
            ),
          ),
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      StatusColors.iconOf(status),
                      size: 16,
                      color: selected ? color : c.onSurfaceVariant,
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Text(
                      status.label,
                      style: context.text.labelLarge?.copyWith(
                        color: selected ? color : c.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.small = false,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final bool small;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = small ? 48.0 : 56.0;
    final btn = TactilePress(
      enabled: onTap != null,
      pressedScale: 0.92,
      child: Material(
        color: c.surfaceContainerHigh,
        shape: const CircleBorder(),
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: small ? 22 : 28,
              color:
                  onTap == null
                      ? c.onSurface.withValues(alpha: 0.3)
                      : c.onSurface,
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return btn;
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(message: tooltip!, child: btn),
    );
  }
}

// ---------------------------------------------------------------------------
// Small dialogs used around the app
// ---------------------------------------------------------------------------

Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  TextInputType keyboard = TextInputType.text,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: keyboard,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Save')),
      ],
    ),
  );
}

/// Returns the entered number, or null if cancelled. With [allowEmpty], an
/// empty field also returns null (meaning "clear it") — callers compare
/// against the old value.
Future<int?> promptNumber(
  BuildContext context, {
  required String title,
  int? initial,
  int? max,
  bool allowEmpty = false,
}) async {
  final controller = TextEditingController(text: initial?.toString() ?? '');
  final result = await showDialog<({int? value})>(
    context: context,
    builder: (ctx) {
      void submit() {
        final t = controller.text.trim();
        if (t.isEmpty) {
          if (allowEmpty) Navigator.pop(ctx, (value: null));
          return;
        }
        var v = int.tryParse(t);
        if (v != null && v >= 0) {
          if (max != null && max > 0 && v > max) v = max;
          Navigator.pop(ctx, (value: v));
        }
      }

      return AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
              hintText: allowEmpty ? 'Leave empty if unknown' : null),
          onSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: submit, child: const Text('Save')),
        ],
      );
    },
  );
  if (result == null) return initial; // cancelled → unchanged
  return result.value;
}

Future<bool?> confirm(
  BuildContext context, {
  required String title,
  String? message,
  String action = 'OK',
  bool destructive = false,
}) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: message != null ? Text(message) : null,
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                  foregroundColor: Theme.of(ctx).colorScheme.onError)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
}

/// "Download new chapters automatically" for one series.
class AutoDownloadRow extends ConsumerWidget {
  const AutoDownloadRow({super.key, required this.entryId});
  final String entryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(autoDownloadProvider.select((s) => s.contains(entryId)));
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        secondary: const Icon(Icons.download_for_offline_outlined),
        title: const Text('Auto-download new chapters'),
        subtitle: const Text('Chapters that come out are saved for offline'),
        value: on,
        onChanged: (v) =>
            ref.read(autoDownloadProvider.notifier).set(entryId, v),
      ),
    );
  }
}

