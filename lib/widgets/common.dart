import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/entry.dart';
import '../services/cover_cache.dart';
import '../state/providers.dart';
import '../state/reader.dart' show seriesTagsProvider;
import '../theme.dart';
import '../utils/motion.dart';
import '../utils/window_class.dart';

/// Cover art with a tasteful placeholder (title initial on a tinted card)
/// while loading, when missing, or when the image fails.
///
/// Covers are saved on the phone ([CoverCache]) the first time they load
/// and always shown from there afterwards, so they work offline. The
/// placeholder only stays when a cover was never saved and there's no
/// connection; it tries again when the connection comes back.
class CoverImage extends ConsumerWidget {
  const CoverImage({
    super.key,
    required this.url,
    required this.title,
    this.entryId,
    this.width,
    this.height,
    this.radius = AppRadius.sm,
  });

  final String? url;
  final String title;

  /// The library title this is the cover of: when [url] isn't saved yet
  /// (or is empty), the cover saved for it before is shown instead of a
  /// placeholder — e.g. offline right after its link changed.
  final String? entryId;
  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = url?.trim();
    // A cover that failed while offline loads again once you're back.
    final online = ref.watch(onlineProvider);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Continuous (superellipse) corners, like the cards around covers.
    return Semantics(
      label: title.trim().isEmpty ? 'Series cover' : '$title cover',
      image: true,
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: width,
          height: height,
          child:
              u == null || u.isEmpty
                  ? _remembered(context, dpr) ?? _Placeholder(title: title)
                  // Decodes the cover at the size it's drawn, not full size: a
                  // grid of covers then takes a fraction of the memory.
                  : LayoutBuilder(
                    builder:
                        (context, box) => _image(
                          context,
                          u,
                          online,
                          decodeWidth(
                            width ?? (box.hasBoundedWidth ? box.maxWidth : null),
                            dpr,
                          ),
                        ),
                  ),
        ),
      ),
    );
  }

  /// Pixels to decode a cover drawn [logical] wide at: a little extra for
  /// covers cropped to fill their box, rounded up to a step of 64 so the
  /// same cover in similar places shares one decoded image. Null (full
  /// size) when the width isn't known.
  static int? decodeWidth(double? logical, double dpr) {
    if (logical == null || !logical.isFinite || logical <= 0) return null;
    final px = (logical * dpr * 1.25).ceil();
    final stepped = ((px + 63) ~/ 64) * 64;
    return stepped.clamp(64, 1024);
  }

  /// The cover saved earlier for [entryId] / [title], for a title with no
  /// cover link right now.
  Widget? _remembered(BuildContext context, double dpr) {
    if (entryId == null) return null;
    final f = CoverCache.savedForEntrySync(entryId: entryId, title: title);
    if (f == null) return null;
    return Image.file(
      f,
      fit: BoxFit.cover,
      width: width,
      height: height,
      cacheWidth: decodeWidth(width, dpr),
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => _Placeholder(title: title),
    );
  }

  Widget _image(BuildContext context, String u, bool online, int? cacheWidth) {
    final placeholder = _Placeholder(title: title);
    Widget frame(BuildContext context, Widget child, int? frame, bool sync) {
      if (sync) return child;
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: frame == null ? placeholder : child,
      );
    }

    final saved = CoverCache.savedSync(u);
    if (saved != null) {
      // Saved: straight from the phone, no network involved.
      return Image.file(
        saved,
        key: ValueKey('file:$u'),
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) {
          // The saved copy can't be shown: drop it so it downloads again.
          unawaited(CoverCache.forget(u));
          return placeholder;
        },
        frameBuilder: frame,
      );
    }
    // Not saved yet, but an earlier cover of this title is: show that one
    // from the phone (the library's background save gets the new one).
    final earlier =
        entryId == null
            ? null
            : CoverCache.savedForEntrySync(entryId: entryId, title: title);
    if (earlier != null) {
      return Image.file(
        earlier,
        key: ValueKey('file:${earlier.path}'),
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => placeholder,
        frameBuilder: frame,
      );
    }
    final ImageProvider remote =
        CoverCache.supported ? CachedCoverProvider(u) : NetworkImage(u);
    return Image(
      key: ValueKey('net:$u#$online'),
      image: ResizeImage.resizeIfNeeded(cacheWidth, null, remote),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder,
      frameBuilder: frame,
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final initial = title.trim().isEmpty ? '?' : title.trim()[0].toUpperCase();
    return DecoratedBox(
      decoration: BoxDecoration(color: c.surfaceContainerHigh),
      child: Center(
        child: ExcludeSemantics(
          child: Text(
            initial,
            style: context.text.headlineSmall?.copyWith(
              color: c.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded status pill with icon + label so status is never color-only.
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key, this.dense = false});
  final EntryStatus status;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final color = context.statusColors.of(status);
    return Semantics(
      label: 'Status: ${status.label}',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: dense ? AppSpace.sm : 10,
          vertical: dense ? 3 : AppSpace.xs,
        ),
        decoration: ShapeDecoration(
          color: color.withValues(alpha: 0.14),
          shape: AppMotion.squircle(AppRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              StatusColors.iconOf(status),
              size: dense ? 13 : 15,
              color: color,
            ),
            const SizedBox(width: AppSpace.xs),
            Text(
              status.label,
              style: context.text.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Neutral tag (e.g. the title's type).
/// A series' genres / tags: flat chips with a 1px border, no fill gradient.
/// Nothing (not even a gap) when there are none.
class GenreChips extends StatelessWidget {
  const GenreChips(this.tags, {super.key});
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final t in tags)
          DecoratedBox(
            decoration: ShapeDecoration(
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                side: BorderSide(color: c.outlineVariant),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                t,
                style: context.text.labelMedium?.copyWith(
                  color: c.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// [GenreChips] for [entryId]'s series, under a "Genres" label; empty until
/// there is something to show.
class SeriesTags extends ConsumerWidget {
  const SeriesTags({super.key, required this.entryId});
  final String entryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = ref.watch(seriesTagsProvider(entryId)).value ?? const [];
    if (tags.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [const SectionLabel('Genres'), GenreChips(tags)],
    );
  }
}

class TagChip extends StatelessWidget {
  const TagChip(this.label, {super.key, this.icon});
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: 3),
      decoration: ShapeDecoration(
        color: c.surfaceContainerHigh,
        shape: AppMotion.squircle(AppRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: c.onSurfaceVariant),
            const SizedBox(width: AppSpace.xs),
          ],
          Text(
            label,
            style: context.text.labelSmall?.copyWith(
              color: c.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Thin rounded progress bar. When [value] is null (unknown total) it
/// shows nothing.
class ThinProgress extends StatelessWidget {
  const ThinProgress({super.key, required this.value, this.color});
  final double? value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final v = value;
    if (v == null) return const SizedBox.shrink();
    final c = context.colors;
    return SquircleClip(
      radius: 2.5,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: v),
        duration: AppMotion.dur(context, const Duration(milliseconds: 400)),
        curve: AppMotion.ease,
        builder:
            (_, val, _) => LinearProgressIndicator(
              value: val,
              minHeight: 5,
              backgroundColor: c.surfaceContainerHigh,
              color: color ?? c.primary,
            ),
      ),
    );
  }
}

/// Friendly empty / error state with an optional primary and secondary action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.secondaryAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final Widget? secondaryAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.xl,
          vertical: AppSpace.xxl,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: ShapeDecoration(
                  color: c.primary.withValues(alpha: 0.10),
                  shape: AppMotion.squircle(
                    AppRadius.xl,
                    side: BorderSide(color: c.outlineVariant),
                  ),
                ),
                child: Icon(icon, size: 30, color: c.primary),
              ),
              const SizedBox(height: AppSpace.lg),
              Text(
                title,
                style: context.text.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpace.sm),
              Text(
                message,
                style: context.text.bodyMedium?.copyWith(
                  color: c.onSurfaceVariant,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              if (action != null || secondaryAction != null) ...[
                const SizedBox(height: AppSpace.xl),
                if (action != null) action!,
                if (action != null && secondaryAction != null)
                  const SizedBox(height: AppSpace.sm),
                if (secondaryAction != null) secondaryAction!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared compact inline error card with a retry button and optional secondary action.
class PanelInlineError extends StatelessWidget {
  const PanelInlineError({
    super.key,
    required this.message,
    required this.onRetry,
    this.title,
    this.retryLabel = 'Try again',
    this.secondaryAction,
  });

  final String? title;
  final String message;
  final VoidCallback onRetry;
  final String retryLabel;
  final Widget? secondaryAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: ShapeDecoration(
        color: c.surfaceContainerLow,
        shape: AppMotion.squircle(
          AppRadius.lg,
          side: BorderSide(color: c.outlineVariant),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 20, color: c.error),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  title ?? 'Something went wrong',
                  style: context.text.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            message,
            style: context.text.bodySmall?.copyWith(color: c.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              FilledButton.tonal(
                onPressed: onRetry,
                child: Text(retryLabel),
              ),
              if (secondaryAction != null) secondaryAction!,
            ],
          ),
        ],
      ),
    );
  }
}

/// Section header used across Stats, Settings, and sheets.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpace.xs,
      AppSpace.lg + AppSpace.xs,
      AppSpace.xs,
      AppSpace.sm,
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: context.text.titleSmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    ),
  );
}

/// Consistent top SliverAppBar across main tabs; scales height cleanly up to 200% font size.
class PanelSliverAppBar extends StatelessWidget {
  const PanelSliverAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.bottom,
    this.floating = true,
    this.snap = true,
  });

  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool floating;
  final bool snap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    final baseHeight = subtitle == null ? 64.0 : 78.0;
    return SliverAppBar(
      floating: floating,
      snap: snap,
      toolbarHeight: math.max(baseHeight, baseHeight * (0.65 + 0.35 * scale)),
      titleSpacing: AppSpace.lg,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (subtitle != null) ...[
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelLarge?.copyWith(
                color: c.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
          ],
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.headlineSmall,
          ),
        ],
      ),
      actions: actions,
      bottom: bottom,
    );
  }
}

