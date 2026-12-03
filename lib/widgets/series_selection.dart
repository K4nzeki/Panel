import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/entry.dart';
import '../state/selection.dart';
import '../theme.dart';
import '../utils/motion.dart';
import 'common.dart';
import 'entry_sheet.dart' show confirm;

/// Where a series row / card stands in multi-select for [scope] (null = the
/// list has none). Long-press starts it, then a tap ticks or un-ticks.
({bool selecting, bool selected, VoidCallback toggle}) seriesSelection(
    WidgetRef ref, String? scope, String id) {
  if (scope == null) return (selecting: false, selected: false, toggle: () {});
  final sel = ref.watch(selectedSeriesProvider(scope));
  return (
    selecting: sel.isNotEmpty,
    selected: sel.contains(id),
    toggle: () => ref.read(selectedSeriesProvider(scope).notifier).state =
        sel.contains(id) ? (<String>{...sel}..remove(id)) : <String>{...sel, id},
  );
}

/// A ticked outline and check over [child].
class SelectOverlay extends StatelessWidget {
  const SelectOverlay(
      {super.key, required this.selected, required this.child, this.radius = 18});
  final bool selected;
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (!selected) return child;
    final c = context.colors;
    return Stack(children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: c.primary.withValues(alpha: 0.12),
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(radius),
                side: BorderSide(color: c.primary, width: 2),
              ),
            ),
          ),
        ),
      ),
      Positioned(
        top: 8,
        right: 8,
        child: Icon(Icons.check_circle_rounded, color: c.primary),
      ),
    ]);
  }
}

/// The bar under a series list while some are ticked: Delete, Change
/// status, Delete downloads. [all] is every entry of the list (to find the
/// ticked ones), [visible] what is shown now (for Select all).
class SeriesSelectionBar extends ConsumerWidget {
  const SeriesSelectionBar({
    super.key,
    required this.scope,
    required this.all,
    required this.visible,
  });
  final String scope;
  final List<Entry> all;
  final List<Entry> visible;

  bool get incognito => scope == incognitoScope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sel = ref.watch(selectedSeriesProvider(scope));
    final picked = [
      for (final e in all)
        if (sel.contains(e.id)) e,
    ];
    if (picked.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    void clear() => ref.read(selectedSeriesProvider(scope).notifier).state = {};

    Future<void> delete() async {
      final ok = await confirm(context,
          title: 'Delete ${picked.length} '
              'title${picked.length == 1 ? '' : 's'}?',
          message: incognito
              ? 'They are removed from Incognito. Your main list is not touched.'
              : 'They are removed from your list. You can undo right after.',
          action: 'Delete',
          destructive: true);
      if (ok != true || !context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      await removeSeries(ref, picked, incognito: incognito);
      clear();
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        content: Text('Removed ${picked.length} '
            'title${picked.length == 1 ? '' : 's'}'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
            label: 'Undo',
            onPressed: () => restoreSeries(ref, picked, incognito: incognito)),
      ));
    }

    Future<void> status() async {
      final s = await showModalBottomSheet<EntryStatus>(
        context: context,
        sheetAnimationStyle: AppMotion.sheet(context),
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text('Change status of ${picked.length}')),
            for (final s in EntryStatus.values)
              ListTile(
                title: Text(s.label),
                onTap: () => Navigator.pop(ctx, s),
              ),
          ]),
        ),
      );
      if (s == null) return;
      await setSeriesStatus(ref, picked, s, incognito: incognito);
      clear();
      if (context.mounted) {
        showSnack(context, '${picked.length} set to ${s.label}');
      }
    }

    Future<void> downloads() async {
      final n = downloadCounts(ref, picked);
      if (n.total == 0) {
        showSnack(context, 'None of these have downloads');
        return;
      }
      final ok = await confirm(context,
          title: 'Delete downloads?',
          message: 'Removes ${n.total - n.favorites} downloaded '
              'chapter${n.total - n.favorites == 1 ? '' : 's'} from this '
              'phone.${n.favorites == 0 ? '' : ' ${n.favorites} favorite '
                  'chapter${n.favorites == 1 ? '' : 's'} stay downloaded.'}',
          action: 'Delete',
          destructive: true);
      if (ok != true) return;
      final removed = await deleteSeriesDownloads(ref, picked);
      clear();
      if (context.mounted) {
        showSnack(context, 'Deleted $removed download${removed == 1 ? '' : 's'}');
      }
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surfaceContainerHigh,
        border: Border(
          top: BorderSide(
            color: c.outlineVariant.withValues(alpha: 0.5),
            width: 0.5,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(children: [
          IconButton(
              tooltip: 'Cancel',
              onPressed: clear,
              icon: const Icon(Icons.close_rounded)),
          Expanded(
            child: Text('${picked.length} selected',
                style: context.text.titleSmall),
          ),
          IconButton(
            tooltip: 'Select all',
            onPressed: () => ref
                .read(selectedSeriesProvider(scope).notifier)
                .state = {for (final e in visible) e.id},
            icon: const Icon(Icons.select_all_rounded),
          ),
          IconButton(
              tooltip: 'Change status',
              onPressed: status,
              icon: const Icon(Icons.swap_horiz_rounded)),
          IconButton(
              tooltip: 'Delete downloads',
              onPressed: downloads,
              icon: const Icon(Icons.download_done_rounded)),
          IconButton(
              tooltip: 'Delete',
              onPressed: delete,
              icon: Icon(Icons.delete_outline_rounded, color: c.error)),
        ]),
      ),
    );
  }
}
