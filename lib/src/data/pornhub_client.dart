import 'dart:convert';

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../core/site_profile.dart';
import 'models.dart';

part 'parsers/creator_page_parser.dart';
part 'parsers/photo_page_parser.dart';
part 'parsers/shorts_page_parser.dart';
part 'parsers/video_card_parser.dart';
part 'parsers/video_page_parser.dart';
part 'network/site_http_session.dart';

typedef NetworkLogWriter = void Function(String message);

void _discardNetworkLog(String _) {}

class PornhubClient {
  PornhubClient({http.Client? httpClient, NetworkLogWriter? networkLog})
    : _networkLog = networkLog ?? _discardNetworkLog,
      _session = _SiteHttpSession(
        httpClient ?? http.Client(),
        networkLog ?? _discardNetworkLog,
        refreshHeaders: _documentHeaders,
      ) {
    _record('SESSION start host=${SiteProfile.host} ua=Chrome/151');
  }

  static const _jsonHeaders = {
    'Accept': 'application/json,text/plain,*/*',
    'Referer': 'https://rt.pornhub.com/',
    'Sec-Fetch-Dest': 'empty',
    'Sec-Fetch-Mode': 'cors',
    'Sec-Fetch-Site': 'same-origin',
  };
  static const _documentHeaders = {
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Referer': 'https://rt.pornhub.com/',
    'Sec-Fetch-Dest': 'document',
    'Sec-Fetch-Mode': 'navigate',
    'Sec-Fetch-Site': 'same-origin',
    'Upgrade-Insecure-Requests': '1',
  };
  static const _photoDocumentHeaders = {
    ..._documentHeaders,
    'User-Agent': SiteProfile.desktopUserAgent,
    'Sec-CH-UA-Mobile': '?0',
  };
  static const _browseVideoSelector =
      'ul.browseVideo-tabSplit > li[data-video-vkey]';
  static const _searchVideoSelector =
      'ul#videoListSearchResults > li[data-video-vkey]';
  static const _creatorVideoSelector =
      'li[data-video-vkey], article[data-video-vkey], div[data-video-vkey]';

  final NetworkLogWriter _networkLog;
  final _SiteHttpSession _session;
  final _officialCatalogCache = <String, _CachedVideoPage>{};
  final _categoryIds = <String, int>{};

  Map<String, String> playerHeaders(String pageUrl) =>
      SiteProfile.playerHeaders(pageUrl);

  Future<List<VideoSummary>> fetchVideos({
    int page = 1,
    String? query,
    String? category,
    CatalogOrder order = CatalogOrder.featured,
    String? period,
  }) async {
    final normalizedQuery = query?.trim() ?? '';
    final normalizedCategory = category?.trim() ?? '';
    final hasQuery = normalizedQuery.isNotEmpty;
    final hasCategory = normalizedCategory.isNotEmpty;
    final effectivePeriod = period ?? order.period;

    final isUnfilteredFeatured =
        order == CatalogOrder.featured && !hasQuery && !hasCategory;
    if (isUnfilteredFeatured) {
      return _fetchHomepageVideos(page);
    }

    if (!hasQuery && !hasCategory) {
      return _fetchOfficialBrowseVideos(
        page,
        order: order,
        period: effectivePeriod,
      );
    }
    if (hasQuery && !hasCategory) {
      return _fetchOfficialSearchVideos(
        page,
        query: normalizedQuery,
        order: order,
      );
    }
    if (hasCategory && !hasQuery) {
      final categoryRoute = await _resolveCategoryRoute(normalizedCategory);
      if (categoryRoute != null) {
        return _fetchOfficialCategoryVideos(
          page,
          route: categoryRoute,
          order: order,
          period: effectivePeriod,
        );
      }
    }

    // Metadata categories outside the official directory are rare. Keep the
    // public API only as a compatibility fallback for such related-video tags.
    return _fetchWebmastersVideos(
      page,
      query: normalizedQuery,
      category: normalizedCategory,
      order: order,
      period: effectivePeriod,
    );
  }

