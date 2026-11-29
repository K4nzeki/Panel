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
    final monthly = ref.watch(completionsPerMonthProvider);
    final c = context.colors;
    final sc = context.statusColors;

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
      ref.invalidate(completionsPerMonthProvider);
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
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              sliver: SliverList.list(children: [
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
                  unit: 'hrs:mins',
                  icon: Icons.timer_outlined,
                ),

                // ---- Last 14 days ----
                const SectionLabel('Last 14 days'),
                _Panel(
                  child: daily.when(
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
                      );
                    },
                  ),
                ),

                // ---- Finished per month ----
                const SectionLabel('Finished per month'),
                _Panel(
                  child: monthly.when(
                    loading: () => const SkeletonChart(height: 200),
                    error: (e, _) => _PanelError(
                        message: friendlyError(e),
                        onRetry: () =>
                            ref.invalidate(completionsPerMonthProvider)),
                    data: (months) {
                      final fmt = DateFormat.MMM();
                      final thisMonth = months.isEmpty ? 0 : months.last.count;
                      final lastMonth =
                          months.length >= 2 ? months[months.length - 2].count : 0;
                      final diff = thisMonth - lastMonth;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            _Metric(
                              value: '$thisMonth',
                              label: months.length >= 2
                                  ? 'this month (${diff >= 0 ? '+' : ''}$diff vs last)'
                                  : 'this month',
                            ),
                            _Metric(
                                value:
                                    '${months.fold<int>(0, (a, m) => a + m.count)}',
                                label: '6-month total'),
                          ]),
                          const SizedBox(height: 8),
                          SimpleBarChart(
                            height: 120,
                            color: c.primary,
                            data: [
                              for (var i = 0; i < months.length; i++)
                                BarDatum(fmt.format(months[i].month),
                                    months[i].count,
                                    highlight: i == months.length - 1),
                            ],
                          ),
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
          SizedBox(
              width: 72,
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelLarge)),
          Expanded(child: ThinProgress(value: fraction, color: color)),
          SizedBox(
            width: 44,
            child: Text('$count',
                textAlign: TextAlign.right,
                style: context.text.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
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
                Icon(icon, size: 18, color: const Color(0xFFF97316)),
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
    this.unit,
    required this.icon,
  });

  final String label;

  /// A count, shown with thousands separators; or [text] as it is.
  final int? value;
  final String? text;

  /// Small unit after the figure (e.g. `hrs:mins`).
  final String? unit;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: ShapeDecoration(
        color: c.surfaceContainerLow,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: c.onSurfaceVariant, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelSmall
                      ?.copyWith(color: c.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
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
                if (unit != null) ...[
                  const SizedBox(width: 6),
                  Text(unit!,
                      style: context.text.labelSmall
                          ?.copyWith(color: c.onSurfaceVariant)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Total active reading time as `hrs:mins`: counted only while you scroll,
/// turn pages or tap in the reader, paused in the background or when idle.
String _timeText(Duration? time) =>
    time == null ? '–:––' : LocalStore.formatReadingDuration(time);
