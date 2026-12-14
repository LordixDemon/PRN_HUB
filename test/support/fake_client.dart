import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prn_hub/src/data/catalog_filters.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';

VideoSummary createTestVideo(
  int index, {
  String? id,
  String? title,
  String? pageUrl,
  String? thumbnailUrl,
  String? previewUrl,
  String duration = '02:00',
  int views = 1200,
  double rating = 95,
  int ratingCount = 20,
  String publishDate = '',
  List<String> tags = const [],
  List<String> categories = const [],
  List<String> performers = const [],
  CreatorSummary? creator,
}) => VideoSummary(
  id: id ?? 'tv-video-$index',
  title: title ?? 'Демонстрационное видео $index',
  pageUrl: pageUrl ?? 'https://example.com/video/$index',
  thumbnailUrl: thumbnailUrl ?? 'https://example.com/thumb/$index.jpg',
  previewUrl: previewUrl,
  duration: duration,
  views: views,
  rating: rating,
  ratingCount: ratingCount,
  publishDate: publishDate,
  tags: tags,
  categories: categories,
  performers: performers,
  creator: creator,
);

const defaultTestStreams = [
  VideoStream(
    quality: '720p',
    url: 'https://example.com/video-720.mp4',
    height: 720,
    format: 'mp4',
  ),
  VideoStream(
    quality: '1080p',
    url: 'https://example.com/video-1080.mp4',
    height: 1080,
    format: 'mp4',
  ),
];

const defaultTestCreator = CreatorSummary(
  name: 'Fixture Creator',
  pageUrl: 'https://rt.pornhub.com/model/fixture',
  kind: 'model',
);

const defaultTestProfile = CreatorProfile(
  creator: defaultTestCreator,
  description: 'Fixture profile',
  avatarUrl: '',
  coverUrl: '',
  videosUrl: 'https://rt.pornhub.com/model/fixture/videos',
  photosUrl: 'https://rt.pornhub.com/model/fixture/photos',
  shortsUrl: 'https://rt.pornhub.com/model/fixture/shorties',
  videoCount: 1,
  photoCount: 1,
  shortsCount: 1,
);

const defaultTestAlbum = PhotoAlbumSummary(
  id: 'album',
  title: 'Fixture album',
  pageUrl: 'https://rt.pornhub.com/album/album',
  coverUrl: 'https://cdn.example/album.jpg',
  photoCount: 1,
);

const defaultTestPhoto = PhotoItem(
  id: 'photo',
  title: 'Fixture photo',
  pageUrl: 'https://rt.pornhub.com/photo/photo',
  imageUrl: 'https://cdn.example/photo.jpg',
  thumbnailUrl: 'https://cdn.example/photo-thumb.jpg',
);

PhotoItem createTestPhoto(
  int index, {
  String? id,
  String? title,
  String? pageUrl,
  String? imageUrl,
  String? thumbnailUrl,
}) => PhotoItem(
  id: id ?? '$index',
  title: title ?? 'Фото $index',
  pageUrl: pageUrl ?? 'https://example.com/photo/$index',
  imageUrl: imageUrl ?? 'https://example.com/image/$index',
  thumbnailUrl: thumbnailUrl ?? 'https://example.com/thumb/$index',
);

/// Configurable fake [PornhubClient] for widget, TV, and deterministic
/// integration tests. Records incoming requests and supports per-method
/// handler injection without requiring ad-hoc private subclasses.
class FakePornhubClient extends PornhubClient {
  FakePornhubClient({
    this.categories = const ['Природа', 'Путешествия', 'Музыка'],
    this.categoryFailure = false,
    this.tags = const ['nature', 'music', 'travel', 'city walk'],
    this.relatedTags = const [],
    this.maxPages = 3,
    this.pageSize = 24,
    this.streams = defaultTestStreams,
    this.description = 'Тест воспроизведения и управления с пульта.',
    this.defaultShorts,
    this.defaultCreatorProfile = defaultTestProfile,
    this.defaultCreatorVideos,
    this.defaultCreatorShorts,
    this.defaultAlbums = const [defaultTestAlbum],
    this.defaultAlbumPhotos = const [defaultTestPhoto],
    this.onFetchVideos,
    this.onFetchCatalog,
    this.onFetchFilteredVideos,
    this.onFetchTaggedVideos,
    this.onFetchShorts,
    this.onFetchVideoDetails,
    this.onFetchShortDetails,
    this.onRefreshSummary,
    this.onFetchRelated,
    this.onFetchCreatorProfile,
    this.onFetchCreatorVideos,
    this.onFetchCreatorShorts,
    this.onFetchCreatorPhotoAlbums,
    this.onFetchAlbumPhotos,
    this.onFetchPhotoDetails,
    this.onRelatedTagsFor,
    this.onPlayerHeaders,
  }) : super(httpClient: MockClient((_) async => http.Response('', 200)));