  Future<List<VideoSummary>> _fetchWebmastersVideos(
    int page, {
    required String query,
    required String category,
    required CatalogOrder order,
    String? period,
  }) async {
    final parameters = <String, String>{
      'page': '$page',
      // The legacy 4:3 sizes contain black padding around 16:9 previews.
      'thumbsize': 'large_hd',
      'ordering': order.apiValue,
    };
    if (query.isNotEmpty) {
      parameters['search'] = query;
    }
    if (category.isNotEmpty) {
      parameters['category'] = category;
    }
    if (period != null && period.isNotEmpty) {
      parameters['period'] = period;
    }

    final uri = Uri.https(SiteProfile.host, '/webmasters/search', parameters);
    final response = await _get(uri, headers: _jsonHeaders);
    final decoded = _decodeMap(response.body, context: 'каталог');
    final rawVideos = decoded['videos'];
    if (rawVideos is! List) return const [];

    return rawVideos
        .whereType<Map>()
        .map(
          (item) =>
              VideoSummary.fromWebmastersJson(Map<String, dynamic>.from(item)),
        )
        .where(
          (video) =>
              video.id.isNotEmpty &&
              video.pageUrl.isNotEmpty &&
              video.thumbnailUrl.isNotEmpty,
        )
        .toList(growable: false);
  }

  Future<List<VideoSummary>> _fetchHomepageVideos(int page) async {
    // The current webmasters API returns the same items for `featured` and
    // `newest`. The first page comes from the actual homepage, while further
    // pages use the site's separate paginated recommendations feed.
    final uri = page <= 1
        ? Uri.https(SiteProfile.host, '/')
        : Uri.https(SiteProfile.host, '/recommended', {'page': '$page'});
    final response = await _get(uri, headers: _documentHeaders);
    final videos = parseHomepage(response.body);
    if (videos.isEmpty) {
      throw const PornhubClientException(
        'Не удалось прочитать подборку «Для вас».',
      );
    }
    return videos;
  }

  Future<List<VideoSummary>> _fetchOfficialBrowseVideos(
    int page, {
    required CatalogOrder order,
    String? period,
  }) {
    final uri = Uri.https(SiteProfile.host, '/video', {
      ..._officialOrderParameters(order, period: period),
      if (page > 1) 'page': '$page',
    });
    return _fetchOfficialCatalog(
      uri,
      selector: _browseVideoSelector,
      context: 'browse',
      page: page,
      sortByRating: order == CatalogOrder.topRated,
    );
  }

  Future<List<VideoSummary>> _fetchOfficialSearchVideos(
    int page, {
    required String query,
    required CatalogOrder order,
  }) {
    final uri = Uri.https(SiteProfile.host, '/video/search', {
      'search': query,
      ..._officialOrderParameters(order, search: true),
      if (page > 1) 'page': '$page',
    });
    return _fetchOfficialCatalog(
      uri,
      selector: _searchVideoSelector,
      context: 'search',
      page: page,
    );
  }

  Future<List<VideoSummary>> _fetchOfficialCategoryVideos(
    int page, {
    required _CategoryRoute route,
    required CatalogOrder order,
    String? period,
  }) {
    final uri = Uri.https(SiteProfile.host, '/video', {
      'c': '${route.id}',
      if (route.segment != null) 'segment': route.segment!,
      ..._officialOrderParameters(order, period: period),
      if (page > 1) 'page': '$page',
    });
    return _fetchOfficialCatalog(
      uri,
      selector: _browseVideoSelector,
      context: 'category',
      page: page,
    );
  }

