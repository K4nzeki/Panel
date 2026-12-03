import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screens/home_shell.dart';
import 'state/providers.dart';
import 'theme.dart';
import 'utils/motion.dart';

/// Every list in the app glides on after a flick and stretches like a
/// rubber band past its ends ([PanelScrollPhysics]); with reduced motion
/// on, it stops at the ends instead.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => PanelScrollPhysics(
        parent: const AlwaysScrollableScrollPhysics(),
        reducedMotion: AppMotion.reduceMotion(context),
      );
}

/// Opens straight into the library: no account or password. Everything is
/// saved on this phone.
class MyReadListApp extends ConsumerWidget {
  const MyReadListApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduce = AppMotion.reduceMotion(context);
    return MaterialApp(
      title: 'Panel',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AppScrollBehavior(),
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      themeAnimationDuration:
          reduce ? const Duration(milliseconds: 120) : AppMotion.base,
      themeAnimationCurve: AppMotion.ease,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.overlayStyle(Theme.of(context).brightness),
        child: child ?? const SizedBox.shrink(),
      ),
      home: const HomeShell(),
    );
  }
}
