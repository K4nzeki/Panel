import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../models/entry.dart';
import '../state/providers.dart';
import '../services/local_store.dart';
import '../theme.dart';
import '../widgets/bar_chart.dart';
import '../widgets/common.dart';
import '../widgets/updates_button.dart';

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(entriesProvider).value ?? const <Entry>[];
    final counts = ref.watch(statusCountsProvider);
    final daily = ref.watch(chaptersPerDayProvider);
    final c = context.colors;
    final sc = context.statusColors;
    final inset = (MediaQuery.sizeOf(context).width - 840) / 2;
    final horizontalInset = inset > 16 ? inset : 16.0;

    // Every title's chapters, earlier read-throughs included: deleting a
    // title or lowering its chapter takes them off; a reread keeps them.
    final chapters = entries.fold<int>(0, (a, e) => a + e.chaptersCounted);
    final rereads = entries.fold<int>(0, (a, e) => a + e.reread);
    final byType = {for (final t in EntryType.values) t: 0};
    for (final e in entries) {
      byType[e.type] = byType[e.type]! + 1;
    }

    Future<void> refresh() async {
      ref.invalidate(chaptersPerDayProvider);
      ref.invalidate(readingDurationProvider);
      await ref.read(entriesProvider.notifier).refresh();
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
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Your reading',
                      style: context.text.labelLarge
                          ?.copyWith(color: c.onSurfaceVariant)),
                  const SizedBox(height: 2),
                  Text('Stats', style: context.text.headlineSmall),
                ],
              ),
              actions: const [UpdatesButton(), SizedBox(width: 8)],
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                  horizontalInset, 0, horizontalInset, 96 + MediaQuery.paddingOf(context).bottom),
              sliver: SliverList.list(children: [
                if (entries.isEmpty)
                  const _StatsEmptyHint(),
                // ---- One primary hero metric + three compact secondary metrics ----
                _PrimaryHeroStat(
                  label: 'Chapters read',
                  value: chapters,
                  contextLine:
                      'Across ${entries.length} title${entries.length == 1 ? '' : 's'}'
                      '${daily.value != null ? ' · +${daily.value!.fold<int>(0, (a, d) => a + d.chapters)} in 14d' : ''}',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _SecondaryStatTile(
                        label: 'Titles',
                        value: entries.length,
                        icon: Icons.collections_bookmark_outlined,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SecondaryStatTile(
                        label: 'Finished',
                        value: counts[EntryStatus.finished] ?? 0,
                        icon: Icons.task_alt_rounded,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SecondaryStatTile(
                        label: 'Rereads',
                        value: rereads,
                        icon: Icons.replay_rounded,
                      ),
                    ),
                  ],
                ),

                // ---- Time spent reading (only while actually reading) ----
                const SizedBox(height: 8),
                _SecondaryStatTile(
                  label: 'Time reading',
                  text: _timeText(ref.watch(readingDurationProvider).value),
                  icon: Icons.timer_outlined,
                  centered: true,
                ),

                // ---- Last 14 days ----
                const SectionLabel('Last 14 days'),
                _Panel(
                  // Keep showing the chart during a reload: no skeleton flash,
                  // no bar animation restart.
                  child: daily.when(
                    skipLoadingOnReload: true,
                    loading: () => const SkeletonChart(height: 220),
                    error: (e, _) => _PanelError(
                        message: friendlyError(e),
                        onRetry: () => ref.invalidate(chaptersPerDayProvider)),
                    data: (days) {
                      final total = days.fold<int>(0, (a, d) => a + d.chapters);
                      final avg = days.isEmpty ? 0.0 : total / days.length;
                      final prev7 = days.length >= 14
                          ? days.take(7).fold<int>(0, (a, d) => a + d.chapters)
                          : 0;
                      final last7 = days.length >= 14
                          ? days.skip(7).fold<int>(0, (a, d) => a + d.chapters)
                          : total;
                      final deltaPct = prev7 > 0
                          ? (((last7 - prev7) / prev7) * 100).round()
                          : null;
                      var streak = 0;
                      for (var i = days.length - 1; i >= 0; i--) {
                        if (days[i].chapters > 0) {
                          streak++;
                        } else if (i != days.length - 1) {
                          break; // today can still be 0 without breaking it
                        }
                      }
                      final fmt = DateFormat.Md();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            _Metric(
                              value: '$total',
                              label: deltaPct == null
                                  ? '14-day total'
                                  : '14-day (${deltaPct >= 0 ? '+' : ''}$deltaPct% wk)',
                            ),
                            _Metric(
                                value: avg.toStringAsFixed(1),
                                label: 'ch / day'),
                            _Metric(
                                value: '${streak}d',
                                label: 'active streak',
                                icon: Icons.local_fire_department_rounded),
                          ]),
                          if (total == 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Text(
                                'Your chart will fill in as you read.',
                                style: context.text.bodySmall?.copyWith(
                                  color: c.onSurfaceVariant,
                                ),
                              ),
                            )
                          else ...[
                            const SizedBox(height: 8),
                            SimpleBarChart(
                              labelEvery: 3,
                              unit: ' ch',
                              data: [
                                for (var i = 0; i < days.length; i++)
                                  BarDatum(
                                    i == days.length - 1
                                        ? 'Today'
                                        : fmt.format(days[i].day),
                                    days[i].chapters,
                                    highlight: i == days.length - 1,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),

                // ---- Status breakdown ----
                const SectionLabel('By status'),
                _Panel(
                  child: Column(children: [
                    for (final st in EntryStatus.values)
                      _BreakdownRow(
                        label: st.label,
                        count: counts[st] ?? 0,
                        fraction: entries.isEmpty
                            ? 0.0
                            : (counts[st] ?? 0) / entries.length,
                        color: sc.of(st),
                      ),
                  ]),
                ),

                // ---- Type breakdown ----
                const SectionLabel('By type'),
                _Panel(
                  child: Column(children: [
                    for (final t in EntryType.values)
                      _BreakdownRow(
                        label: t.label,
                        count: byType[t]!,
                        fraction: entries.isEmpty
                            ? 0.0
                            : byType[t]! / entries.length,
                      ),
                  ]),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsEmptyHint extends StatelessWidget {
  const _StatsEmptyHint();

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.insights_outlined, color: context.colors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Your reading history will appear here after you finish chapters. '
                  'Add a title and start reading to build your stats.',
                  style: context.text.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      );
}

/// One line of a breakdown: label, progress line, count. "By status" and
/// "By type" both use it, so they look the same.
class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.label,
    required this.count,
    required this.fraction,
    this.color,
  });

  final String label;
  final int count;
  final double fraction;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Flexible(
            flex: 2,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelLarge,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: ThinProgress(value: fraction, color: color)),
          const SizedBox(width: 10),
          Text(
            '$count',
            textAlign: TextAlign.right,
            style: context.text.labelLarge
                ?.copyWith(fontWeight: FontWeight.w800)
                .tabular,
          ),
        ]),
      );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      );
}

