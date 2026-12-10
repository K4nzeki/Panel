import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/services/mangadex.dart';
import 'package:panel/services/sources/mangadex_source.dart';
import 'package:panel/services/sources/reader_source.dart';
import 'package:panel/state/providers.dart';
import 'package:panel/state/reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeEntries extends EntriesNotifier {
  FakeEntries([List<Entry> initial = const []]) : _items = [...initial];
  List<Entry> _items;

  @override
  Future<List<Entry>> build() async => _items;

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
    final entry = await super.add(
      title: title,
      type: type,
      status: status,
      chapter: chapter,
      coverUrl: coverUrl,
      author: author,
      totalChapters: totalChapters,
      readOnUrl: readOnUrl,
    );
    _items = [entry, ..._items];
    state = AsyncData(_items);
    return entry;
  }

  @override
  Future<void> linkSource(Entry e, SourceManga m, {bool keepCover = false}) async {
    _items = [
      for (final x in _items)
        if (x.id == e.id) x.copyWith(sourceId: Nullable(m.sourceId)) else x,
    ];
    state = AsyncData(_items);
  }

  @override
  Future<void> fillCoverFromSource(String entryId, {String? known}) async {}
}

class FakeSourceSeries extends SourceSeries {
  const FakeSourceSeries({required super.key, required super.title, super.coverUrl});
}

class FakeReaderSource extends ReaderSource {
  FakeReaderSource(this._id, this._name, this._series);
  final String _id;
  final String _name;
  final List<SourceSeries> _series;

  @override
  String get id => _id;
  @override
  String get name => _name;
  @override
  String get lang => 'en';

  @override
  Map<String, String> get imageHeaders => const {};

  @override
  Future<List<SourceSeries>> search(String query) async => _series;

  @override
  Future<List<ChapterInfo>> chapters(String seriesKey) async => const [];

  @override
  Future<List<String>> pages(ChapterInfo chapter) async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('adding a series connects it to matching installed extension or source fallback', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final mangadex = MangaDexSource(MangaDexService());
    final fakeSource = FakeReaderSource('apk:com.ext.manga:1', 'Fake Extension', const [
      FakeSourceSeries(key: 'series-123', title: 'Solo Leveling', coverUrl: 'https://cover.jpg'),
    ]);

    final fakeEntries = FakeEntries();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        entriesProvider.overrideWith(() => fakeEntries),
        readerSourcesProvider.overrideWithValue(
          ReaderSourceRegistry(
            mangadex: mangadex,
            installed: [fakeSource],
            available: const [],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(entriesProvider.notifier);
    final entry = await notifier.add(
      title: 'Solo Leveling',
      type: EntryType.manhwa,
      status: EntryStatus.reading,
    );

    expect(entry.id, isNotEmpty);

    await notifier.connectSource(entry);

    final link = container.read(readingLinksProvider)[entry.id];
    expect(link, isNotNull);
    expect(link!.sourceId, 'apk:com.ext.manga:1');
    expect(link.seriesKey, 'series-123');

    final list = container.read(entriesProvider).value ?? const [];
    expect(list.any((e) => e.id == entry.id), isTrue);
    final updatedEntry = list.firstWhere((e) => e.id == entry.id);
    expect(updatedEntry.sourceId, 'apk:com.ext.manga:1');
  });

  test('explicit source parameter connects directly to specified extension', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final mangadex = MangaDexSource(MangaDexService());
    final sourceA = FakeReaderSource('apk:ext.a:1', 'Source A', const [
      FakeSourceSeries(key: 'key-a', title: 'Tower of God'),
    ]);

    final fakeEntries = FakeEntries();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        entriesProvider.overrideWith(() => fakeEntries),
        readerSourcesProvider.overrideWithValue(
          ReaderSourceRegistry(
            mangadex: mangadex,
            installed: [sourceA],
            available: const [],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(entriesProvider.notifier);
    final entry = await notifier.add(
      title: 'Tower of God',
      type: EntryType.manhwa,
      status: EntryStatus.toRead,
    );

    await notifier.connectSource(
      entry,
      source: sourceA,
      series: const SourceSeries(key: 'key-a', title: 'Tower of God'),
    );

    final link = container.read(readingLinksProvider)[entry.id];
    expect(link, isNotNull);
    expect(link!.sourceId, 'apk:ext.a:1');
    expect(link.seriesKey, 'key-a');
  });
}