  Future<List<VideoSummary>> _fetchOfficialCatalog(
    Uri uri, {
    required String selector,
    required String context,
    required int page,
    bool sortByRating = false,
  }) async {
    final cacheKey = uri.toString();
    final cached = _officialCatalogCache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.loadedAt) <
            const Duration(minutes: 5)) {
      _record(
        'CATALOG $context cache_hit page=$page items=${cached.videos.length}',
      );
      return cached.videos;
    }

    final response = await _get(uri, headers: _documentHeaders);
    final officialVideos = _parseVideoCards(response.body, selector);
    if (officialVideos.isEmpty) {
      throw PornhubClientException(
        context == 'search'
            ? 'Поиск не вернул доступных роликов.'
            : 'Не удалось прочитать каталог сайта.',
      );
    }

    final videos = await _withRatingMetadataFor(officialVideos);
    if (sortByRating) videos.sort(_compareTopRated);

    final result = List<VideoSummary>.unmodifiable(videos);
    _officialCatalogCache[cacheKey] = _CachedVideoPage(DateTime.now(), result);
    _record(
      'CATALOG $context source=official page=$page items=${result.length} '
      'ratings=${result.where((video) => video.rating > 0).length}',
    );
    return result;
  }

  Future<List<VideoSummary>> _withRatingMetadataFor(
    List<VideoSummary> source,
  ) async {
    final videos = <VideoSummary>[];
    const batchSize = 10;
    for (var start = 0; start < source.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, source.length);
      videos.addAll(
        await Future.wait(source.sublist(start, end).map(_withRatingMetadata)),
      );
    }
    return videos;
  }

  Future<VideoSummary> _withRatingMetadata(VideoSummary video) async {
    try {
      final metadata = await refreshSummary(video.id);
      return video.copyWith(
        thumbnailUrl: _preferredThumbnailUrl([
          video.thumbnailUrl,
          metadata.thumbnailUrl,
        ]),
        views: metadata.views > 0 ? metadata.views : video.views,
        rating: metadata.rating,
        ratingCount: metadata.ratingCount,
        publishDate: metadata.publishDate,
        tags: metadata.tags,
        categories: metadata.categories,
        performers: video.performers.isNotEmpty
            ? video.performers
            : metadata.performers,
        creator: video.creator ?? metadata.creator,
      );
    } catch (error) {
      _record('CATALOG metadata_failure error=${_safeError(error)}');
      return video;
    }
  }

  int _compareTopRated(VideoSummary left, VideoSummary right) {
    final byRating = right.rating.compareTo(left.rating);
    if (byRating != 0) return byRating;
    final byVotes = right.ratingCount.compareTo(left.ratingCount);
    if (byVotes != 0) return byVotes;
    return right.views.compareTo(left.views);
  }

  List<VideoSummary> parseHomepage(String source) =>
      _parseVideoCards(source, 'li[data-video-vkey]');

  Future<_CategoryRoute?> _resolveCategoryRoute(String category) async {
    if (_categoryIds.isEmpty) {
      try {
        await fetchCategories();
      } catch (error) {
        _record('CATALOG category_map_failure error=${_safeError(error)}');
        return null;
      }
    }

    for (final segment in const ['lesbian', 'gay']) {
      final suffix = '-$segment';
      if (!category.endsWith(suffix)) continue;
      final base = category.substring(0, category.length - suffix.length);
      final baseId = _categoryIds[base];
      if (baseId != null) return _CategoryRoute(baseId, segment: segment);
    }

    final id = _categoryIds[category];
    return id == null ? null : _CategoryRoute(id);
  }

  List<VideoSummary> _parseVideoCards(String source, String selector) =>
      _VideoCardParser.parse(source, selector);

  Future<List<String>> fetchTags({String prefix = ''}) async {
    final normalized = prefix.trim().toLowerCase();
    if (normalized.isEmpty) return const [];
    final list = String.fromCharCode(normalized.runes.first);
    final uri = Uri.https(SiteProfile.host, '/webmasters/tags', {'list': list});
    final response = await _get(uri, headers: _jsonHeaders);
    final decoded = _decodeMap(response.body, context: 'теги');
    final tags = <String>{};
    _collectTagNames(decoded['tags'] ?? decoded, tags);
    final result = tags.toList();
    result.sort(
      (left, right) => left.toLowerCase().compareTo(right.toLowerCase()),
    );
    return result;
  }

  Future<List<VideoSummary>> fetchTaggedVideos({
    required List<String> tags,
    int page = 1,
    CatalogOrder order = CatalogOrder.featured,
  }) async {
    final normalized = <String>[];
    final known = <String>{};
    for (final raw in tags) {
      final tag = raw.trim();
      if (tag.isNotEmpty && known.add(tag.toLowerCase())) normalized.add(tag);
    }
    if (normalized.isEmpty) return const [];

    final videos = await _fetchOfficialSearchVideos(
      page,
      query: normalized.join(' '),
      order: order,
    );
    final requiredTags = normalized.map((tag) => tag.toLowerCase()).toSet();
    return videos
        .where((video) {
          if (video.tags.isEmpty) return true;
          final videoTags = video.tags.map((tag) => tag.toLowerCase()).toSet();
          return requiredTags.every(videoTags.contains);
        })
        .toList(growable: false);
  }

  Future<List<VideoSummary>> fetchShorts({int page = 1}) async {
    final uri = Uri.https(SiteProfile.host, '/shorties', {
      if (page > 1) 'page': '$page',
    });
    final response = await _get(uri, headers: _documentHeaders);
    _record(_ShortsPageParser.diagnosticShape(response.body));
    final videos = parseShortsPage(response.body);
    _record('SHORTS page=$page items=${videos.length}');
    if (page == 1 && videos.isEmpty) {
      throw const PornhubClientException(
        'Не удалось прочитать ленту Shorts сайта.',
      );
    }
    return _withRatingMetadataFor(videos);
  }

  List<VideoSummary> parseShortsPage(String source) {
    final cardVideos = _parseVideoCards(source, _creatorVideoSelector);
    return _ShortsPageParser.parse(source, cardVideos: cardVideos);
  }

  Future<CreatorProfile> fetchCreatorProfile(CreatorSummary creator) async {
    final uri = Uri.tryParse(creator.pageUrl);
    if (uri == null || !creator.canOpen) {
      throw const PornhubClientException('Ссылка на автора недоступна.');
    }
    final response = await _get(uri, headers: _documentHeaders);
    final profile = parseCreatorProfile(creator, response.body);
    _record(
      'CREATOR profile kind=${profile.creator.kind} '
      'photos=${profile.photosUrl != null} shorts=${profile.shortsUrl != null}',
    );
    return profile;
  }

  CreatorProfile parseCreatorProfile(CreatorSummary seed, String source) =>
      _CreatorPageParser.parse(seed, source);

  Future<List<VideoSummary>> fetchCreatorVideos(
    CreatorProfile profile, {
    int page = 1,
  }) {
    return _fetchCreatorVideoSection(
      profile.videosUrl,
      page,
      'videos',
      creator: profile.creator,
    );
  }

  Future<List<VideoSummary>> fetchCreatorShorts(
    CreatorProfile profile, {
    int page = 1,
  }) async {
    final route = profile.shortsUrl;
    if (route == null) return const [];
    return _fetchCreatorVideoSection(
      route,
      page,
      'shorts',
      creator: profile.creator,
    );
  }

  Future<List<VideoSummary>> _fetchCreatorVideoSection(
    String route,
    int page,
    String context, {
    required CreatorSummary creator,
  }) async {
    final uri = _pageUri(route, page);
    final response = await _get(uri, headers: _documentHeaders);
    final videos = context == 'shorts'
        ? parseShortsPage(response.body)
        : _parseVideoCards(response.body, _creatorVideoSelector);
    _record('CREATOR $context page=$page items=${videos.length}');
    final enriched = await _withRatingMetadataFor(videos);
    return enriched
        .map(
          (video) =>
              video.creator == null ? _attachCreator(video, creator) : video,
        )
        .toList(growable: false);
  }

  Future<List<PhotoAlbumSummary>> fetchCreatorPhotoAlbums(
    CreatorProfile profile, {
    int page = 1,
  }) async {
    final route = profile.photosUrl;
    if (route == null) return const [];
    final uri = _pageUri(route, page);
    final response = await _get(uri, headers: _photoDocumentHeaders);
    final albums = parsePhotoAlbums(
      response.body,
      fallbackPageUrl: uri.toString(),
    );
    _record('CREATOR photos page=$page albums=${albums.length}');
    return albums;
  }

  List<PhotoAlbumSummary> parsePhotoAlbums(
    String source, {
    String fallbackPageUrl = '',
  }) => _PhotoPageParser.parseAlbums(source, fallbackPageUrl: fallbackPageUrl);

  Future<List<PhotoItem>> fetchAlbumPhotos(
    PhotoAlbumSummary album, {
    int page = 1,
  }) async {
    final response = await _get(
      _pageUri(album.pageUrl, page),
      headers: _photoDocumentHeaders,
    );
    _record(_PhotoPageParser.diagnosticShape(response.body, album.id));
    final photos = parseAlbumPhotos(response.body);
    _record('ALBUM id=${album.id} page=$page photos=${photos.length}');
    return photos;
  }

  List<PhotoItem> parseAlbumPhotos(String source) =>
      _PhotoPageParser.parsePhotos(source);

  Future<PhotoItem> fetchPhotoDetails(PhotoItem photo) async {
    final uri = Uri.tryParse(photo.pageUrl);
    if (uri == null) return photo;
    final response = await _get(uri, headers: _photoDocumentHeaders);
    final imageUrl = _PhotoPageParser.parseFullImageUrl(
      response.body,
      fallback: photo.imageUrl,
    );
    return PhotoItem(
      id: photo.id,
      title: photo.title,
      pageUrl: photo.pageUrl,
      imageUrl: imageUrl,
      thumbnailUrl: photo.thumbnailUrl,
    );
  }

  Future<List<String>> fetchCategories() async {
    final uri = Uri.https(SiteProfile.host, '/webmasters/categories');
    final response = await _get(uri, headers: _jsonHeaders);
    final decoded = _decodeMap(response.body, context: 'категории');
    final rawCategories = decoded['categories'];
    if (rawCategories is! List) return const [];

    final categoryNames = <String>{};
    _categoryIds.clear();
    for (final item in rawCategories.whereType<Map>()) {
      final name = item['category']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      categoryNames.add(name);
      final id = _number(item['id']);
      if (id != null && id > 0) _categoryIds[name] = id;
    }
    final categories = categoryNames.toList();
    categories.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return categories;
  }

  Future<VideoSummary> refreshSummary(String videoId) async {
    final uri = Uri.https(SiteProfile.host, '/webmasters/video_by_id', {
      'id': videoId,
      'thumbsize': 'large_hd',
    });
    final response = await _get(uri, headers: _jsonHeaders);
    final decoded = _decodeMap(response.body, context: 'ролик');
    final rawVideo = decoded['video'];
    if (rawVideo is! Map) {
      throw const PornhubClientException('Ролик больше недоступен.');
    }
    return VideoSummary.fromWebmastersJson(Map<String, dynamic>.from(rawVideo));
  }

  Future<VideoDetails> fetchVideoDetails(VideoSummary summary) async {
    final pageUri = Uri.tryParse(summary.pageUrl);
    if (pageUri == null) {
      throw const PornhubClientException('Некорректная ссылка на ролик.');
    }
    final response = await _get(pageUri, headers: _documentHeaders);
    try {
      final details = parseVideoPage(summary, response.body);
      _record(
        'VIDEO details id=${summary.id} streams='
        '${details.streams.map((stream) => stream.quality).join(',')}',
      );
      return details;
    } catch (error) {
      _record('VIDEO parse_error id=${summary.id} error=${_safeError(error)}');
      rethrow;
    }
  }

  Future<List<VideoSummary>> fetchRelated(VideoSummary summary) async {
    final category = summary.categories.isEmpty
        ? null
        : summary.categories.first;
    final query = category == null && summary.tags.isNotEmpty
        ? summary.tags.first
        : null;
    final videos = await fetchVideos(
      category: category,
      query: query,
      order: CatalogOrder.featured,
    );
    return videos
        .where((video) => video.id != summary.id)
        .take(12)
        .toList(growable: false);
  }

  VideoDetails parseVideoPage(VideoSummary summary, String source) =>
      _VideoPageParser.parse(summary, source);

  String? extractFlashvarsJson(String source) =>
      _VideoPageParser.extractFlashvarsJson(source);

  Future<http.Response> _get(Uri uri, {required Map<String, String> headers}) =>
      _session.get(uri, headers: headers);

  void _record(String message) {
    _networkLog(message);
  }

  Map<String, dynamic> _decodeMap(String source, {required String context}) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      // Converted to a concise domain error below.
    }
    throw PornhubClientException('Не удалось прочитать $context сайта.');
  }

  void close() {
    _session.close();
  }
}

