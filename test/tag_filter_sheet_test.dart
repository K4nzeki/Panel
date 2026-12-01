import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/services/sources/reader_source.dart' show BrowseSort;
import 'package:panel/theme.dart';
import 'package:panel/utils/metadata_filter.dart';
import 'package:panel/widgets/metadata_filter_sheet.dart';

/// The filter sheet is the one sheet Normal Discover and Incognito both open,
/// so one test covers both.
void main() {
  Future<void> open(WidgetTester t, {Future<List<String>>? tags}) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () => showMetadataFilterSheet(ctx,
              filter: const MetadataFilter(), sort: BrowseSort.latest, tags: tags),
          child: const Text('open'),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets('typing a tag suggests A–Z matches; tapping completes it',
      (t) async {
    await open(t, tags: Future.value(['Zombies', 'Action Comedy']));
    await t.enterText(find.widgetWithText(TextField, 'Genres & tags'), 'act');
    await t.pump(const Duration(milliseconds: 200));
    final chips = t.widgetList<ActionChip>(find.byType(ActionChip)).toList();
    final names = [for (final c in chips) (c.label as Text).data];
    expect(names, ['Action', 'Action Comedy']);

    await t.tap(find.widgetWithText(ActionChip, 'Action Comedy'));
    await t.pump();
    expect(find.widgetWithText(TextField, 'Action Comedy, '), findsOneWidget);
    expect(find.byType(ActionChip), findsNothing);
  });

  testWidgets('a bad number shows its error live', (t) async {
    await open(t);
    await t.drag(find.byType(ListView), const Offset(0, -400));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Pages'), 'abc');
    await t.pump();
    expect(find.text('Use a number, or > < >= <= = with one'), findsOneWidget);
  });
}
