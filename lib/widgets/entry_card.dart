import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/entry.dart';
import '../models/release_prediction.dart' show nextChapterLabel;
import '../screens/chapters_screen.dart';
import '../state/downloads.dart';
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/motion.dart';
import '../utils/dates.dart';
import 'common.dart';
import 'series_selection.dart';
import 'entry_sheet.dart';

String chapterLabel(Entry e) {
  final total = e.knownChapters;
  if (e.status == EntryStatus.toRead && e.chapter == 0) {
    return total != null ? '$total chapters' : 'Not started';
  }
  return total != null ? 'Ch ${e.chapter} / $total' : 'Ch ${e.chapter}';
}

/// List row: cover, title, status, progress, and a big Resume button that
/// opens the reader where you stopped. Swipe left → delete, after a
/// confirmation (with Undo).
class EntryTile extends ConsumerWidget {
  const EntryTile({
    super.key,
    required this.entry,
    this.dragHandle,
    this.selectScope,
  });

  final Entry entry;
  final Widget? dragHandle;

  /// The list this sits in, for multi-select (null = none).
  final String? selectScope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final statusColor = context.statusColors.of(entry.status);
    final sel = seriesSelection(ref, selectScope, entry.id);

    return Dismissible(
      key: ValueKey('dismiss-${entry.id}'),
      direction:
          sel.selecting
              ? DismissDirection.none
              : DismissDirection.endToStart, // swipe left only
      background: _SwipeBg(
        color: c.error,
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        alignLeft: false,
      ),
      confirmDismiss: (_) async {
        final ok = await confirm(
          context,
          title: 'Delete “${entry.title}”?',
          message:
              'It will be removed from your list. You can undo right after.',
          action: 'Delete',
          destructive: true,
        );
        return ok == true; // cancelled → the row slides back
      },
      onDismissed: (_) => deleteWithUndo(context, ref, entry),
      // Presses in the moment a finger lands (no tap delay), springs back
      // on release; a scroll that starts on it cancels it.
      child: SelectOverlay(
        selected: sel.selected,
        radius: AppRadius.sm,
        child: TactilePress(
          pressedScale: 0.98,
          pressedOpacity: 1.0,
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              // TactilePress is the press feedback; no ripple on top of it.
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              onTap:
                  sel.selecting
                      ? sel.toggle
                      : () => showEntrySheet(context, entry.id),
              onLongPress:
                  selectScope != null
                      ? sel.toggle
                      : () => copyTitle(context, entry.title),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    CoverImage(
                      url: entry.coverUrl,
                      title: entry.title,
                      entryId: entry.id,
                      width: 58,
                      height: 87,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleSmall?.copyWith(
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (entry.hasNewChapters)
                                NewChaptersBadge(entry.unreadChapters),
                              StatusBadge(entry.status, dense: true),
                              TagChip(entry.type.label),
                              if (entry.reread > 0)
                                TagChip(
                                  '×${entry.reread}',
                                  icon: Icons.replay_rounded,
                                ),
                              if (ref.watch(
                                downloadsProvider.select(
                                  (s) =>
                                      s.downloadedEntryIds.contains(entry.id),
                                ),
                              ))
                                Tooltip(
                                  message: 'Has downloaded chapters',
                                  child: Icon(
                                    Icons.download_done_rounded,
                                    size: 16,
                                    color: c.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          // Smart Update: only for Reading titles with nothing
                          // new waiting.
                          if (entry.status == EntryStatus.reading &&
                              !entry.hasNewChapters &&
                              nextChapterLabel(entry.nextRelease()) !=
                                  null) ...[
                            const SizedBox(height: AppSpace.xs),
                            Text(
                              nextChapterLabel(entry.nextRelease())!,
                              style: context.text.labelSmall?.copyWith(
                                color: c.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpace.sm),
                          Row(
                            children: [
                              Text(
                                chapterLabel(entry),
                                style: context.text.labelMedium?.copyWith(
                                  color: c.onSurface,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (entry.lastReadAt != null) ...[
                                Text(
                                  '  ·  ',
                                  style: context.text.labelSmall?.copyWith(
                                    color: c.onSurfaceVariant,
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    relativeTime(entry.lastReadAt!),
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.labelSmall?.copyWith(
                                      color: c.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (entry.progress != null) ...[
                            const SizedBox(height: 6),
                            ThinProgress(
                              value: entry.progress,
                              color: statusColor,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    dragHandle ?? ResumeButton(entry: entry),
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

/// Opens the reader at your last chapter and page — or the next unread
/// chapter (the first one, if you haven't started). The first time, it asks
/// which source to read from.
class ResumeButton extends ConsumerWidget {
  const ResumeButton({super.key, required this.entry, this.compact = false});
  final Entry entry;

  /// Smaller round version for grid cards.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final link = ref.watch(readingLinksProvider.select((m) => m[entry.id]));
    final started = (link?.hasProgress ?? false) || entry.chapter > 0;
    Future<void> go() async {
      try {
        await resumeReading(context, ref, entry);
      } catch (e) {
        if (context.mounted) showSnack(context, friendlyError(e), error: true);
      }
    }

    // Bookmark only (no chapter list): cards don't fetch every title's
    // chapters just for a tooltip.
    final label = readButtonLabel(entry, link, const []);
    if (compact) {
      return Semantics(
        button: true,
        label: label,
        child: Tooltip(
          message: label,
          child: TactilePress(
            pressedScale: 0.90,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: go,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.primary,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.22),
                        width: 1,
                      ),
                    ),
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: c.onPrimary,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Tooltip(
      message: label,
      child: TactilePress(
        pressedScale: 0.94,
        child: Material(
          color: c.primary.withValues(alpha: 0.12),
          shape: AppMotion.squircle(
            AppRadius.md,
            side: BorderSide(color: c.primary.withValues(alpha: 0.24)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            onTap: go,
            child: SizedBox(
              width: 52,
              height: 52,
              child: Icon(
                started ? Icons.play_arrow_rounded : Icons.menu_book_rounded,
                color: c.primary,
                size: 28,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwipeBg extends StatelessWidget {
  const _SwipeBg({
    required this.color,
    required this.icon,
    required this.label,
    required this.alignLeft,
  });

  final Color color;
  final IconData icon;
  final String label;
  final bool alignLeft;

  @override
  Widget build(BuildContext context) {
    final children = [
      Icon(icon, color: color),
      const SizedBox(width: AppSpace.sm),
      Text(label, style: context.text.labelLarge?.copyWith(color: color)),
    ];
    return Container(
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.14),
        shape: AppMotion.squircle(AppRadius.lg),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
      alignment: alignLeft ? Alignment.centerLeft : Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: alignLeft ? children : children.reversed.toList(),
      ),
    );
  }
}

/// Grid card: big cover with title and progress over a gradient.
class EntryGridCard extends ConsumerWidget {
  const EntryGridCard({super.key, required this.entry, this.selectScope});
  final Entry entry;

  /// The list this sits in, for multi-select (null = none).
  final String? selectScope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusColor = context.statusColors.of(entry.status);
    final sel = seriesSelection(ref, selectScope, entry.id);
    return SelectOverlay(
      selected: sel.selected,
      child: TactilePress(
        pressedScale: 0.96,
        pressedOpacity: 1.0,
        child: GestureDetector(
          // Grid: the sheet has no Delete (list view does).
          onTap:
              sel.selecting
                  ? sel.toggle
                  : () => showEntrySheet(context, entry.id, allowRemove: false),
          onLongPress:
              selectScope != null
                  ? sel.toggle
                  : () => copyTitle(context, entry.title),
          child: CoverCardFrame(
            entry: entry,
            children: [
              Positioned(
                top: AppSpace.sm,
                left: AppSpace.sm,
                child: Semantics(
                  label: 'Status: ${entry.status.label}',
                  child: Tooltip(
                    message: entry.status.label,
                    child: Container(
                      padding: const EdgeInsets.all(AppSpace.xs),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Icon(
                        StatusColors.iconOf(entry.status),
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
              if (entry.hasNewChapters)
                Positioned(
                  top: 8,
                  right: 8,
                  child: NewChaptersBadge(entry.unreadChapters),
                ),
              Positioned(
                right: 2,
                bottom: 46,
                child: ResumeButton(entry: entry, compact: true),
              ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelLarge?.copyWith(
                        color: Colors.white,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      chapterLabel(entry),
                      style:
                          context.text.labelSmall
                              ?.copyWith(color: Colors.white70)
                              .tabular,
                    ),
                    if (entry.progress != null) ...[
                      const SizedBox(height: 6),
                      ThinProgress(value: entry.progress, color: statusColor),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "+3 new" pill for series with chapters out that you haven't read.
class NewChaptersBadge extends StatelessWidget {
  const NewChaptersBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: '$count new chapter${count == 1 ? '' : 's'} out',
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: 3,
        ),
        decoration: ShapeDecoration(
          color: c.tertiary,
          shape: AppMotion.squircle(AppRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.fiber_new_rounded, size: 14, color: c.onTertiary),
            const SizedBox(width: 3),
            Text(
              count > 99 ? '99+' : '+$count',
              style:
                  context.text.labelSmall
                      ?.copyWith(
                        color: c.onTertiary,
                        fontWeight: FontWeight.w800,
                      )
                      .tabular,
            ),
          ],
        ),
      ),
    );
  }
}

/// Deletes an entry and shows an "Undo" snackbar.
Future<void> deleteWithUndo(
  BuildContext context,
  WidgetRef ref,
  Entry entry,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final notifier = ref.read(entriesProvider.notifier);
  try {
    await notifier.remove(entry);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Removed “${entry.title}”'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await notifier.restore(entry);
            } catch (e) {
              messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
            }
          },
        ),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
  }
}

/// Asks first, then removes [entry] from your list with an "Undo"
/// snackbar (used by Discover's long-press and preview). Returns whether it
/// was removed.
Future<bool> confirmRemoveFromList(
  BuildContext context,
  WidgetRef ref,
  Entry entry,
) async {
  final ok = await confirm(
    context,
    title: 'Remove “${entry.title}” from your list?',
    message:
        'Its progress and the chapters it added to Stats are removed '
        'too. You can undo right after.',
    action: 'Remove',
    destructive: true,
  );
  if (ok != true || !context.mounted) return false;
  await deleteWithUndo(context, ref, entry);
  return true;
}
