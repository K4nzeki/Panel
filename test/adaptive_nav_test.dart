import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/screens/home_shell.dart';
import 'package:panel/screens/legal_screen.dart';
import 'package:panel/screens/profile_screen.dart';
import 'package:panel/state/downloads.dart';
import 'package:panel/state/providers.dart';
import 'package:panel/theme.dart';
import 'package:panel/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEntries extends EntriesNotifier {
  @override
  Future<List<Entry>> build() async => [
        _entry('reading', EntryStatus.reading),
        _entry('to-read-1', EntryStatus.toRead),
        _entry('to-read-2', EntryStatus.toRead),
      ];
}

class _FakeDownloads extends DownloadsNotifier {
  @override
  DownloadsState build() => DownloadsState(scanned: true);
}

Entry _entry(String id, EntryStatus status) => Entry(
      id: id,
      title: 'Series $id',
      type: EntryType.manhwa,
      status: status,
      chapter: 0,
    );

void main() {
  for (final layout in [
    (size: const Size(360, 800), usesRail: false),
    (size: const Size(900, 600), usesRail: true),
  ]) {
    testWidgets(
      '${layout.size.width}x${layout.size.height} navigation works',
      (tester) async {
        final previousPlatform = debugDefaultTargetPlatformOverride;
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = previousPlatform);

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = layout.size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({
          'legal_terms_ack_v': legalTermsVersion,
        });
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              entriesProvider.overrideWith(_FakeEntries.new),
              downloadsProvider.overrideWith(_FakeDownloads.new),
              downloadsSizeProvider.overrideWith((ref) async => 0),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              home: const HomeShell(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(NavigationRail),
          layout.usesRail ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(FrostedBar),
          layout.usesRail ? findsNothing : findsOneWidget,
        );
        expect(find.text('2'), findsWidgets);

        await tester.tap(find.text('Settings').first);
        await tester.pumpAndSettle();
        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