/// Standard modal sheet header with consistent padding and hierarchy.
class PanelSheetHeader extends StatelessWidget {
  const PanelSheetHeader({
    super.key,
    required this.title,
    this.leading,
    this.trailing,
  });

  final String title;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: AppSpace.sm),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleLarge,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpace.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

void showSnack(
  BuildContext context,
  String message, {
  SnackBarAction? action,
  bool error = false,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: error ? TextStyle(color: context.colors.onErrorContainer) : null,
      ),
      action: action,
      backgroundColor: error ? context.colors.errorContainer : null,
      duration: Duration(seconds: action != null ? 5 : 3),
    ),
  );
}

DateTime _lastOfflineToast = DateTime.fromMillisecondsSinceEpoch(0);

/// A short "you're offline" toast at the bottom: goes away by itself after
/// a few seconds (or with its close button). Shown at most every 2 minutes
/// unless [force] (you just tried something that needs a connection).
void showOfflineToast(BuildContext context, {bool force = false}) {
  final now = DateTime.now();
  if (!force &&
      now.difference(_lastOfflineToast) < const Duration(minutes: 2)) {
    return;
  }
  _lastOfflineToast = now;
  final c = context.colors;
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  // No action button: snack bars with one may stay until tapped.
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      showCloseIcon: true,
      duration: const Duration(seconds: 4),
      content: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 18, color: c.onInverseSurface),
          const SizedBox(width: 10),
          const Expanded(
            child: Text("You're offline — showing cached content"),
          ),
        ],
      ),
    ),
  );
}

