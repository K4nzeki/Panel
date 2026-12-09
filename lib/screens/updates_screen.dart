import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/entry.dart';
import '../services/inbox.dart';
import '../state/inbox.dart';
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/dates.dart';
import '../utils/motion.dart';
import '../widgets/common.dart';
import '../widgets/entry_sheet.dart';

/// Opens the series an alert (or a tapped notification) is about.
Future<void> openSeries(
    BuildContext context, WidgetRef ref, String entryId) async {
  await ref.read(inboxProvider.notifier).markRead(entryId);
  List<Entry> list;
  try {
    list = await ref.read(entriesProvider.future);
  } catch (_) {
    list = ref.read(entriesProvider).value ?? const [];
  }
  if (!context.mounted) return;
  if (!list.any((e) => e.id == entryId)) {
    showSnack(context, 'This series is no longer in your list.');
    return;
  }
  await showEntrySheet(context, entryId);
}

/// "Updates" tab: every new-chapter notification, so you can jump straight
/// to the series.
class UpdatesScreen extends ConsumerWidget {
  const UpdatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checking = ref.watch(updateCheckingProvider);
    final last = ref.watch(lastUpdateCheckProvider).value;
    final entries = {
      for (final e in ref.watch(entriesProvider).value ?? const <Entry>[])
        e.id: e,
    };
    final alerts = ref.watch(inboxProvider);
    final unread = alerts.where((a) => !a.read).length;
    final c = context.colors;
    final inbox = ref.read(inboxProvider.notifier);

    Future<void> refresh() async {
      await ref.read(entriesProvider.notifier).checkUpdates(force: true);
      await inbox.reload();
    }

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              floating: true,
              snap: true,
              toolbarHeight: 84,
              titleSpacing: 20,
              bottom: checking
                  ? const PreferredSize(
                      preferredSize: Size.fromHeight(4),
                      child: LinearProgressIndicator(),
                    )
                  : null,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    checking
                        ? 'Checking for new chapters…'
                        : unread > 0
                            ? '$unread new'
                            : last == null
                                ? 'New chapters'
                                : 'Checked ${relativeTime(last)}',
                    style: context.text.labelLarge
                        ?.copyWith(color: c.onSurfaceVariant)
                        .tabular,
                  ),
                  const SizedBox(height: 2),
                  Text('Updates', style: context.text.headlineSmall),
                ],
              ),
              actions: [
                if (unread > 0)
                  IconButton(
                    tooltip: 'Mark all as read',
                    onPressed: inbox.markAllRead,
                    icon: const Icon(Icons.done_all_rounded),
                  ),
                if (alerts.isNotEmpty)
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v != 'clear') return;
                      final ok = await confirm(context,
                          title: 'Clear all updates?', action: 'Clear');
                      if (ok == true) await inbox.clear();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'clear', child: Text('Clear all')),
                    ],
                  ),
                const SizedBox(width: 8),
              ],
            ),
            if (alerts.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.notifications_none_rounded,
                  title: 'No new chapters yet',
                  message: 'When a series you are reading gets a new chapter, '
                      'it shows up here.',
                  action: FilledButton.icon(
                    onPressed: checking ? null : refresh,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(checking ? 'Checking…' : 'Check now'),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                sliver: SliverList.builder(
                  itemCount: alerts.length,
                  itemBuilder: (context, i) {
                    final a = alerts[i];
                    return _AlertTile(
                      key: ValueKey(a.entryId),
                      alert: a,
                      entry: entries[a.entryId],
                      onTap: () => openSeries(context, ref, a.entryId),
                      onDismissed: () async {
                        await inbox.remove(a.entryId);
                        if (context.mounted) {
                          showSnack(context, 'Removed',
                              action: SnackBarAction(
                                label: 'Undo',
                                onPressed: () => inbox.restore(a, i),
                              ));
                        }
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AlertTile extends ConsumerWidget {
  const _AlertTile({
    super.key,
    required this.alert,
    required this.entry,
    required this.onTap,
    required this.onDismissed,
  });

  final ChapterAlert alert;
  final Entry? entry;
  final VoidCallback onTap;
  final VoidCallback onDismissed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final e = entry;
    // Prefer what's in the list now (a cover may have been found since).
    final cover = (e?.coverUrl?.isNotEmpty ?? false) ? e!.coverUrl : alert.coverUrl;
    final info = ref.watch(filteredChaptersProvider(alert.entryId));
    final latest = info.latestFilteredChapter?.round() ?? alert.latest;
    final n = e != null ? (latest - e.chapter).clamp(0, 999999) : alert.unread;
    final caughtUp = e != null && n == 0;
    final isFilteredDiff = info.isFiltered &&
        info.latestFilteredChapter != null &&
        info.unfilteredLatest != null &&
        info.latestFilteredChapter != info.unfilteredLatest;

    final updateText = isFilteredDiff
        ? 'Chapter $latest is out (${info.unfilteredLatest} total) · $n new chapter${n == 1 ? '' : 's'}'
        : 'Chapter $latest is out · $n new chapter${n == 1 ? '' : 's'}';

    return Dismissible(
      key: ValueKey('dismiss-${alert.entryId}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDismissed(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: ShapeDecoration(
          color: c.errorContainer,
          shape: AppMotion.squircle(18),
        ),
        child: Icon(Icons.delete_outline_rounded, color: c.onErrorContainer),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TactilePress(
          pressedScale: 0.985,
          child: Material(
            color: alert.read ? c.surfaceContainerLow : c.surfaceContainer,
            shape: AppMotion.squircle(
              18,
              side: BorderSide(
                color: alert.read
                    ? c.outlineVariant
                    : c.primary.withValues(alpha: 0.35),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  CoverImage(
                      url: cover,
                      title: alert.title,
                      entryId: alert.entryId,
                      width: 52,
                      height: 78),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e?.title ?? alert.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium?.copyWith(
                            fontWeight:
                                alert.read ? FontWeight.w500 : FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          updateText,
                          style: context.text.bodySmall
                              ?.copyWith(color: c.onSurfaceVariant)
                              .tabular,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          caughtUp
                              ? '${relativeTime(alert.at)} · caught up'
                              : relativeTime(alert.at),
                          style: context.text.labelSmall
                              ?.copyWith(color: c.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (!alert.read)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(left: 8, right: 6),
                      decoration:
                          BoxDecoration(color: c.primary, shape: BoxShape.circle),
                    )
                  else
                    Icon(Icons.chevron_right_rounded, color: c.onSurfaceVariant),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
