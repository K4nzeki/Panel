import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/services/local_store.dart';
import 'package:panel/services/mangadex.dart';
import 'package:panel/services/update_checker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });
  group('MangaDex latest chapter', () {
    test('takes the highest chapter across volumes, rounded down', () {
      final json = {
        'result': 'ok',
        'volumes': {
          '1': {
            'chapters': {'1': {}, '2': {}, '10': {}}
          },
          'none': {
            'chapters': {'120.5': {}, '119': {}, 'extra': {}}
          },
        },
      };
      expect(MangaDexService.parseLatest(json), 120);
    });

    test('no chapters comes back as an empty list', () {
      expect(MangaDexService.parseLatest({'volumes': []}), isNull);
    });
  });

  group('title matching', () {
    final m = MangaDexService.parseManga({
      'id': 'abc',
      'attributes': {
        'title': {'en': 'Solo Leveling'},
        'altTitles': [
          {'ko': '나 혼자만 레벨업'},
          {'en': 'Only I Level Up'},
        ],
        'status': 'completed',
      },
      'relationships': [
        {
          'type': 'cover_art',
          'attributes': {'fileName': 'cover.png'}
        }
      ],
    });

    test('ignores case and punctuation, checks alt titles', () {
      expect(m.matchesTitle('solo leveling!'), isTrue);
      expect(m.matchesTitle('Only I Level Up'), isTrue);
      expect(m.matchesTitle('Solo Leveling: Ragnarok'), isFalse);
    });

    test('builds the cover url and source id', () {
      expect(m.coverUrl,
          'https://uploads.mangadex.org/covers/abc/cover.png.512.jpg');
      expect(m.sourceId, 'mangadex:abc');
      expect(MangaDexService.idFrom(m.sourceId), 'abc');
      expect(MangaDexService.idFrom(noSourceFound), isNull);
    });
  });

  group('New badge', () {
    Entry e({int chapter = 10, int? latest, EntryStatus? status}) => Entry(
          id: '1',
          title: 'X',
          type: EntryType.manhwa,
          status: status ?? EntryStatus.reading,
          chapter: chapter,
          latestChapter: latest,
          sourceId: 'mangadex:abc',
        );

    test('shows when the source is ahead of you', () {
      expect(e(latest: 13).unreadChapters, 3);
      expect(e(latest: 13).hasNewChapters, isTrue);
    });

    test('hidden when caught up, unknown, or not reading', () {
      expect(e(latest: 10).hasNewChapters, isFalse);
      expect(e(latest: 8).hasNewChapters, isFalse);
      expect(e().hasNewChapters, isFalse);
      expect(e(latest: 13, status: EntryStatus.dropped).hasNewChapters, isFalse);
    });
  });

  group('UpdateChecker notification triggers', () {
    test('triggers update when latest > e.chapter even if latestChapter was null', () async {
      final checker = UpdateChecker(source: _MockMangaDex(15));
      const entry = Entry(
        id: '1',
        title: 'X',
        type: EntryType.manhwa,
        status: EntryStatus.reading,
        chapter: 10,
        latestChapter: null,
        sourceId: 'mangadex:abc',
      );
      final updates = await checker.run(const [entry], (_, _) async {}, force: true);
      expect(updates.length, 1);
      expect(updates.single.latest, 15);
      expect(updates.single.unread, 5);
    });

    test('triggers update when latest > previous latestChapter', () async {
      final checker = UpdateChecker(source: _MockMangaDex(20));
      const entry = Entry(
        id: '1',
        title: 'X',
        type: EntryType.manhwa,
        status: EntryStatus.reading,
        chapter: 10,
        latestChapter: 15,
        sourceId: 'mangadex:abc',
      );
      final updates = await checker.run(const [entry], (_, _) async {}, force: true);
      expect(updates.length, 1);
      expect(updates.single.latest, 20);
    });

    test('latest 372 + MangaDex returns 177 -> stays 372, no notification', () async {
      final checker = UpdateChecker(source: _MockMangaDex(177));
      const entry = Entry(
        id: '1',
        title: 'X',
        type: EntryType.manhwa,
        status: EntryStatus.reading,
        chapter: 10,
        latestChapter: 372,
        sourceId: 'mangadex:abc',
      );
      final patches = <String, Map<String, dynamic>>{};
      final updates = await checker.run(const [entry], (id, p) async {
        patches[id] = p;
      }, force: true);
      expect(updates, isEmpty);
      // latest_chapter should not be lowered in patch (should only have latest_checked_at)
      expect(patches['1']?.containsKey('latest_chapter'), isFalse);
    });

    test('stale background patch cannot lower latestChapter', () {
      const entry = Entry(
        id: '1',
        title: 'X',
        type: EntryType.manhwa,
        status: EntryStatus.reading,
        chapter: 10,
        latestChapter: 372,
        sourceId: 'mangadex:abc',
      );
      final patched = LocalStore.applyPatch(entry, {'latest_chapter': 177});
      expect(patched.latestChapter, 372);
      final explicitNull = LocalStore.applyPatch(entry, {'latest_chapter': null});
      expect(explicitNull.latestChapter, isNull);
    });
  });
}

class _MockMangaDex extends MangaDexService {
  _MockMangaDex(this.latest);
  final int latest;

  @override
  Future<int?> latestChapter(String mangaId) async => latest;
}