  List<String> categories;
  bool categoryFailure;
  List<String> tags;
  List<String> relatedTags;
  int maxPages;
  int pageSize;
  List<VideoStream> streams;
  String description;
  List<VideoSummary>? defaultShorts;
  CreatorProfile defaultCreatorProfile;
  List<VideoSummary>? defaultCreatorVideos;
  List<VideoSummary>? defaultCreatorShorts;
  List<PhotoAlbumSummary> defaultAlbums;
  List<PhotoItem> defaultAlbumPhotos;

  Completer<List<VideoSummary>>? nextFilteredDelay;

  Future<List<VideoSummary>> Function({
    int page,
    String? category,
    String? query,
    CatalogOrder order,
    String? period,
  })?
  onFetchVideos;

  Future<List<VideoSummary>> Function({
    required CatalogFilters filters,
    int page,
    String? query,
  })?
  onFetchCatalog;

  Future<List<VideoSummary>> Function({
    required CatalogFilters filters,
    int page,
  })?
  onFetchFilteredVideos;

  Future<List<VideoSummary>> Function({
    required List<String> tags,
    int page,
    CatalogOrder order,
  })?
  onFetchTaggedVideos;

  Future<List<VideoSummary>> Function({int page})? onFetchShorts;
  Future<VideoDetails> Function(VideoSummary video)? onFetchVideoDetails;
  Future<VideoDetails> Function(VideoSummary video)? onFetchShortDetails;
  Future<VideoSummary> Function(String videoId)? onRefreshSummary;
  Future<List<VideoSummary>> Function(VideoSummary video)? onFetchRelated;
  Future<CreatorProfile> Function(CreatorSummary creator)?
  onFetchCreatorProfile;
  Future<List<VideoSummary>> Function(
    CreatorProfile profile, {
    int page,
    CatalogOrder order,
  })?
  onFetchCreatorVideos;
  Future<List<VideoSummary>> Function(CreatorProfile profile, {int page})?
  onFetchCreatorShorts;
  Future<List<PhotoAlbumSummary>> Function(CreatorProfile profile, {int page})?
  onFetchCreatorPhotoAlbums;
  Future<List<PhotoItem>> Function(PhotoAlbumSummary album, {int page})?
  onFetchAlbumPhotos;
  Future<PhotoItem> Function(PhotoItem photo)? onFetchPhotoDetails;
  List<String> Function(CatalogFilters filters)? onRelatedTagsFor;
  Map<String, String> Function(String pageUrl)? onPlayerHeaders;

  // Recorded request telemetry.
  int lastHomePage = 0;
  String? lastQuery;
  String lastTagPrefix = '';
  List<String> lastTags = const [];
  CatalogFilters? lastCatalogFilters;
  CatalogOrder? lastCreatorOrder;
  final requestedPages = <int>[];
  final filterRequests = <({CatalogFilters filters, int page})>[];
  int fetchRelatedCalls = 0;
  int taggedCalls = 0;
  final photoCalls = <String, int>{};
  final shortCalls = <String, int>{};

  List<VideoSummary> defaultVideoPage(int page) => page > maxPages
      ? const []
      : List.generate(
          pageSize,
          (i) => createTestVideo((page - 1) * pageSize + i),
        );

  VideoDetails defaultDetailsFor(VideoSummary video) => VideoDetails(
    summary: video,
    streams: streams,
    posterUrl: '',
    description: description,
    creator: video.creator,
  );

  @override
  Map<String, String> playerHeaders(String pageUrl) =>
      onPlayerHeaders?.call(pageUrl) ?? super.playerHeaders(pageUrl);

  @override
  List<String> relatedTagsFor(CatalogFilters filters) =>
      onRelatedTagsFor?.call(filters) ?? relatedTags;

  @override
  Future<List<VideoSummary>> fetchVideos({
    int page = 1,
    String? category,
    String? query,
    CatalogOrder order = CatalogOrder.featured,
    String? period,
  }) async {
    requestedPages.add(page);
    if (category == null && query == null) lastHomePage = page;
    if (query != null) lastQuery = query;
    final handler = onFetchVideos;
    if (handler != null) {
      return handler(
        page: page,
        category: category,
        query: query,
        order: order,
        period: period,
      );
    }
    return defaultVideoPage(page);
  }

  @override
  Future<List<VideoSummary>> fetchCatalog({
    required CatalogFilters filters,
    int page = 1,
    String? query,
  }) async {
    lastCatalogFilters = filters;
    final handler = onFetchCatalog;
    if (handler != null) {
      requestedPages.add(page);
      if (query != null) lastQuery = query;
      return handler(filters: filters, page: page, query: query);
    }
    final normalizedQuery = query?.trim() ?? '';
    final effectiveQuery = normalizedQuery.isNotEmpty
        ? normalizedQuery
        : filters.tags.join(' ');
    return fetchVideos(
      page: page,
      query: effectiveQuery.isEmpty ? null : effectiveQuery,
      category: filters.category,
      order: filters.order,
      period: filters.period?.apiValue,
    );
  }

