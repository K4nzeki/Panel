import 'package:flutter_test/flutter_test.dart';
import 'package:panel/models/entry.dart';
import 'package:panel/models/reader.dart';
import 'package:panel/state/reader.dart';

void main() {
  group('Filtered Chapters & Navigation Bugfix', () {
    test('filtered vs unfiltered totals (82 vs 108 scenario)', () {
      const entry = Entry(
        id: 'e1',
        title: 'Test Manga',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 10,
        totalChapters: 108,
        latestChapter: 108,
      );
      final chapters = [
        for (var i = 1; i <= 108; i++)
          const ChapterInfo(
            key: 'c1',
            name: 'Chapter 1',
            number: 1.0,
            scanlator: 'Official',
          ),
      ];
      const link = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'Official'},
      );

      final info = getFilteredChaptersInfo(entry, link, chapters);
      expect(info.unfilteredTotal, 108);
      expect(info.filteredTotal, 1);
      expect(info.isFiltered, isTrue);
    });

    test('non-contiguous chapter numbers and stepping under filter', () {
      const entry = Entry(
        id: 'e1',
        title: 'Test Manga',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 2,
        totalChapters: 10,
        latestChapter: 10,
      );
      const chapters = [
        ChapterInfo(key: 'c1', name: 'Ch 1', number: 1, scanlator: 'A'),
        ChapterInfo(key: 'c2', name: 'Ch 2', number: 2, scanlator: 'A'),
        ChapterInfo(key: 'c4', name: 'Ch 4', number: 4, scanlator: 'A'),
        ChapterInfo(key: 'c10', name: 'Ch 10', number: 10, scanlator: 'A'),
      ];
      const link = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'A'},
      );

      final info = getFilteredChaptersInfo(entry, link, chapters);
      expect(info.filteredTotal, 4);
      expect(info.readingOrderList.map((c) => c.number), [1.0, 2.0, 4.0, 10.0]);
    });

    test('resume fallback when current chapter is filtered out', () {
      const entry = Entry(
        id: 'e1',
        title: 'Test Manga',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 50,
        totalChapters: 100,
        latestChapter: 100,
      );
      const chapters = [
        ChapterInfo(key: 'c1', name: 'Ch 1', number: 1, scanlator: 'Official'),
        ChapterInfo(key: 'c82', name: 'Ch 82', number: 82, scanlator: 'Official'),
      ];
      const link = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'Official'},
        lastChapterNumber: 50,
      );

      final target = resolveResume(entry, link, chapters);
      expect(target, isNotNull);
      expect(target!.chapter.number, 82.0); // 82 is closest to 50
    });

    test('empty filter result handling', () {
      const entry = Entry(
        id: 'e1',
        title: 'Test Manga',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 10,
        totalChapters: 100,
      );
      const chapters = [
        ChapterInfo(key: 'c1', name: 'Ch 1', number: 1, scanlator: 'Official'),
      ];
      const link = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'NonExistent'},
      );

      final info = getFilteredChaptersInfo(entry, link, chapters);
      expect(info.isEmpty, isTrue);
      expect(info.filteredTotal, 0);
    });

    test('duplicate chapter numbers across scanlators deduplication', () {
      const entry = Entry(
        id: 'e1',
        title: 'Test Manga',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 1,
        totalChapters: 1,
      );
      const chapters = [
        ChapterInfo(key: 'c1a', name: 'Ch 1 group A', number: 1, scanlator: 'GroupA'),
        ChapterInfo(key: 'c1b', name: 'Ch 1 group B', number: 1, scanlator: 'GroupB'),
      ];
      const link = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'GroupA', 'GroupB'},
        lastScanlator: 'GroupA',
      );

      final info = getFilteredChaptersInfo(entry, link, chapters);
      expect(info.filteredTotal, 1);
      expect(info.readingOrderList.single.scanlatorLabel, 'GroupA');
    });
  });
}