class _CachedVideoPage {
  const _CachedVideoPage(this.loadedAt, this.videos);

  final DateTime loadedAt;
  final List<VideoSummary> videos;
}

class _CategoryRoute {
  const _CategoryRoute(this.id, {this.segment});

  final int id;
  final String? segment;
}

class PornhubClientException implements Exception {
  const PornhubClientException(this.message);

  final String message;

  @override
  String toString() => message;
}

VideoSummary _attachCreator(VideoSummary video, CreatorSummary creator) {
  return video.copyWith(creator: creator);
}

void _collectTagNames(Object? node, Set<String> tags, [int depth = 0]) {
  if (node == null || depth > 12) return;
  if (node is String) {
    final tag = node.trim();
    if (tag.isNotEmpty &&
        tag.length <= 100 &&
        !tag.contains('://') &&
        !tag.startsWith('{')) {
      tags.add(tag);
    }
    return;
  }
  if (node is List) {
    for (final item in node) {
      _collectTagNames(item, tags, depth + 1);
    }
    return;
  }
  if (node is Map) {
    final direct = _firstText([
      node['tag_name'],
      node['tag'],
      node['name'],
      node['title'],
    ]);
    if (direct.isNotEmpty) {
      _collectTagNames(direct, tags, depth + 1);
      return;
    }
    for (final value in node.values) {
      _collectTagNames(value, tags, depth + 1);
    }
  }
}

