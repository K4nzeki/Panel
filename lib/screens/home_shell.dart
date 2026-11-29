import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'discover_screen.dart';
import 'incognito_screen.dart';
import 'list_screen.dart';
import 'profile_screen.dart';
import 'legal_screen.dart';
import 'stats_screen.dart';
import 'updates_screen.dart';
import '../models/entry.dart';
import '../services/background.dart';
import '../services/inbox.dart';
import '../state/inbox.dart';
import '../state/privacy.dart' show showIncognitoTabProvider;
import '../state/providers.dart';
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
  static const _incognitoTab = 3;
  static const _statsTab = 4;

  int _index = _libraryTab;
  final _openedAt = DateTime.now();

  /// Tabs built so far. A tab is built the first time it's opened (then
  /// kept), so launch only builds the library instead of all five screens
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
      // Quietly look for a new GitHub release (at most every 12 hours).
      if (mounted) checkForUpdates(context, ref);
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

  static const _pages = <Widget>[
    ListScreen(tab: ListTab.library),
    ListScreen(tab: ListTab.toRead),
    DiscoverScreen(),
    IncognitoScreen(),
    StatsScreen(),
    ProfileScreen(),
  ];

  void _select(int i) {
    if (i == _statsTab && _index != _statsTab) {
      // Re-pull chart data whenever Stats is opened.
      ref.invalidate(chaptersPerDayProvider);
      ref.invalidate(completionsPerMonthProvider);
      ref.invalidate(readingDurationProvider);
    }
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

    // Settings → Privacy can hide the Incognito tab; its page index stays
    // the same, only the bar entry goes.
    final showIncognito = ref.watch(showIncognitoTabProvider);
    if (!showIncognito && _index == _incognitoTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _index == _incognitoTab) _select(_libraryTab);
      });
    }
    final destinations = <NavigationDestination>[
          const NavigationDestination(
            icon: Icon(Icons.collections_bookmark_outlined),
            selectedIcon: Icon(Icons.collections_bookmark_rounded),
            label: 'Library',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: toReadCount > 0,
              label: Text('$toReadCount'),
              child: const Icon(Icons.bookmark_border_rounded),
            ),
            selectedIcon: Badge(
              isLabelVisible: toReadCount > 0,
              label: Text('$toReadCount'),
              child: const Icon(Icons.bookmark_rounded),
            ),
            label: 'To Read',
          ),
          const NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore_rounded),
            label: 'Discover',
          ),
          const NavigationDestination(
            icon: Icon(Icons.visibility_off_outlined),
            selectedIcon: Icon(Icons.visibility_off_rounded),
            label: 'Incognito',
          ),
          const NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded),
            label: 'Stats',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
    ];
    // Bar position -> page index (skipping a hidden Incognito).
    final pageOf = [
      for (var i = 0; i < destinations.length; i++)
        if (showIncognito || i != _incognitoTab) i,
    ];
    final selected = pageOf.indexOf(_index);
    return Scaffold(
      body: IndexedStack(index: _index, children: [
        for (var i = 0; i < _pages.length; i++)
          _built.contains(i) &&
                  (showIncognito || i != _incognitoTab)
              ? _pages[i]
              : const SizedBox.shrink(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected < 0 ? 0 : selected,
        onDestinationSelected: (pos) => _select(pageOf[pos]),
        destinations: [
          for (final i in pageOf) destinations[i],
        ],
      ),
    );
  }
}
