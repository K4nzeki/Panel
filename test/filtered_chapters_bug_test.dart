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
          ChapterInfo(
            key: 'c$i',
            name: 'Chapter $i',
            number: i.toDouble(),
            scanlator: i <= 82 ? 'Official' : 'Unofficial',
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
      expect(info.filteredTotal, 82);
      expect(info.latestFilteredChapter, 82.0);
      expect(info.isFiltered, isTrue);

      // Label verification
      expect(info.subtitleLabel, '82 chapters · official · tap to jump');
      expect(info.subtitleLabel, isNot(contains('108')));
      expect(info.subtitleLabel, isNot(contains(RegExp(r'\bof\b'))));
    });

    test('unfiltered label formatting', () {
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
          ChapterInfo(
            key: 'c$i',
            name: 'Chapter $i',
            number: i.toDouble(),
            scanlator: 'Official',
          ),
      ];
      const link = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {},
      );

      final info = getFilteredChaptersInfo(entry, link, chapters);
      expect(info.subtitleLabel, '108 chapters · tap to jump');
    });

    test('non-contiguous chapter numbers and stepping bounds under filter', () {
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

      // Non-contiguous stepping 2 -> 4 -> 10
      final idx2 = info.findCurrentIndex(2);
      expect(idx2, 1);
      final nextChapter = info.readingOrderList[(idx2 + 1).clamp(0, info.readingOrderList.length - 1)];
      expect(nextChapter.number, 4.0);

      // +5 clamping from index 1 clamps to max index 3 (Ch 10)
      final clampedIdx = (idx2 + 5).clamp(0, info.readingOrderList.length - 1);
      expect(clampedIdx, 3);
      expect(info.readingOrderList[clampedIdx].number, 10.0);

      // First chapter - is no-op
      final idx1 = info.findCurrentIndex(1);
      expect(idx1, 0);

      // Last chapter + is no-op
      final idx10 = info.findCurrentIndex(10);
      expect(idx10, 3);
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

    test('0 and 1 matching chapters edge cases', () {
      const entry = Entry(
        id: 'e1',
        title: 'Test Manga',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 1,
        totalChapters: 10,
      );

      // 0 matching chapters
      const chapters0 = [
        ChapterInfo(key: 'c1', name: 'Ch 1', number: 1, scanlator: 'Official'),
      ];
      const link0 = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'NonExistent'},
      );
      final info0 = getFilteredChaptersInfo(entry, link0, chapters0);
      expect(info0.isEmpty, isTrue);
      expect(info0.filteredTotal, 0);

      // 1 matching chapter
      const chapters1 = [
        ChapterInfo(key: 'c1', name: 'Ch 1', number: 1, scanlator: 'Official'),
        ChapterInfo(key: 'c2', name: 'Ch 2', number: 2, scanlator: 'Other'),
      ];
      const link1 = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'Official'},
      );
      final info1 = getFilteredChaptersInfo(entry, link1, chapters1);
      expect(info1.filteredTotal, 1);
      expect(info1.readingOrderList.single.number, 1.0);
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

    test('fractional chapters (12.5) survive in filtered order', () {
      const entry = Entry(
        id: 'e1',
        title: 'Test Manga',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 12,
        totalChapters: 15,
      );
      const chapters = [
        ChapterInfo(key: 'c12', name: 'Ch 12', number: 12, scanlator: 'GroupA'),
        ChapterInfo(key: 'c12.5', name: 'Ch 12.5 Extra', number: 12.5, scanlator: 'GroupA'),
        ChapterInfo(key: 'c13', name: 'Ch 13', number: 13, scanlator: 'GroupA'),
      ];
      const link = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'GroupA'},
      );

      final info = getFilteredChaptersInfo(entry, link, chapters);
      expect(info.filteredTotal, 3);
      expect(info.readingOrderList[1].number, 12.5);
      expect(info.readingOrderList[1].shortLabel, 'Ch 12.5');
    });

    test('resetting filter restores full bounds and count', () {
      const entry = Entry(
        id: 'e1',
        title: 'Test Manga',
        type: EntryType.manga,
        status: EntryStatus.reading,
        chapter: 10,
        totalChapters: 108,
      );
      final chapters = [
        for (var i = 1; i <= 108; i++)
          ChapterInfo(
            key: 'c$i',
            name: 'Chapter $i',
            number: i.toDouble(),
            scanlator: i <= 82 ? 'Official' : 'Unofficial',
          ),
      ];

      // Filtered
      const linkFiltered = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {'Official'},
      );
      final infoFiltered = getFilteredChaptersInfo(entry, linkFiltered, chapters);
      expect(infoFiltered.filteredTotal, 82);

      // Reset
      const linkReset = ReadingLink(
        sourceId: 'src',
        sourceName: 'Src',
        seriesKey: 's',
        seriesTitle: 'Test Manga',
        scanlators: {},
      );
      final infoReset = getFilteredChaptersInfo(entry, linkReset, chapters);
      expect(infoReset.filteredTotal, 108);
      expect(infoReset.isFiltered, isFalse);
      expect(infoReset.subtitleLabel, '108 chapters · tap to jump');
    });
  });
}