String _officialPeriodCode(String? period) => switch (period) {
  'daily' => 'd',
  'weekly' => 'w',
  'alltime' => 'a',
  _ => 'm',
};

Map<String, String> _officialOrderParameters(
  CatalogOrder order, {
  bool search = false,
  String? period,
}) => switch (order) {
  CatalogOrder.featured => const {},
  CatalogOrder.newest => {'o': search ? 'mr' : 'cm'},
  CatalogOrder.mostViewed => const {'o': 'mv'},
  CatalogOrder.topRated => {
    'o': 'tr',
    if (!search) 't': _officialPeriodCode(period),
  },
};

String _diagnosticTarget(Uri uri) {
  final parameters = <String>[];
  for (final entry in uri.queryParameters.entries) {
    final value = entry.key == 'search' || entry.key == 'category'
        ? '<redacted>'
        : entry.value.length > 80
        ? '${entry.value.substring(0, 80)}…'
        : entry.value;
    parameters.add('${entry.key}=$value');
  }
  final query = parameters.isEmpty ? '' : '?${parameters.join('&')}';
  return '${uri.host}${uri.path}$query';
}

String _safeError(Object error) {
  var text = error
      .toString()
      .replaceAll(RegExp(r'https?://[^\s]+'), '<url>')
      .replaceAll(
        RegExp(r'(token|sig|auth)=[^&\s]+', caseSensitive: false),
        r'$1=<redacted>',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.length > 220) text = '${text.substring(0, 220)}…';
  return '${error.runtimeType}: $text';
}