/// One pulse for a whole skeleton: every [SkeletonBox] below a
/// [SkeletonGroup] reads the same controller, so a 30-box grid costs one
/// ticker, not 30 (and they pulse in sync). Respects reduced motion.
class SkeletonGroup extends StatefulWidget {
  const SkeletonGroup({super.key, required this.child});
  final Widget child;

  @override
  State<SkeletonGroup> createState() => _SkeletonGroupState();
}

class _SkeletonGroupState extends State<SkeletonGroup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
      _c.value = 0.5;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SkeletonPulse(animation: _c, child: widget.child);
}

class _SkeletonPulse extends InheritedWidget {
  const _SkeletonPulse({required this.animation, required super.child});
  final Animation<double> animation;

  // The controller never changes, so dependents never need a rebuild.
  @override
  bool updateShouldNotify(_SkeletonPulse old) => false;
}

/// Subtle pulsing skeleton placeholder for loading states. Inside a
/// [SkeletonGroup] it shares that group's pulse; alone it makes its own.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 16, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final pulse = context.getInheritedWidgetOfExactType<_SkeletonPulse>();
    if (pulse == null) return SkeletonGroup(child: this);
    final c = context.colors;
    return AnimatedBuilder(
      animation: pulse.animation,
      builder:
          (_, _) => SizedBox(
            width: width,
            height: height,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: Color.lerp(
                  c.surfaceContainerLow,
                  c.surfaceContainerHigh,
                  pulse.animation.value,
                ),
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
            ),
          ),
    );
  }
}