class _PanelError extends StatelessWidget {
  const _PanelError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 140,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(message, textAlign: TextAlign.center),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ]),
        ),
      );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label, this.icon});
  final String value;
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text(value, style: context.text.titleLarge),
              if (icon != null) ...[
                const SizedBox(width: 4),
                Icon(icon, size: 18, color: context.colors.primary),
              ],
            ]),
            Text(label,
                style: context.text.labelSmall
                    ?.copyWith(color: context.colors.onSurfaceVariant)),
          ],
        ),
      );
}

class _PrimaryHeroStat extends StatelessWidget {
  const _PrimaryHeroStat({
    required this.label,
    required this.value,
    required this.contextLine,
  });

  final String label;
  final int value;
  final String contextLine;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: ShapeDecoration(
        color: c.surfaceContainerLow,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.primary.withValues(alpha: 0.32)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: context.text.labelLarge
                      ?.copyWith(color: c.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: value.toDouble()),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 650),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, _) => Text(
                    NumberFormat.decimalPattern().format(v.round()),
                    style: context.text.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  contextLine,
                  style: context.text.labelSmall
                      ?.copyWith(color: c.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Icon(Icons.menu_book_rounded, color: c.primary, size: 28),
        ],
      ),
    );
  }
}

class _SecondaryStatTile extends StatelessWidget {
  const _SecondaryStatTile({
    required this.label,
    this.value,
    this.text,
    required this.icon,
    this.centered = false,
  });

  final String label;

  /// A count, shown with thousands separators; or [text] as it is.
  final int? value;
  final String? text;
  final IconData icon;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: ShapeDecoration(
        color: c.surfaceContainerLow,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: Column(
        crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
            mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
            children: [
              Icon(icon, color: c.onSurfaceVariant, size: 16),
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelSmall
                    ?.copyWith(color: c.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: centered ? Alignment.center : Alignment.centerLeft,
              child: Row(
                mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    text ?? NumberFormat.decimalPattern().format(value ?? 0),
                    style: context.text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Total active reading time as `00Hr:00Mins`: counted only while you scroll,
/// turn pages or tap in the reader, paused in the background or when idle.
String _timeText(Duration? time) =>
    time == null ? '–:––' : LocalStore.formatReadingDuration(time);