int? _number(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String _firstText(List<Object?> values) {
  for (final value in values) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return '';
}

String _decodeHtmlText(String value) {
  if (value.isEmpty || !value.contains('&')) return value;
  return (html_parser.parseFragment(value).text ?? '').trim();
}

String _creatorKind(String pageUrl) {
  final segments = Uri.tryParse(pageUrl)?.pathSegments ?? const <String>[];
  if (segments.isEmpty) return '';
  return switch (segments.first.toLowerCase()) {
    'model' => 'model',
    'pornstar' => 'pornstar',
    'channels' => 'channel',
    'users' => 'user',
    _ => '',
  };
}

Uri _pageUri(String route, int page) {
  final parsed = Uri.tryParse(route) ?? Uri.https(SiteProfile.host, '/');
  final parameters = Map<String, String>.from(parsed.queryParameters);
  if (page > 1) {
    parameters['page'] = '$page';
  } else {
    parameters.remove('page');
  }
  return SiteProfile.canonicalize(
    parsed.replace(queryParameters: parameters.isEmpty ? null : parameters),
  );
}

html_dom.Element? _mediaContainer(html_dom.Element link) {
  html_dom.Element? current = link;
  html_dom.Element? fallback = link.parent;
  for (var depth = 0; depth < 5 && current != null; depth++) {
    final classes = current.className.toLowerCase();
    if (current.localName == 'li' ||
        current.localName == 'article' ||
        classes.contains('album') ||
        classes.contains('photo')) {
      return current;
    }
    fallback = current;
    current = current.parent;
  }
  return fallback;
}

String _imageUrl(html_dom.Element? image) {
  if (image == null) return '';
  for (final attribute in const [
    'data-full',
    'data-original',
    'data-original-src',
    'data-bkg',
    'data-bg',
    'data-background',
    'data-background-image',
    'data-mediumthumb',
    'data-smallthumb',
    'data-thumb',
    'data-src',
    'data-lazy-src',
    'data-path',
    'data-thumb_url',
    'data-image-url',
    'data-image',
    'data-url',
  ]) {
    final value = _absoluteSiteUrl(image.attributes[attribute] ?? '');
    if (value.isNotEmpty && !_isPlaceholderImageUrl(value)) return value;
  }
  for (final attribute in const ['data-srcset', 'srcset']) {
    final candidates = (image.attributes[attribute] ?? '').split(',');
    for (final candidate in candidates.reversed) {
      final rawUrl = candidate.trim().split(RegExp(r'\s+')).firstOrNull ?? '';
      final value = _absoluteSiteUrl(rawUrl);
      if (value.isNotEmpty && !_isPlaceholderImageUrl(value)) return value;
    }
  }
  final style = image.attributes['style'] ?? '';
  final backgroundMatch = RegExp(
    r'''background(?:-image)?\s*:\s*url\(\s*['"]?([^)'"\s]+)''',
    caseSensitive: false,
  ).firstMatch(style);
  final backgroundUrl = _absoluteSiteUrl(backgroundMatch?.group(1) ?? '');
  if (backgroundUrl.isNotEmpty && !_isPlaceholderImageUrl(backgroundUrl)) {
    return backgroundUrl;
  }
  final sourceUrl = _absoluteSiteUrl(image.attributes['src'] ?? '');
  return _isPlaceholderImageUrl(sourceUrl) ? '' : sourceUrl;
}

String _preferredThumbnailUrl(Iterable<Object?> values) {
  var selected = '';
  var selectedScore = -1;
  for (final value in values) {
    final url = _absoluteSiteUrl(value?.toString() ?? '');
    if (url.isEmpty || _isPlaceholderImageUrl(url)) continue;
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final score = switch (host) {
      'pix-fl.phncdn.com' => 3,
      'pix-cdn77.phncdn.com' => 0,
      _ => 2,
    };
    if (score > selectedScore) {
      selected = url;
      selectedScore = score;
    }
  }
  return selected;
}

String _photoIdFromPageUrl(String pageUrl) {
  final uri = Uri.tryParse(pageUrl);
  if (uri == null) return '';
  final lowerPath = uri.path.toLowerCase();
  final queryId = _firstText([
    uri.queryParameters['photo_id'],
    uri.queryParameters['photoId'],
    uri.queryParameters['viewkey'],
  ]);
  if (queryId.isNotEmpty && lowerPath.contains('photo')) return queryId;

  final segments = uri.pathSegments;
  for (var index = 0; index + 1 < segments.length; index++) {
    if (segments[index].toLowerCase() != 'photo') continue;
    final id = Uri.decodeComponent(segments[index + 1]).trim();
    if (id.isNotEmpty) return id;
  }
  return '';
}

bool _isPlaceholderImageUrl(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
  return path.contains('placeholder') ||
      path.endsWith('/blank.gif') ||
      path.endsWith('/spacer.gif') ||
      path.endsWith('/transparent.gif') ||
      path.endsWith('/loading.gif') ||
      path.endsWith('/pixel.gif');
}

String _absoluteSiteUrl(String raw) {
  final value = raw.trim();
  if (value.isEmpty || value == '#' || value.startsWith('data:')) return '';
  if (value.startsWith('//')) return 'https:$value';
  final uri = Uri.tryParse(value);
  if (uri == null) return '';
  if (uri.hasScheme) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return '';
    return SiteProfile.canonicalize(uri).toString();
  }
  return Uri.https(SiteProfile.host).resolveUri(uri).toString();
}

int _parseCompactNumber(String raw) {
  final normalized = raw
      .toLowerCase()
      .replaceAll('\u00a0', ' ')
      .replaceAll(',', '.')
      .trim();
  final match = RegExp(r'(\d+(?:\.\d+)?)\s*([a-zа-я]*)').firstMatch(normalized);
  if (match == null) return 0;
  final number = double.tryParse(match.group(1) ?? '') ?? 0;
  final suffix = match.group(2) ?? '';
  final multiplier = switch (suffix) {
    'k' || 'тыс' => 1000,
    'm' || 'млн' => 1000000,
    'b' || 'млрд' => 1000000000,
    _ => 1,
  };
  return (number * multiplier).round();
}