/// Vertical skeleton rows for chapter lists / search results.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 6, this.hasCover = false});
  final int count;
  final bool hasCover;

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.sm,
          AppSpace.lg,
          AppSpace.lg,
        ),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder:
            (_, i) => Row(
              children: [
                if (hasCover) ...[
                  const SkeletonBox(
                    width: 52,
                    height: 74,
                    radius: AppRadius.sm,
                  ),
                  const SizedBox(width: AppSpace.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(
                        width: i.isEven ? 180 : 140,
                        height: 14,
                        radius: 6,
                      ),
                      const SizedBox(height: AppSpace.sm),
                      SkeletonBox(
                        width: i.isEven ? 110 : 90,
                        height: 11,
                        radius: 6,
                      ),
                    ],
                  ),
                ),
              ],
            ),
      ),
    );
  }
}

/// Grid skeleton for Discover / Library cover grids.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, this.count = 9});
  final int count;

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.sm,
          AppSpace.lg,
          AppSpace.lg,
        ),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 150,
          childAspectRatio: kCoverAspect,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
        ),
        itemCount: count,
        itemBuilder:
            (_, _) => const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: SkeletonBox(radius: AppRadius.md)),
                SizedBox(height: 6),
                SkeletonBox(height: 12, radius: 6),
              ],
            ),
      ),
    );
  }
}

/// Bar chart skeleton for Stats loading state.
class SkeletonChart extends StatelessWidget {
  const SkeletonChart({super.key, this.height = 180});
  final double height;

  @override
  Widget build(BuildContext context) {
    const heights = [0.35, 0.6, 0.45, 0.85, 0.5, 0.7, 0.4, 0.9, 0.55, 0.65];
    return SkeletonGroup(
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                SkeletonBox(width: 56, height: 22, radius: 6),
                SizedBox(width: AppSpace.xl),
                SkeletonBox(width: 56, height: 22, radius: 6),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final f in heights) ...[
                    Expanded(
                      child: SkeletonBox(height: (height - 56) * f, radius: 6),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every cover in every grid and sheet is 2:3 (width : height).
const kCoverAspect = 2 / 3;

/// Copies [title] to the clipboard and says so (long-press on a title).
Future<void> copyTitle(BuildContext context, String title) async {
  await Clipboard.setData(ClipboardData(text: title));
  if (context.mounted) showSnack(context, 'Copied “$title”');
}

/// Sliver grid whose covers are always [kCoverAspect], whatever the screen
/// width: columns follow [maxExtent], and each cell is cover height plus
/// [textHeight] (room for a title under the cover; 0 = text drawn on it).
class CoverGrid extends StatelessWidget {
  const CoverGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.maxExtent = 150,
    this.textHeight = 0,
    this.mainSpacing = 12,
    this.crossSpacing = 12,
  });

  final int itemCount;
  final NullableIndexedWidgetBuilder itemBuilder;
  final double maxExtent;
  final double textHeight;
  final double mainSpacing;
  final double crossSpacing;

  @override
  Widget build(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).scale(textHeight);
    final maxColumns = switch (windowClassOf(context)) {
      WindowClass.compact => 3,
      WindowClass.medium => 4,
      WindowClass.expanded => 6,
    };
    return SliverLayoutBuilder(
      builder: (context, c) {
        final byPreferredExtent =
            (c.crossAxisExtent / (maxExtent + crossSpacing)).ceil();
        final byMinimumWidth =
            ((c.crossAxisExtent + crossSpacing) / (110 + crossSpacing)).floor();
        final cols = math.max(
          1,
          math.min(maxColumns, math.min(byPreferredExtent, byMinimumWidth)),
        );
        final width = (c.crossAxisExtent - crossSpacing * (cols - 1)) / cols;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: mainSpacing,
            crossAxisSpacing: crossSpacing,
            mainAxisExtent: width / kCoverAspect + text,
          ),
          itemCount: itemCount,
          itemBuilder: itemBuilder,
        );
      },
    );
  }
}

