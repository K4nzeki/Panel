import '../../models/reader.dart';
import '../../utils/metadata_filter.dart';
import '../mangadex.dart';
import 'reader_source.dart';

/// MangaDex: official API, English chapters, real scanlation group names.
class MangaDexSource
    implements
        ReaderSource,
        TagsSource,
        BrowsableSource,
        CoverSource,
        GenreSource,
        FilterableSource {
  MangaDexSource(this._api);

  final MangaDexService _api;

  static const sourceId = 'mangadex';

  @override
  String get id => sourceId;
  @override
  String get name => 'MangaDex';
  @override
  String get lang => MangaDexService.language;
  @override
  Map<String, String> get imageHeaders => const {};

  @override
  Future<List<SourceSeries>> search(String query) async {
    try {
      final results = await _api.search(query, limit: 20);
      return [for (final m in results) _series(m)];
    } catch (e) {
      throw _wrap(e);
    }
  }

  @override
  Future<List<ChapterInfo>> chapters(String seriesKey) async {
    try {
      final feed = await _api.chapterFeed(seriesKey);
      return [
        for (final c in feed)
          ChapterInfo(
            key: c.id,
            name: _name(c),
            number: c.chapter == null ? null : double.tryParse(c.chapter!),
            scanlator: c.group ?? 'No group',
            uploadedAt: c.publishedAt,
            url: 'https://mangadex.org/chapter/${c.id}',
          ),
      ];
    } catch (e) {
      throw _wrap(e);
    }
  }

  @override
  Future<List<String>> pages(ChapterInfo chapter) async {
    try {
      return await _api.chapterPages(chapter.key);
    } catch (e) {
      throw _wrap(e);
    }
  }

  static const _pageSize = 30;

  @override
  Future<List<String>> genres() async {
    try {
      return await _api.tagNames();
    } catch (_) {
      return const []; // the built-in list still works
    }
  }

  @override
  Future<BrowsePage> browse({
    BrowseSort sort = BrowseSort.latest,
    String query = '',
    String? genre,
    int page = 1,
  }) async {
    try {
      final searching = query.trim().isNotEmpty;
      var tags = const <String>[];
      var genreApplied = true;
      if (genre != null) {
        final id = (await _api.tagIds())[MangaDexService.normalizeTag(genre)];
        if (id == null) {
          genreApplied = false;
        } else {
          tags = [id];
        }
      }
      final res = await _api.browse(
        order: switch (sort) {
          // A search is best by relevance; "trending" / "latest" without search use list order.
          BrowseSort.latest when searching => 'relevance',
          BrowseSort.latest => 'latestUploadedChapter',
          BrowseSort.trending when searching => 'relevance',
          BrowseSort.trending || BrowseSort.popular => 'followedCount',
          BrowseSort.top => 'rating',
        },
        query: query,
        tagIds: tags,
        // MangaDex has no trending list: the most followed series added
        // in the last six months is the closest thing.
        createdSince: sort == BrowseSort.trending && !searching
            ? DateTime.now().subtract(const Duration(days: 182))
            : null,
        offset: (page - 1) * _pageSize,
        limit: _pageSize,
      );
      return BrowsePage(
        [for (final m in res.manga) _series(m)],
        hasNextPage: res.hasMore,
        genreApplied: genreApplied,
      );
    } catch (e) {
      throw _wrap(e);
    }
  }

  /// The filter sheet on MangaDex: tags (included and excluded, by their
  /// MangaDex names) and Types (by original language: Manga ja, Manhwa ko,
  /// Manhua zh, Comic en). MangaDex can't filter by the other fields.
  @override
  Future<BrowsePage> browseWith({
    BrowseSort sort = BrowseSort.latest,
    String query = '',
    required MetadataFilter filter,
    int page = 1,
  }) async {
    try {
      final searching = query.trim().isNotEmpty;
      final ids = await _api.tagIds();
      final include = <String>[], exclude = <String>[];
      var tagsOk = true;
      for (final t in filter.tags) {
        final id = ids[MangaDexService.normalizeTag(t)];
        if (id == null) {
          tagsOk = false;
        } else {
          include.add(id);
        }
      }
      for (final t in filter.excludeTags) {
        final id = ids[MangaDexService.normalizeTag(t)];
        if (id == null) {
          tagsOk = false;
        } else {
          exclude.add(id);
        }
      }
      const langs = {
        'manga': ['ja'],
        'manhwa': ['ko'],
        'manhua': ['zh', 'zh-hk'],
        'comic': ['en'],
      };
      final languages = [
        for (final t in filter.types) ...?langs[MangaDexService.normalizeTag(t)],
      ];
      final res = await _api.browse(
        order: _order(sort, searching),
        query: query,
        tagIds: include,
        excludedTagIds: exclude,
        originalLanguages: languages,
        createdSince: sort == BrowseSort.trending && !searching
            ? DateTime.now().subtract(const Duration(days: 182))
            : null,
        offset: (page - 1) * _pageSize,
        limit: _pageSize,
      );
      return BrowsePage(
        [for (final m in res.manga) _series(m)],
        hasNextPage: res.hasMore,
        genreApplied: (filter.tags.isEmpty && filter.excludeTags.isEmpty) ||
            include.isNotEmpty ||
            exclude.isNotEmpty,
        unsupported: {
          if (!tagsOk) 'Tags',
          if (filter.types.isNotEmpty && languages.isEmpty) 'Types',
          if (filter.artists.isNotEmpty) 'Artists',
          if (filter.circles.isNotEmpty) 'Circles',
          if (filter.characters.isNotEmpty) 'Characters',
          if (filter.collections.isNotEmpty) 'Collections',
          if (filter.scanlators.isNotEmpty) 'Scanlators',
          if (filter.conventions.isNotEmpty) 'Conventions',
          if (filter.uploaded != null) 'Uploaded',
          if (filter.pages != null) 'Pages',
        },
      );
    } catch (e) {
      throw _wrap(e);
    }
  }

  static String _order(BrowseSort sort, bool searching) => switch (sort) {
        BrowseSort.latest when searching => 'relevance',
        BrowseSort.latest => 'latestUploadedChapter',
        BrowseSort.trending when searching => 'relevance',
        BrowseSort.trending || BrowseSort.popular => 'followedCount',
        BrowseSort.top => 'rating',
      };

  @override
  Future<String?> seriesCover(String seriesKey, {String? title}) async {
    try {
      return (await _api.manga(seriesKey))?.coverUrl;
    } catch (e) {
      throw _wrap(e);
    }
  }

  @override
  Future<List<String>> seriesTags(String seriesKey, {String? title}) async {
    try {
      return (await _api.manga(seriesKey))?.tags ?? const [];
    } catch (e) {
      throw _wrap(e);
    }
  }

  /// Public for tests.
  static SourceSeries seriesOf(SourceManga m) => _series(m);

  static SourceSeries _series(SourceManga m) => SourceSeries(
        key: m.id,
        title: m.title,
        coverUrl: m.coverUrl,
        url: 'https://mangadex.org/title/${m.id}',
        tags: m.tags,
        subtitle: [
          if (m.status != null) m.status!,
          if (m.year != null) '${m.year}',
        ].join(' · '),
      );

  static String _name(MangaDexChapter c) {
    final title = c.title?.trim() ?? '';
    final head = c.chapter == null ? 'Oneshot' : 'Chapter ${c.chapter}';
    return title.isEmpty ? head : '$head: $title';
  }

  SourceException _wrap(Object e) =>
      e is MangaDexException ? SourceException(e.message) : sourceError(e, name);
}
