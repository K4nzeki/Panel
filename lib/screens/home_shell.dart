import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'discover_screen.dart';
import 'list_screen.dart';
import 'profile_screen.dart';
import 'legal_screen.dart';
import 'stats_screen.dart';
import 'updates_screen.dart';
import '../models/entry.dart';
import '../services/background.dart';
import '../services/inbox.dart';
import '../services/updater.dart';
import '../state/inbox.dart';
import '../state/providers.dart';
import '../theme.dart';
import '../utils/motion.dart';
import '../utils/window_class.dart';
import '../widgets/common.dart';
import '../widgets/update_dialog.dart';
import '../widgets/updates_button.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  // Tab positions in the bottom bar. Updates isn't a tab any more: it's the
  // bell at the top of the main screens (see UpdatesButton).
  static const _libraryTab = 0;
  static const _statsTab = 3;

  int _index = _libraryTab;
  final _openedAt = DateTime.now();

  /// Tabs built so far. A tab is built the first time it's opened (then
  /// kept), so launch only builds the library instead of all the screens
  /// and their data loads (Discover's network lists, Stats' charts).
  final _built = <int>{_libraryTab};

  @override
  void initState() {
    super.initState();
    Notifications.tapped.addListener(_onNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // Opened by tapping a notification while the app was closed?
      final launch = await Notifications.launchPayload();
      if (launch != null) {
        _openFromNotification(launch);
      } else {
        _onNotificationTap();
      }
      // First run: what Panel is and isn't responsible for.
      if (mounted) await showLegalNoticeOnce(context, ref);
      if (mounted && Updater.supported) {
        checkForUpdates(context, ref);
      }
    });
  }

  @override
  void dispose() {
    Notifications.tapped.removeListener(_onNotificationTap);
    super.dispose();
  }

  void _onNotificationTap() {
    final payload = Notifications.tapped.value;
    if (payload == null) return;
    Notifications.tapped.value = null;
    _openFromNotification(payload);
  }

  /// The summary notification opens Updates; a single series' opens that
  /// series (on the Library tab).
  void _openFromNotification(String payload) {
    if (!mounted) return;
    // Close any sheet or page on top first.
    Navigator.of(context).popUntil((r) => r.isFirst);
    ref.read(inboxProvider.notifier).reload();
    if (payload == Notifications.updatesPayload) {
      openUpdates(context, ref);
    } else {
      _select(_libraryTab);
      openSeries(context, ref, payload);
    }
  }

  late final _pages = <Widget>[
    ListScreen(tab: ListTab.library, onOpenDiscover: () => _select(2)),
    ListScreen(tab: ListTab.toRead, onOpenDiscover: () => _select(2)),
    const DiscoverScreen(),
    const StatsScreen(),
    const ProfileScreen(),
  ];

  void _select(int i) {
    if (i == _statsTab && _index != _statsTab) {
      // Re-pull chart data whenever Stats is opened.
      ref.invalidate(chaptersPerDayProvider);
      ref.invalidate(readingDurationProvider);
    }
    if (i != _index) HapticFeedback.selectionClick();
    setState(() {
      _index = i;
      _built.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    final toReadCount = ref.watch(
        statusCountsProvider.select((m) => m[EntryStatus.toRead] ?? 0));
    // New chapters found while you're in the app: say so here too.
    ref.listen<List<ChapterAlert>>(inboxProvider, (before, now) {
      String key(ChapterAlert a) => '${a.entryId}@${a.at.millisecondsSinceEpoch}';
      final old = {for (final a in before ?? const <ChapterAlert>[]) key(a)};
      final added = now
          .where((a) =>
              !a.read && a.at.isAfter(_openedAt) && !old.contains(key(a)))
          .length;
      if (added <= 0) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(added == 1
            ? 'A series you read has a new chapter'
            : '$added series you read have new chapters'),
        action: SnackBarAction(
            label: 'View', onPressed: () => openUpdates(context, ref)),
      ));
    });

    // The connection dropped: a short toast instead of a banner.
    ref.listen<bool>(onlineProvider, (was, now) {
      if (was == true && !now) showOfflineToast(context);
    });

    final items = [
      (label: 'Library', icon: CupertinoIcons.collections, activeIcon: CupertinoIcons.collections_solid, badge: 0),
      (label: 'To Read', icon: CupertinoIcons.bookmark, activeIcon: CupertinoIcons.bookmark_fill, badge: toReadCount),
      (label: 'Discover', icon: CupertinoIcons.compass, activeIcon: CupertinoIcons.compass_fill, badge: 0),
      (label: 'Stats', icon: CupertinoIcons.chart_bar, activeIcon: CupertinoIcons.chart_bar_fill, badge: 0),
      (label: 'Settings', icon: CupertinoIcons.settings, activeIcon: CupertinoIcons.settings_solid, badge: 0),
    ];
    final size = MediaQuery.sizeOf(context);
    final useRail = windowClassOf(context) != WindowClass.compact ||
        size.width > size.height;

    Widget tabIcon(int i, {required bool selected}) => Badge(
          isLabelVisible: items[i].badge > 0,
          backgroundColor: const Color(0xFFFF3B30),
          label: Text(
            '${items[i].badge}',
            style: const TextStyle().tabular,
          ),
          child: Icon(
            selected ? items[i].activeIcon : items[i].icon,
            size: 25,
          ),
        );

    return Scaffold(
      extendBody: !useRail,
      body: Row(
        children: [
          if (useRail)
            SafeArea(
              child: NavigationRail(
                backgroundColor: context.colors.surfaceContainerLow,
                selectedIndex: _index,
                onDestinationSelected: _select,
                labelType: NavigationRailLabelType.all,
                indicatorColor: context.colors.primary.withValues(alpha: 0.14),
                indicatorShape: AppMotion.squircle(AppRadius.md),
                destinations: [
                  for (var i = 0; i < items.length; i++)
                    NavigationRailDestination(
                      icon: tabIcon(i, selected: false),
                      selectedIcon: tabIcon(i, selected: true),
                      label: Text(items[i].label),
                    ),
                ],
              ),
            ),
          Expanded(
            child: IndexedStack(index: _index, children: [
              for (var i = 0; i < _pages.length; i++)
                // Hidden tabs stay alive but stop ticking (skeletons, spinners).
                TickerMode(
                  enabled: i == _index,
                  child: _built.contains(i) ? _pages[i] : const SizedBox.shrink(),
                ),
            ]),
          ),
        ],
      ),
      bottomNavigationBar: useRail ? null : FrostedBar(
        blur: true,
        color: context.colors.surfaceContainerLow,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: context.colors.outlineVariant.withValues(alpha: 0.5),
                width: 0.5,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.xs,
                  vertical: AppSpace.xs,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: TactilePress(
                          pressedScale: 0.94,
                          child: InkResponse(
                            onTap: () => _select(i),
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Semantics(
                                button: true,
                                selected: _index == i,
                                label: items[i].label,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppSpace.xs,
                                    horizontal: 2,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Badge(
                                        isLabelVisible: items[i].badge > 0,
                                        label: Text(
                                          '${items[i].badge}',
                                          style: const TextStyle().tabular,
                                        ),
                                        child: Icon(
                                          _index == i
                                              ? items[i].activeIcon
                                              : items[i].icon,
                                          size: 22,
                                          color: _index == i
                                              ? context.colors.primary
                                              : context.colors.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        items[i].label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: context.text.labelSmall?.copyWith(
                                          fontWeight: _index == i
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: _index == i
                                              ? context.colors.primary
                                              : context.colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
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
