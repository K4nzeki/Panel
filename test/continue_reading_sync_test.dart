import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/state/reader.dart' show resolveResume, readingLinksProvider;
import 'package:panel/state/providers.dart' show sharedPrefsProvider;
import 'package:shared_preferences/shared_preferences.dart';

ReadingLink _link({double? n = 10, bool finished = false}) => ReadingLink(
      sourceId: 's',
      sourceName: 'S',
      seriesKey: 'k',
      seriesTitle: 'T',
      scanlators: const {'Group'},
      lastChapterKey: n == null ? null : 'c${n.floor()}',
      lastChapterNumber: n,
      lastFinished: finished,
      lastPage: 3,
    );

Entry _entry(int chapter) => Entry(
      id: '1',
      title: 'T',
      type: EntryType.manga,
      status: EntryStatus.reading,
      chapter: chapter,
    );

// Newest first, like a source returns them.
final _chapters = [
  for (var i = 20; i >= 1; i--)
    ChapterInfo(key: 'c$i', name: 'Chapter $i', number: i.toDouble(), scanlator: 'Group'),
];

void main() {
  group('bookmarkAheadOf', () {
    test('partway through chapter 10: past only when 2+ beyond the count', () {
      final l = _link(n: 10);
      expect(l.bookmarkAheadOf(9), isFalse); // 9 read, in the middle of 10
      expect(l.bookmarkAheadOf(8), isTrue);
      expect(l.bookmarkAheadOf(0), isTrue);
    });

    test('finished chapter 10: past when the count is below 10', () {
      final l = _link(n: 10, finished: true);
      expect(l.bookmarkAheadOf(10), isFalse);
      expect(l.bookmarkAheadOf(9), isTrue);
    });

    test('decimal chapters count by their whole part', () {
      final l = _link(n: 12.5);
      expect(l.bookmarkAheadOf(11), isFalse);
      expect(l.bookmarkAheadOf(10), isTrue);
    });

    test('no bookmark is never ahead', () {
      expect(_link(n: null).bookmarkAheadOf(0), isFalse);
    });
  });

  group('withoutBookmark', () {
    test('drops the bookmark and keeps the source and scanlators', () {
      final l = _link().withoutBookmark();
      expect(l.hasProgress, isFalse);
      expect(l.lastPage, 0);
      expect(l.sourceId, 's');
      expect(l.seriesKey, 'k');
      expect(l.scanlators, {'Group'});
    });
  });

  group('Continue Reading after the quick decrease', () {
    test('before the sync it stays on the higher chapter (the bug)', () {
      final t = resolveResume(_entry(5), _link(n: 10), _chapters)!;
      expect(t.chapter.number, 10);
    });

    test('after the sync it follows the lowered count', () {
      final synced = _link(n: 10).bookmarkAheadOf(5)
          ? _link(n: 10).withoutBookmark()
          : _link(n: 10);
      final t = resolveResume(_entry(5), synced, _chapters)!;
      expect(t.chapter.number, 6);
      expect(t.page, 0);
    });

    test('down to 0 starts from the first chapter', () {
      final synced = _link(n: 10, finished: true).withoutBookmark();
      final t = resolveResume(_entry(0), synced, _chapters)!;
      expect(t.chapter.number, 1);
      expect(t.caughtUp, isFalse);
    });

    test('a one-step decrease while in the next chapter keeps the page', () {
      // 10 read, partway through 11; back to 9 read: still past by 1 only
      // when the bookmark is chapter 10.
      final l = _link(n: 10);
      expect(l.bookmarkAheadOf(9), isFalse);
      final t = resolveResume(_entry(9), l, _chapters)!;
      expect(t.chapter.number, 10);
      expect(t.page, 3);
    });

    test('addReread resets chapter to 0 and clears Continue Reading bookmark', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
      addTearDown(container.dispose);
      container.read(readingLinksProvider.notifier).state = {'1': _link(n: 10, finished: true)};
      container.read(readingLinksProvider.notifier).syncToChapter('1', 0);
      expect(container.read(readingLinksProvider)['1']!.hasProgress, isFalse);
      final t = resolveResume(_entry(0), container.read(readingLinksProvider)['1']!, _chapters)!;
      expect(t.chapter.number, 1);
      expect(t.page, 0);
    });
  });
}