  @override
  Future<List<VideoSummary>> fetchFilteredVideos({
    required CatalogFilters filters,
    int page = 1,
  }) async {
    filterRequests.add((filters: filters, page: page));
    if (nextFilteredDelay != null) {
      final pending = nextFilteredDelay!;
      nextFilteredDelay = null;
      return pending.future;
    }
    final handler = onFetchFilteredVideos;
    if (handler != null) {
      return handler(filters: filters, page: page);
    }
    if (filters.isEmpty) return const [];
    if (filters.category == null) {
      return fetchTaggedVideos(
        tags: filters.tags,
        page: page,
        order: filters.order,
      );
    }
    return fetchVideos(
      category: filters.category,
      query: filters.tags.isEmpty ? null : filters.tags.join(' '),
      page: page,
      order: filters.order,
      period: filters.period?.apiValue,
    );
  }

  @override
  Future<List<VideoSummary>> fetchTaggedVideos({
    required List<String> tags,
    int page = 1,
    CatalogOrder order = CatalogOrder.featured,
  }) async {
    taggedCalls++;
    lastTags = List.of(tags);
    final handler = onFetchTaggedVideos;
    if (handler != null) {
      return handler(tags: tags, page: page, order: order);
    }
    return defaultVideoPage(page);
  }

  @override
  Future<List<String>> fetchCategories() async {
    if (categoryFailure) throw StateError('offline');
    return categories;
  }

  @override
  Future<List<String>> fetchTags({String prefix = ''}) async {
    lastTagPrefix = prefix;
    return tags;
  }

  @override
  Future<List<VideoSummary>> fetchShorts({int page = 1}) async {
    final handler = onFetchShorts;
    if (handler != null) return handler(page: page);
    if (page != 1) return const [];
    return defaultShorts ??
        [createTestVideo(0), createTestVideo(1), createTestVideo(2)];
  }

  @override
  Future<VideoDetails> fetchVideoDetails(VideoSummary summary) async {
    final handler = onFetchVideoDetails;
    if (handler != null) return handler(summary);
    return defaultDetailsFor(summary);
  }

  @override
  Future<VideoDetails> fetchShortDetails(VideoSummary summary) async {
    shortCalls.update(summary.id, (count) => count + 1, ifAbsent: () => 1);
    final handler = onFetchShortDetails;
    if (handler != null) return handler(summary);
    return fetchVideoDetails(summary);
  }

  @override
  Future<VideoSummary> refreshSummary(String videoId) async {
    final handler = onRefreshSummary;
    if (handler != null) return handler(videoId);
    final suffix = int.tryParse(videoId.split('-').last);
    return suffix != null
        ? createTestVideo(suffix)
        : createTestVideo(0, id: videoId);
  }

  @override
  Future<List<VideoSummary>> fetchRelated(VideoSummary summary) async {
    fetchRelatedCalls++;
    final handler = onFetchRelated;
    if (handler != null) return handler(summary);
    return const [];
  }

  @override
  Future<CreatorProfile> fetchCreatorProfile(CreatorSummary creator) async {
    final handler = onFetchCreatorProfile;
    if (handler != null) return handler(creator);
    return defaultCreatorProfile;
  }

  @override
  Future<List<VideoSummary>> fetchCreatorVideos(
    CreatorProfile profile, {
    int page = 1,
    CatalogOrder order = CatalogOrder.newest,
  }) async {
    lastCreatorOrder = order;
    final handler = onFetchCreatorVideos;
    if (handler != null) return handler(profile, page: page, order: order);
    return page == 1
        ? (defaultCreatorVideos ?? [createTestVideo(0)])
        : const [];
  }

  @override
  Future<List<VideoSummary>> fetchCreatorShorts(
    CreatorProfile profile, {
    int page = 1,
  }) async {
    final handler = onFetchCreatorShorts;
    if (handler != null) return handler(profile, page: page);
    return page == 1
        ? (defaultCreatorShorts ?? [createTestVideo(0)])
        : const [];
  }

  @override
  Future<List<PhotoAlbumSummary>> fetchCreatorPhotoAlbums(
    CreatorProfile profile, {
    int page = 1,
  }) async {
    final handler = onFetchCreatorPhotoAlbums;
    if (handler != null) return handler(profile, page: page);
    return page == 1 ? defaultAlbums : const [];
  }

  @override
  Future<List<PhotoItem>> fetchAlbumPhotos(
    PhotoAlbumSummary album, {
    int page = 1,
  }) async {
    final handler = onFetchAlbumPhotos;
    if (handler != null) return handler(album, page: page);
    return page == 1 ? defaultAlbumPhotos : const [];
  }

  @override
  Future<PhotoItem> fetchPhotoDetails(PhotoItem photo) async {
    photoCalls.update(photo.id, (count) => count + 1, ifAbsent: () => 1);
    final handler = onFetchPhotoDetails;
    if (handler != null) return handler(photo);
    return photo;
  }
}
