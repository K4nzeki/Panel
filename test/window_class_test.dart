import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/utils/window_class.dart';
import 'package:panel/widgets/common.dart';

void main() {
  group('windowClassOf', () {
    for (final entry
        in {
          599.0: WindowClass.compact,
          600.0: WindowClass.medium,
          839.0: WindowClass.medium,
          840.0: WindowClass.expanded,
        }.entries) {
      testWidgets('${entry.key}dp is ${entry.value.name}', (tester) async {
        late WindowClass result;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(size: Size(entry.key, 800)),
            child: Builder(
              builder: (context) {
                result = windowClassOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(result, entry.value);
      });
    }
  });

  group('CoverGrid columns', () {
    for (final entry in {360.0: 3, 600.0: 4, 840.0: 6}.entries) {
      testWidgets('${entry.key}dp uses ${entry.value} columns', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(entry.key, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  CoverGrid(
                    itemCount: 6,
                    itemBuilder: (_, index) => SizedBox(key: ValueKey(index)),
                  ),
                ],
              ),
            ),
          ),
        );

        final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
        final delegate =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(delegate.crossAxisCount, entry.value);
      });
    }
  });
}
