import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/state/providers.dart';
import 'package:panel/widgets/add_title_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A library in memory: no storage, no network.
class _Library extends EntriesNotifier {
  @override
  Future<List<Entry>> build() async => const [];

  @override
  Future<Entry> add({
    required String title,
    required EntryType type,
    required EntryStatus status,
    int chapter = 0,
    String? coverUrl,
    String? author,
    int? totalChapters,
    String? readOnUrl,
  }) async {
    final e = Entry(id: 'n${state.value!.length}', title: title, type: type, status: status);
    state = AsyncData([e, ...state.value!]);
    return e;
  }
}

void main() {
  testWidgets('Quick Add copies an Incognito title into the list and says so',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        const incognito = Entry(
          id: 'incognito:src:k',
          title: 'Solo Leveling',
          type: EntryType.manhwa,
          status: EntryStatus.reading,
        );
        late WidgetRef ref0;
        late bool? first, second;
        await tester.pumpWidget(ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            entriesProvider.overrideWith(_Library.new),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(builder: (context, ref, _) {
                ref0 = ref;
                return TextButton(
                  onPressed: () async {
                    first = await quickAddEntry(context, ref, incognito);
                    if (context.mounted) {
                      second = await quickAddEntry(context, ref, incognito);
                    }
                  },
                  child: const Text('go'),
                );
              }),
            ),
          ),
        ));
        await ref0.read(entriesProvider.future);

        expect(ref0.read(libraryKeysProvider), isNot(contains('sololeveling')));
        await tester.tap(find.text('go'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final list = ref0.read(entriesProvider).value!;
        expect(first, isTrue);
        expect(list.single.title, 'Solo Leveling');
        expect(list.single.status, EntryStatus.reading);
        expect(ref0.read(libraryKeysProvider), contains('sololeveling'));
        // The second tap finds it in the list already: nothing doubled.
        expect(second, isFalse);
        expect(list, hasLength(1));
        // The second call's snackbar replaced the first one.
        expect(find.textContaining('already in your list'), findsOneWidget);
      });
}