/// Grid card shell: squircle-clipped cover with a bottom scrim; [children]
/// (badges, title, progress) are stacked on top. Shared by the library and
/// Incognito grids.
class CoverCardFrame extends StatelessWidget {
  const CoverCardFrame({
    super.key,
    required this.entry,
    required this.children,
  });
  final Entry entry;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: AspectRatio(
        aspectRatio: kCoverAspect,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CoverImage(
              url: entry.coverUrl,
              title: entry.title,
              entryId: entry.id,
              radius: 0,
            ),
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
            ...children,
            IgnorePointer(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A floating bar: the plain translucent [color], or, when [blur] is on and
/// the user hasn't asked for high contrast, a frosted backdrop blur.
class FrostedBar extends StatelessWidget {
  const FrostedBar({
    super.key,
    required this.blur,
    required this.color,
    required this.child,
  });
  final bool blur;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final frosted = blur && !MediaQuery.highContrastOf(context);
    final bar = Material(
      color: frosted ? color.withValues(alpha: color.a * 0.72) : color,
      child: child,
    );
    if (!frosted) return bar;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: bar,
      ),
    );
  }
}

/// Shared sheet helper with spring animation and safe-area support.
Future<T?> showPanelSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool showDragHandle = true,
  Color? backgroundColor,
}) {
  return showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: AppMotion.sheet(context),
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.4),
    builder: (context) => ClipRSuperellipse(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      child: FrostedBar(
        blur: true,
        color: (backgroundColor ?? context.colors.surface).withValues(alpha: 0.92),
        child: SafeArea(
          child: Builder(builder: builder),
        ),
      ),
    ),
  );
}

/// iOS 17/18 Large Title Bar Sliver
class PanelLargeTitleBar extends StatelessWidget {
  const PanelLargeTitleBar({
    super.key,
    required this.title,
    this.largeTitle,
    this.leading,
    this.trailing,
    this.actions,
  });

  final String title;
  final String? largeTitle;
  final Widget? leading;
  final Widget? trailing;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final allActions = [
      if (trailing != null) trailing!,
      ...?actions,
    ];
    return CupertinoSliverNavigationBar(
      largeTitle: Text(largeTitle ?? title),
      middle: Text(title),
      leading: leading,
      trailing: allActions.isEmpty ? null : Row(mainAxisSize: MainAxisSize.min, children: allActions),
      backgroundColor: c.surface.withValues(alpha: 0.82),
      border: Border(
        bottom: BorderSide(
          color: c.outlineVariant,
          width: 0.5,
        ),
      ),
    );
  }
}

/// Grouped Table Section (iOS Settings style)
class PanelSection extends StatelessWidget {
  const PanelSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
  });

  final List<Widget> children;
  final String? header;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(
                header!.toUpperCase(),
                style: context.text.labelSmall?.copyWith(
                  color: c.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
          DecoratedBox(
            decoration: ShapeDecoration(
              color: c.surfaceContainerLow,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              itemCount: children.length,
              separatorBuilder: (_, _) => Divider(
                height: 0.5,
                thickness: 0.5,
                indent: 16,
                color: c.outlineVariant,
              ),
              itemBuilder: (_, i) => children[i],
            ),
          ),
          if (footer != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                footer!,
                style: context.text.bodySmall?.copyWith(
                  color: c.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Grouped Table Row (iOS Settings row style)
class PanelRow extends StatelessWidget {
  const PanelRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TactilePress(
      pressedScale: 0.98,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        style: context.text.bodyMedium?.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w400,
                          color: c.onSurface,
                        ),
                      ),
                      if (subtitleWidget != null) ...[
                        const SizedBox(height: 2),
                        DefaultTextStyle(
                          style: context.text.bodySmall?.copyWith(
                                color: c.onSurfaceVariant,
                                fontSize: 13,
                              ) ??
                              const TextStyle(),
                          child: subtitleWidget!,
                        ),
                      ] else if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: context.text.bodySmall?.copyWith(
                            color: c.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing!,
                ] else if (onTap != null) ...[
                  const SizedBox(width: 8),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 16,
                    color: c.outline,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Adaptive Switch
class PanelSwitch extends StatelessWidget {
  const PanelSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return CupertinoSwitch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: context.colors.primary,
    );
  }
}

