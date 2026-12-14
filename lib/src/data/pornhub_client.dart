import 'dart:convert';
import 'dart:isolate';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../core/error_sanitizer.dart';
import '../core/site_profile.dart';
import 'catalog_filters.dart';
import 'models.dart';
import 'network/site_http_session.dart';
import 'parsers/catalog_page_parser.dart';
import 'parsers/creator_page_parser.dart';
import 'parsers/html_parsing_utils.dart';
import 'parsers/media_definition_parser.dart';
import 'parsers/photo_page_parser.dart';
import 'parsers/shorts_page_parser.dart';
import 'parsers/video_card_parser.dart';
import 'parsers/video_page_parser.dart';
import 'pornhub_exception.dart';

export 'network/site_http_session.dart' show NetworkLogWriter;
export 'pornhub_exception.dart' show PornhubClientException;

void _discardNetworkLog(String _) {}

final _trailingOnePattern = RegExp(r'-1$');
final _categoryWordSeparator = RegExp(r'[-_]+');
final _asciiTagPrefixPattern = RegExp(r'^[a-z0-9]$');
final _whitespaceSplit = RegExp(r'\s+');

class PornhubClient {
  PornhubClient({http.Client? httpClient, NetworkLogWriter? networkLog})
    : _networkLog = networkLog ?? _discardNetworkLog,
      _session = SiteHttpSession(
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
  static const _creatorVideoSelector =
      'li[data-video-vkey], article[data-video-vkey], div[data-video-vkey]';

  final NetworkLogWriter _networkLog;
  final SiteHttpSession _session;
  final _officialCatalogCache = <String, _CachedVideoPage>{};
  static const _catalogCacheLimit = 48;
  static const _tagListCacheLimit = 6;
  static const _embeddedShortsCacheLimit = 40;
  static const _relatedTagsCacheLimit = 32;

  final _categoryIds = <String, int>{};
  final _categorySlugsById = <int, String>{};
  List<String>? _cachedCategories;
  Future<List<String>>? _categoriesInFlight;

  /// Category routes known to have no browse page of their own.
  final _categoriesViaSearch = <String>{};

  /// Category IDs confirmed to work with `/video/search`'s `filter_category`.
  final _supportedSearchCategoryIds = <int>{};

  /// LRU cache of per-letter tag directories (ASCII a-z / 0-9).
  final _tagListCache = <String, List<String>>{};

  /// Embedded stream details captured directly from `/shorties` pages.
  final _embeddedShortsCache = <String, VideoDetails>{};

  /// Embedded shorties found on a creator's `/videos` page when the profile
  /// root doesn't expose a separate shorties route.
  final _creatorEmbeddedShorts = <String, List<VideoSummary>>{};

  /// Contextual related search/tag chips parsed from official catalog HTML.
  final _relatedTagsCache = <String, List<String>>{};

  /// Drops cached catalog pages so an explicit refresh hits the site.
  void clearCatalogCache() {
    _officialCatalogCache.clear();
    _categoriesViaSearch.clear();
    _embeddedShortsCache.clear();
    _creatorEmbeddedShorts.clear();
    _cachedCategories = null;
    _relatedTagsCache.clear();
  }

  Map<String, String> playerHeaders(String pageUrl) {
    final cookies = _session.cookieHeader;
    return {
      ...SiteProfile.playerHeaders(pageUrl),
      if (cookies.isNotEmpty) 'Cookie': cookies,
    };
  }

  /// Contextual related tags from the most recently loaded official search or
  /// browse page matching [filters].
  List<String> relatedTagsFor(CatalogFilters filters) {
    final key = _relatedTagsKey(
      query: filters.tags.join(' '),
      category: filters.category,
    );
    return _relatedTagsCache[key] ?? const [];
  }

  List<String> relatedTagsForQuery(String query, {String? category}) {
    final key = _relatedTagsKey(query: query, category: category);
    return _relatedTagsCache[key] ??
        (category != null
            ? _relatedTagsCache[_relatedTagsKey(query: query)]
            : null) ??
        const [];
  }

  Future<List<VideoSummary>> fetchVideos({
    int page = 1,
    String? query,
    String? category,
    CatalogOrder order = CatalogOrder.featured,
    String? period,
  }) async {
    return _fetchCatalogInternal(
      page: page,
      query: query,
      category: category,
      order: order,
      period: period,
    );
  }

  /// Fetches browse/home or search results with full original-site filters
  /// (period, production, duration, HD, excluded category).
  Future<List<VideoSummary>> fetchCatalog({
    required CatalogFilters filters,
    int page = 1,
    String? query,
  }) async {
    final normalizedQuery = query?.trim() ?? '';
    final effectiveQuery = normalizedQuery.isNotEmpty
        ? normalizedQuery
        : filters.tags.join(' ');
    if (!filters.hasAdvancedFilters && filters.period == null) {
      return fetchVideos(
        page: page,
        query: effectiveQuery.isEmpty ? null : effectiveQuery,
        category: filters.category,
        order: filters.order,
      );
    }
    return _fetchCatalogInternal(
      page: page,
      query: effectiveQuery.isEmpty ? null : effectiveQuery,
      category: filters.category,
      order: filters.order,
      period: filters.period?.apiValue,
      production: filters.production,
      minDuration: filters.minDuration,
      maxDuration: filters.maxDuration,
      hdOnly: filters.hdOnly,
      excludedCategory: filters.excludedCategory,
    );
  }

  Future<List<VideoSummary>> _fetchCatalogInternal({
    int page = 1,
    String? query,
    String? category,
    CatalogOrder order = CatalogOrder.featured,
    String? period,
    CatalogProduction production = CatalogProduction.all,
    int? minDuration,
    int? maxDuration,
    bool hdOnly = false,
    String? excludedCategory,
  }) async {
    final normalizedQuery = query?.trim() ?? '';
    final normalizedCategory = category?.trim() ?? '';
    final hasQuery = normalizedQuery.isNotEmpty;
    final hasCategory = normalizedCategory.isNotEmpty;
    final effectivePeriod = period ?? order.period;
    final hasExtraFilters =
        production != CatalogProduction.all ||
        minDuration != null ||
        maxDuration != null ||
        hdOnly ||
        (excludedCategory?.trim().isNotEmpty ?? false);

    final excludedCategoryId =
        excludedCategory != null && excludedCategory.trim().isNotEmpty
        ? (await _resolveCategoryRoute(excludedCategory))?.id
        : null;

    final isUnfilteredFeatured =
        order == CatalogOrder.featured &&
        !hasQuery &&
        !hasCategory &&
        !hasExtraFilters;
    if (isUnfilteredFeatured) {
      return _fetchHomepageVideos(page);
    }

    if (!hasQuery && !hasCategory) {
      return _fetchOfficialBrowseVideos(
        page,
        order: order,
        period: effectivePeriod,
        production: production,
        minDuration: minDuration,
        maxDuration: maxDuration,
        hdOnly: hdOnly,
        excludedCategoryId: excludedCategoryId,
      );
    }
    if (hasQuery) {
      final route = hasCategory
          ? await _resolveCategoryRoute(normalizedCategory)
          : null;
      if (!hasCategory || route != null) {
        return _fetchOfficialSearchVideos(
          page,
          query: normalizedQuery,
          order: order,
          period: effectivePeriod,
          categoryRoute: route,
          production: production,
          minDuration: minDuration,
          maxDuration: maxDuration,
          hdOnly: hdOnly,
          excludedCategoryId: excludedCategoryId,
          relatedTagsKey: _relatedTagsKey(
            query: normalizedQuery,
            category: hasCategory ? normalizedCategory : null,
          ),
        );
      }
    }
    if (hasCategory && !hasQuery) {
      final categoryRoute = await _resolveCategoryRoute(normalizedCategory);
      if (categoryRoute != null) {
        return _fetchOfficialCategoryVideos(
          page,
          route: categoryRoute,
          order: order,
          period: effectivePeriod,
          production: production,
          minDuration: minDuration,
          maxDuration: maxDuration,
          hdOnly: hdOnly,
          excludedCategoryId: excludedCategoryId,
          relatedTagsKey: _relatedTagsKey(category: normalizedCategory),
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
    final http.Response response;
    try {
      response = await _get(uri, headers: _documentHeaders);
    } on PornhubClientException catch (error) {
      if (page > 1 && error.statusCode == 404) return const [];
      rethrow;
    }
    final videos = await _parseOffThread(
      _parseHomepageCards,
      response.body,
      null,
    );
    if (videos.isEmpty) {
      if (page > 1) return const [];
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
    CatalogProduction production = CatalogProduction.all,
    int? minDuration,
    int? maxDuration,
    bool hdOnly = false,
    int? excludedCategoryId,
  }) {
    final uri = Uri.https(SiteProfile.host, '/video', {
      ..._officialOrderParameters(order, period: period),
      ..._officialExtraFilterParameters(
        production: production,
        minDuration: minDuration,
        maxDuration: maxDuration,
        hdOnly: hdOnly,
        excludedCategoryId: excludedCategoryId,
      ),
      if (page > 1) 'page': '$page',
    });
    return _fetchOfficialCatalog(
      uri,
      selector: CatalogPageParser.browseVideoSelector,
      context: 'browse',
      page: page,
      currentCategory: hdOnly ? 'hd-porn' : null,
    );
  }

  Future<List<VideoSummary>> _fetchOfficialSearchVideos(
    int page, {
    required String query,
    required CatalogOrder order,
    String? period,
    _CategoryRoute? categoryRoute,
    CatalogProduction production = CatalogProduction.all,
    int? minDuration,
    int? maxDuration,
    bool hdOnly = false,
    int? excludedCategoryId,
    String? relatedTagsKey,
    bool forceIncludeCategoryWords = false,
  }) async {
    final route = categoryRoute;
    final isGayRoute = route?.isGay == true;
    final isLesbianSegmented = route?.isLesbianSegmented == true;
    final isSegmented = isGayRoute || isLesbianSegmented;
    final isKnownSearchOnly =
        route != null &&
        (_categoriesViaSearch.contains(route.key) ||
            (_supportedSearchCategoryIds.isNotEmpty &&
                !_supportedSearchCategoryIds.contains(route.id)));
    final includeCategoryWords =
        route != null &&
        route.name.isNotEmpty &&
        route.slug != 'gay' &&
        (forceIncludeCategoryWords || isSegmented || isKnownSearchOnly);
    final effectiveQuery = includeCategoryWords
        ? _combineSearchTerms([route.name, query])
        : query;

    final parameters = <String, String>{
      'search': effectiveQuery,
      ..._officialOrderParameters(order, search: true, period: period),
      ..._officialExtraFilterParameters(
        production: production,
        minDuration: minDuration,
        maxDuration: maxDuration,
        hdOnly: hdOnly,
        excludedCategoryId: excludedCategoryId,
      ),
      if (page > 1) 'page': '$page',
    };

    if (route != null) {
      if (isGayRoute) {
        // `/gay/video/search` scopes results strictly to the gay catalog;
        // passing `segment=gay` on `/video/search` leaks straight videos.
      } else if (isLesbianSegmented) {
        // On /video/search, passing both `filter_category=<base>` and
        // `segment=lesbian` causes Pornhub to discard `<base>`. Keeping the
        // base words in `search=` and filtering by the lesbian category (27)
        // preserves both constraints.
        final lesbianId = _categoryIds['lesbian'] ?? 27;
        parameters['filter_category'] = '$lesbianId';
      } else {
        parameters['filter_category'] = '${route.id}';
      }
    }

    final searchPath = isGayRoute ? '/gay/video/search' : '/video/search';
    final uri = Uri.https(SiteProfile.host, searchPath, parameters);
    var detectedUnsupportedFilter = false;
    final videos = await _fetchOfficialCatalog(
      uri,
      selector: CatalogPageParser.searchVideoSelector,
      context: 'search',
      page: page,
      relatedTagsKey: relatedTagsKey,
      onSupportedSearchCategories: (supportedIds) {
        if (supportedIds.isEmpty) return;
        _supportedSearchCategoryIds.addAll(supportedIds);
        if (route != null &&
            !isSegmented &&
            !includeCategoryWords &&
            !supportedIds.contains(route.id)) {
          _categoriesViaSearch.add(route.key);
          detectedUnsupportedFilter = true;
        }
      },
    );
    if (detectedUnsupportedFilter && route != null && route.name.isNotEmpty) {
      _record('CATALOG search_filter_ignored id=${route.id} requery=1');
      return _fetchOfficialSearchVideos(
        page,
        query: query,
        order: order,
        period: period,
        categoryRoute: route,
        production: production,
        minDuration: minDuration,
        maxDuration: maxDuration,
        hdOnly: hdOnly,
        excludedCategoryId: excludedCategoryId,
        relatedTagsKey: relatedTagsKey,
        forceIncludeCategoryWords: true,
      );
    }
    return videos;
  }

  Future<List<VideoSummary>> _fetchOfficialCategoryVideos(
    int page, {
    required _CategoryRoute route,
    required CatalogOrder order,
    String? period,
    CatalogProduction production = CatalogProduction.all,
    int? minDuration,
    int? maxDuration,
    bool hdOnly = false,
    int? excludedCategoryId,
    String? relatedTagsKey,
  }) async {
    // About a third of the directory has no browse page: lesbian-only and
    // newer categories answer 404, others redirect to a search whose next
    // pages 404. The site's own answer for those is a search by name.
    if (_categoriesViaSearch.contains(route.key)) {
      return _fetchCategoryViaSearch(
        page,
        route: route,
        order: order,
        period: period,
        production: production,
        minDuration: minDuration,
        maxDuration: maxDuration,
        hdOnly: hdOnly,
        excludedCategoryId: excludedCategoryId,
        relatedTagsKey: relatedTagsKey,
      );
    }
    if (route.isLesbianSegmented &&
        (route.baseSlug == null || route.baseSlug!.isEmpty)) {
      _categoriesViaSearch.add(route.key);
      return _fetchCategoryViaSearch(
        page,
        route: route,
        order: order,
        period: period,
        production: production,
        minDuration: minDuration,
        maxDuration: maxDuration,
        hdOnly: hdOnly,
        excludedCategoryId: excludedCategoryId,
        relatedTagsKey: relatedTagsKey,
      );
    }
    final queryParams = <String, String>{
      ..._officialOrderParameters(order, period: period),
      ..._officialExtraFilterParameters(
        production: production,
        minDuration: minDuration,
        maxDuration: maxDuration,
        hdOnly: hdOnly,
        excludedCategoryId: excludedCategoryId,
      ),
      if (page > 1) 'page': '$page',
    };
    final Uri uri;
    if (route.slug == 'gay') {
      uri = Uri.https(
        SiteProfile.host,
        '/gay/video',
        queryParams.isEmpty ? null : queryParams,
      );
    } else if (route.isGay) {
      uri = Uri.https(SiteProfile.host, '/gay/video', {
        'c': '${route.id}',
        ...queryParams,
      });
    } else if (route.isLesbianSegmented &&
        route.baseSlug != null &&
        route.baseSlug!.isNotEmpty) {
      // Live Pornhub ignores `segment=lesbian` on `/video?c=...`, whereas
      // `/video/incategories/<baseSlug>/lesbian` returns genuine lesbian items.
      uri = Uri.https(
        SiteProfile.host,
        '/video/incategories/${route.baseSlug}/lesbian',
        queryParams.isEmpty ? null : queryParams,
      );
    } else {
      uri = Uri.https(SiteProfile.host, '/video', {
        'c': '${route.id}',
        ...queryParams,
      });
    }
    try {
      return await _fetchOfficialCatalog(
        uri,
        selector: CatalogPageParser.browseVideoSelector,
        context: 'category',
        page: page,
        relatedTagsKey: relatedTagsKey,
        currentCategory: route.slug,
        onRedirectedToSearch: () => _categoriesViaSearch.add(route.key),
      );
    } on PornhubClientException catch (error) {
      final noBrowsePage =
          error.statusCode == 404 ||
          (page == 1 && error.statusCode == null && !error.offline);
      if (!noBrowsePage || route.name.isEmpty) rethrow;
      _record('CATALOG category_via_search id=${route.id}');
      _categoriesViaSearch.add(route.key);
      return _fetchCategoryViaSearch(
        page,
        route: route,
        order: order,
        period: period,
        production: production,
        minDuration: minDuration,
        maxDuration: maxDuration,
        hdOnly: hdOnly,
        excludedCategoryId: excludedCategoryId,
        relatedTagsKey: relatedTagsKey,
      );
    }
  }

  Future<List<VideoSummary>> _fetchCategoryViaSearch(
    int page, {
    required _CategoryRoute route,
    required CatalogOrder order,
    String? period,
    CatalogProduction production = CatalogProduction.all,
    int? minDuration,
    int? maxDuration,
    bool hdOnly = false,
    int? excludedCategoryId,
    String? relatedTagsKey,
  }) => _fetchOfficialSearchVideos(
    page,
    query: route.name,
    order: order,
    period: period,
    categoryRoute: route,
    production: production,
    minDuration: minDuration,
    maxDuration: maxDuration,
    hdOnly: hdOnly,
    excludedCategoryId: excludedCategoryId,
    relatedTagsKey: relatedTagsKey,
    forceIncludeCategoryWords: true,
  );

  Future<List<VideoSummary>> _fetchOfficialCatalog(
    Uri uri, {
    required String selector,
    required String context,
    required int page,
    String? relatedTagsKey,
    String? currentCategory,
    void Function()? onRedirectedToSearch,
    void Function(Set<int> supportedIds)? onSupportedSearchCategories,
  }) async {
    final cacheKey = uri.toString();
    final cached = _officialCatalogCache.remove(cacheKey);
    if (cached != null &&
        DateTime.now().difference(cached.loadedAt) <
            const Duration(minutes: 5)) {
      _officialCatalogCache[cacheKey] = cached;
      if (relatedTagsKey != null && cached.relatedTags.isNotEmpty) {
        _rememberRelatedTags(relatedTagsKey, cached.relatedTags);
      }
      _record(
        'CATALOG $context cache_hit page=$page items=${cached.videos.length}',
      );
      return cached.videos;
    }

    final http.Response response;
    try {
      response = await _get(uri, headers: _documentHeaders);
    } on PornhubClientException catch (error) {
      // Past the last page the site answers 404: that is the end of the list.
      // Live zero-result searches also answer HTTP 404 even on page 1.
      if (error.statusCode == 404 && (page > 1 || context == 'search')) {
        if (context == 'search' && page == 1) {
          _cacheCatalogPage(cacheKey, const [], const []);
        }
        return const [];
      }
      rethrow;
    }
    final parsed = await _parseOffThread(_parseCatalogPage, response.body, (
      selector: selector,
      search: context == 'search',
      currentCategory: currentCategory,
    ));
    if (parsed.supportedSearchCategoryIds.isNotEmpty) {
      onSupportedSearchCategories?.call(parsed.supportedSearchCategoryIds);
    }
    if (relatedTagsKey != null && parsed.relatedTags.isNotEmpty) {
      _rememberRelatedTags(relatedTagsKey, parsed.relatedTags);
    }
    // A browse URL the site redirected to its search page: page 1 reads fine
    // from the search layout, but further browse pages would 404.
    if (parsed.redirectedToSearch) onRedirectedToSearch?.call();
    if (parsed.videos.isEmpty) {
      if (page > 1) return const [];
      if (parsed.emptySearch) {
        const List<VideoSummary> empty = [];
        _cacheCatalogPage(cacheKey, empty, parsed.relatedTags);
        return empty;
      }
      throw PornhubClientException(
        context == 'search'
            ? 'Поиск не вернул доступных роликов.'
            : 'Не удалось прочитать каталог сайта.',
      );
    }

    final result = List<VideoSummary>.unmodifiable(parsed.videos);
    _cacheCatalogPage(cacheKey, result, parsed.relatedTags);
    _record(
      'CATALOG $context source=official page=$page items=${result.length}',
    );
    return result;
  }

  void _cacheCatalogPage(
    String key,
    List<VideoSummary> videos,
    List<String> relatedTags,
  ) {
    _officialCatalogCache[key] = _CachedVideoPage(
      DateTime.now(),
      videos,
      relatedTags,
    );
    while (_officialCatalogCache.length > _catalogCacheLimit) {
      _officialCatalogCache.remove(_officialCatalogCache.keys.first);
    }
  }

  void _rememberRelatedTags(String key, List<String> tags) {
    _relatedTagsCache.remove(key);
    _relatedTagsCache[key] = tags;
    while (_relatedTagsCache.length > _relatedTagsCacheLimit) {
      _relatedTagsCache.remove(_relatedTagsCache.keys.first);
    }
  }

  List<VideoSummary> parseHomepage(String source) =>
      _parseHomepageCards(source, null);

  Future<_CategoryRoute?> _resolveCategoryRoute(String category) async {
    category = category.trim().toLowerCase();
    if (_categoryIds.isEmpty) {
      try {
        await fetchCategories();
      } catch (error) {
        _record('CATALOG category_map_failure error=${sanitizeError(error)}');
        return null;
      }
    }

    if (category == 'gay') {
      final id = _categoryIds['gay'];
      if (id != null) {
        return _CategoryRoute(id, slug: 'gay', segment: 'gay', name: 'gay');
      }
    }

    if (category.endsWith('-gay') && category.length > 4) {
      final base = category.substring(0, category.length - 4);
      // Look up the dedicated `*-gay` category ID first before stripping `-gay`:
      // Pornhub exposes dedicated IDs for gay subcategories on `/gay/video?c=`.
      final gayId = _categoryIds[category] ?? _categoryIds[base];
      if (gayId != null) {
        return _CategoryRoute(
          gayId,
          slug: category,
          segment: 'gay',
          baseSlug: base,
          name: _categorySearchWords(base),
        );
      }
    }

    if (category.endsWith('-lesbian') && category.length > 8) {
      final base = category.substring(0, category.length - 8);
      final baseId = _categoryIds[base];
      final ownId = _categoryIds[category];
      final resolvedId = baseId ?? ownId;
      if (resolvedId != null) {
        return _CategoryRoute(
          resolvedId,
          slug: category,
          segment: 'lesbian',
          baseSlug: baseId != null ? base : null,
          name: _categorySearchWords(base),
        );
      }
    }

    final id = _categoryIds[category];
    return id == null
        ? null
        : _CategoryRoute(
            id,
            slug: category,
            name: _categorySearchWords(category),
          );
  }

  Future<List<String>> fetchTags({String prefix = ''}) async {
    final normalized = prefix.trim().toLowerCase();
    if (normalized.isEmpty) return const [];
    final list = String.fromCharCode(normalized.runes.first);
    // Pornhub's tag directory only indexes ASCII a-z and 0-9.
    if (!_asciiTagPrefixPattern.hasMatch(list)) return const [];
    final cached = _tagListCache.remove(list);
    if (cached != null) {
      _tagListCache[list] = cached;
      return cached;
    }
    final uri = Uri.https(SiteProfile.host, '/webmasters/tags', {'list': list});
    final response = await _get(uri, headers: _jsonHeaders);
    // A single letter lists hundreds of thousands of tags (several MB):
    // decoding and sorting them on the UI isolate froze the screen.
    final result = await _parseOffThread(_parseTagList, response.body, null);
    _tagListCache[list] = result;
    while (_tagListCache.length > _tagListCacheLimit) {
      _tagListCache.remove(_tagListCache.keys.first);
    }
    return result;
  }

  Future<List<VideoSummary>> fetchTaggedVideos({
    required List<String> tags,
    int page = 1,
    CatalogOrder order = CatalogOrder.featured,
  }) async {
    final normalized = CatalogFilters.normalizeTags(tags);
    if (normalized.isEmpty) return const [];

    return _fetchOfficialSearchVideos(
      page,
      query: normalized.join(' '),
      order: order,
      period: order.period,
      relatedTagsKey: _relatedTagsKey(query: normalized.join(' ')),
    );
  }

  Future<List<VideoSummary>> fetchFilteredVideos({
    required CatalogFilters filters,
    int page = 1,
  }) async {
    if (filters.isEmpty) return const [];
    if (!filters.hasAdvancedFilters && filters.period == null) {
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
      );
    }
    return _fetchCatalogInternal(
      page: page,
      category: filters.category,
      query: filters.tags.isEmpty ? null : filters.tags.join(' '),
      order: filters.order,
      period: filters.period?.apiValue,
      production: filters.production,
      minDuration: filters.minDuration,
      maxDuration: filters.maxDuration,
      hdOnly: filters.hdOnly,
      excludedCategory: filters.excludedCategory,
    );
  }

  Future<List<VideoSummary>> fetchShorts({int page = 1}) async {
    final uri = Uri.https(
      SiteProfile.host,
      '/shorties',
      page > 1 ? {'page': '$page'} : null,
    );
    final response = await _get(uri, headers: _documentHeaders);
    final (shape, feed) = await _parseOffThread(
      _parseShortsFeedWithShape,
      response.body,
      null,
    );
    _record(shape);
    _record(
      'SHORTS page=$page items=${feed.videos.length} '
      'embedded_details=${feed.embeddedDetails.length}',
    );
    for (final entry in feed.embeddedDetails.entries) {
      _rememberEmbeddedShort(entry.key, entry.value);
    }
    if (page == 1 && feed.videos.isEmpty) {
      throw const PornhubClientException(
        'Не удалось прочитать ленту Shorts сайта.',
      );
    }
    return feed.videos;
  }

  void _rememberEmbeddedShort(String id, VideoDetails details) {
    _embeddedShortsCache.remove(id);
    _embeddedShortsCache[id] = details;
    while (_embeddedShortsCache.length > _embeddedShortsCacheLimit) {
      _embeddedShortsCache.remove(_embeddedShortsCache.keys.first);
    }
  }

  List<VideoSummary> parseShortsPage(String source) {
    final cardVideos = VideoCardParser.parse(source, _creatorVideoSelector);
    return ShortsPageParser.parse(source, cardVideos: cardVideos);
  }

  Future<CreatorProfile> fetchCreatorProfile(CreatorSummary creator) async {
    final uri = Uri.tryParse(creator.pageUrl);
    if (uri == null || !creator.canOpen) {
      throw const PornhubClientException('Ссылка на автора недоступна.');
    }
    final response = await _get(uri, headers: _documentHeaders);
    final profile = await _parseOffThread(
      _parseCreator,
      response.body,
      creator,
    );
    _record(
      'CREATOR profile kind=${profile.creator.kind} '
      'photos=${profile.photosUrl != null} shorts=${profile.shortsUrl != null}',
    );
    return profile;
  }

  CreatorProfile parseCreatorProfile(CreatorSummary seed, String source) =>
      CreatorPageParser.parse(seed, source);

  Future<List<VideoSummary>> fetchCreatorVideos(
    CreatorProfile profile, {
    int page = 1,
    CatalogOrder order = CatalogOrder.newest,
  }) {
    var route = profile.videosUrl;
    Map<String, String>? extraQuery;
    final isChannel = profile.creator.kind == 'channel';
    if (isChannel) {
      final needsVideosPath = page > 1 || order != CatalogOrder.newest;
      if (needsVideosPath) {
        final parsed = Uri.tryParse(route);
        if (parsed != null && !parsed.path.endsWith('/videos')) {
          final cleanPath = parsed.path.endsWith('/')
              ? parsed.path.substring(0, parsed.path.length - 1)
              : parsed.path;
          route = parsed.replace(path: '$cleanPath/videos').toString();
        }
      }
      extraQuery = switch (order) {
        CatalogOrder.mostViewed => const {'o': 'vi'},
        CatalogOrder.topRated => const {'o': 'ra'},
        _ => null,
      };
    } else {
      extraQuery = switch (order) {
        CatalogOrder.mostViewed => const {'o': 'mv'},
        CatalogOrder.topRated => const {'o': 'tr'},
        _ => null,
      };
    }
    return _fetchCreatorVideoSection(
      route,
      page,
      'videos',
      creator: profile.creator,
      extraQuery: extraQuery,
      captureEmbeddedShorts: page == 1 && order == CatalogOrder.newest,
    );
  }

  List<VideoSummary> embeddedShortsFor(String creatorPageUrl) =>
      _creatorEmbeddedShorts[creatorPageUrl] ?? const [];

  Future<List<VideoSummary>> fetchCreatorShorts(
    CreatorProfile profile, {
    int page = 1,
  }) async {
    final route = profile.shortsUrl;
    final embedded = profile.embeddedShorts.isNotEmpty
        ? profile.embeddedShorts
        : (_creatorEmbeddedShorts[profile.creator.pageUrl] ?? const []);
    if (route == null || route.endsWith('#shorties')) {
      return page == 1 ? embedded : const [];
    }
    try {
      final videos = await _fetchCreatorVideoSection(
        route,
        page,
        'shorts',
        creator: profile.creator,
      );
      if (videos.isEmpty && page == 1 && embedded.isNotEmpty) {
        return embedded;
      }
      return videos;
    } on PornhubClientException catch (error) {
      if (page == 1 && error.statusCode == 404 && embedded.isNotEmpty) {
        return embedded;
      }
      rethrow;
    }
  }

  Future<List<VideoSummary>> _fetchCreatorVideoSection(
    String route,
    int page,
    String context, {
    required CreatorSummary creator,
    Map<String, String>? extraQuery,
    bool captureEmbeddedShorts = false,
  }) async {
    final uri = pageUri(route, page, extraQuery: extraQuery);
    final http.Response response;
    try {
      response = await _get(uri, headers: _documentHeaders);
    } on PornhubClientException catch (error) {
      if (page > 1 && error.statusCode == 404) return const [];
      rethrow;
    }
    final List<VideoSummary> videos;
    if (context == 'shorts') {
      final (_, feed) = await _parseOffThread(
        _parseShortsFeedWithShape,
        response.body,
        null,
      );
      for (final entry in feed.embeddedDetails.entries) {
        _rememberEmbeddedShort(entry.key, entry.value);
      }
      videos = feed.videos;
    } else {
      final parsed = await _parseOffThread(
        _parseCreatorVideosAndShorts,
        response.body,
        captureEmbeddedShorts,
      );
      videos = parsed.videos;
      if (captureEmbeddedShorts && parsed.embeddedShorts.isNotEmpty) {
        _creatorEmbeddedShorts[creator.pageUrl] = parsed.embeddedShorts
            .map(
              (video) => video.creator == null
                  ? video.copyWith(creator: creator)
                  : video,
            )
            .toList(growable: false);
      }
    }
    _record('CREATOR $context page=$page items=${videos.length}');
    return videos
        .map(
          (video) =>
              video.creator == null ? video.copyWith(creator: creator) : video,
        )
        .toList(growable: false);
  }

  Future<List<PhotoAlbumSummary>> fetchCreatorPhotoAlbums(
    CreatorProfile profile, {
    int page = 1,
  }) async {
    final route = profile.photosUrl;
    if (route == null) return const [];
    final uri = pageUri(route, page);
    final http.Response response;
    try {
      response = await _get(
        uri,
        headers: _photoDocumentHeaders,
        captureSessionCookies: false,
      );
    } on PornhubClientException catch (error) {
      if (page > 1 && error.statusCode == 404) return const [];
      rethrow;
    }
    final albums = await _parseOffThread(
      _parseAlbums,
      response.body,
      uri.toString(),
    );
    _record('CREATOR photos page=$page albums=${albums.length}');
    return albums;
  }

  List<PhotoAlbumSummary> parsePhotoAlbums(
    String source, {
    String fallbackPageUrl = '',
  }) => PhotoPageParser.parseAlbums(source, fallbackPageUrl: fallbackPageUrl);

  Future<List<PhotoItem>> fetchAlbumPhotos(
    PhotoAlbumSummary album, {
    int page = 1,
  }) async {
    final http.Response response;
    try {
      response = await _get(
        pageUri(album.pageUrl, page),
        headers: _photoDocumentHeaders,
        captureSessionCookies: false,
      );
    } on PornhubClientException catch (error) {
      if (page > 1 && error.statusCode == 404) return const [];
      rethrow;
    }
    final (shape, photos) = await _parseOffThread(
      _parsePhotosWithShape,
      response.body,
      album.id,
    );
    _record(shape);
    _record('ALBUM id=${album.id} page=$page photos=${photos.length}');
    return photos;
  }

  List<PhotoItem> parseAlbumPhotos(String source) =>
      PhotoPageParser.parsePhotos(source);

  Future<PhotoItem> fetchPhotoDetails(PhotoItem photo) async {
    final uri = Uri.tryParse(photo.pageUrl);
    if (uri == null) return photo;
    final response = await _get(
      uri,
      headers: _photoDocumentHeaders,
      captureSessionCookies: false,
    );
    final imageUrl = await _parseOffThread(
      _parseFullImage,
      response.body,
      photo.imageUrl,
    );
    return PhotoItem(
      id: photo.id,
      title: photo.title,
      pageUrl: photo.pageUrl,
      imageUrl: imageUrl,
      thumbnailUrl: photo.thumbnailUrl,
    );
  }

  Future<List<String>> fetchCategories() {
    final cached = _cachedCategories;
    if (cached != null) return Future<List<String>>.value(cached);
    return _categoriesInFlight ??= _loadCategories().whenComplete(
      () => _categoriesInFlight = null,
    );
  }

  Future<List<String>> _loadCategories() async {
    final uri = Uri.https(SiteProfile.host, '/webmasters/categories');
    final response = await _get(uri, headers: _jsonHeaders);
    final decoded = _decodeMap(response.body, context: 'категории');
    final rawCategories = decoded['categories'];
    if (rawCategories is! List) return const [];

    final categoryNames = <String>{};
    final nextIds = <String, int>{};
    final nextSlugsById = <int, String>{};
    for (final item in rawCategories.whereType<Map>()) {
      final name = item['category']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      categoryNames.add(name);
      final id = parseInt(item['id']);
      if (id != null && id > 0) {
        final lower = name.toLowerCase();
        nextIds[lower] = id;
        nextSlugsById.putIfAbsent(id, () => name);
      }
    }
    // Atomic swap so concurrent readers never observe an emptied map.
    _categoryIds
      ..clear()
      ..addAll(nextIds);
    _categorySlugsById
      ..clear()
      ..addAll(nextSlugsById);

    final categories = categoryNames.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final result = List<String>.unmodifiable(categories);
    _cachedCategories = result;
    return result;
  }

  Future<VideoSummary> refreshSummary(String videoId) => _fetchSummary(videoId);

  Future<VideoSummary> _fetchSummary(
    String videoId, {
    bool quick = false,
  }) async {
    final uri = Uri.https(SiteProfile.host, '/webmasters/video_by_id', {
      'id': videoId,
      'thumbsize': 'large_hd',
    });
    final response = quick
        ? await _session.get(
            uri,
            headers: _jsonHeaders,
            retry: false,
            timeout: const Duration(seconds: 8),
          )
        : await _get(uri, headers: _jsonHeaders);
    final decoded = _decodeMap(response.body, context: 'ролик');
    final rawVideo = decoded['video'];
    if (rawVideo is! Map) {
      throw const PornhubClientException('Ролик больше недоступен.');
    }
    return VideoSummary.fromWebmastersJson(Map<String, dynamic>.from(rawVideo));
  }

  /// Evicts any cached embedded details for [videoId] so the next
  /// [fetchShortDetails] call fetches fresh stream URLs from the site.
  void evictShortDetailsCache(String videoId) {
    _embeddedShortsCache.remove(videoId);
  }

  Future<VideoDetails> fetchVideoDetails(VideoSummary summary) =>
      _fetchVideoDetailsInternal(summary, includeRemoteStreams: false);

  /// Refreshes [summary] from the site and also resolves any `remote: true`
  /// (`/video/get_media`) MP4 fallback streams alongside HLS.
  Future<VideoDetails> refreshVideoDetailsWithFallback(VideoSummary summary) =>
      _fetchVideoDetailsInternal(summary, includeRemoteStreams: true);

  Future<VideoDetails> _fetchVideoDetailsInternal(
    VideoSummary summary, {
    required bool includeRemoteStreams,
  }) async {
    final pageUri = Uri.tryParse(summary.pageUrl);
    if (pageUri == null) {
      throw const PornhubClientException('Некорректная ссылка на ролик.');
    }
    final http.Response response;
    try {
      response = await _get(pageUri, headers: _documentHeaders);
    } on PornhubClientException catch (error) {
      if (error.statusCode == 404 || error.statusCode == 410) {
        throw PornhubClientException(
          'Этот ролик удалён или недоступен.',
          statusCode: error.statusCode,
        );
      }
      rethrow;
    }
    try {
      var details = await _parseOffThread(_parseVideoDetails, response.body, (
        summary: summary,
        categorySlugById: Map<int, String>.of(_categorySlugsById),
      ));
      if (details.remoteMediaUrls.isNotEmpty &&
          (details.streams.isEmpty || includeRemoteStreams)) {
        final remoteStreams = await _resolveRemoteMediaUrls(
          details.remoteMediaUrls,
          refererPageUrl: details.summary.pageUrl,
        );
        if (remoteStreams.isNotEmpty) {
          details = details.copyWith(
            streams: MediaDefinitionParser.deduplicateAndSort([
              ...details.streams,
              ...remoteStreams,
            ]),
          );
        }
      }
      if (details.streams.isEmpty) {
        throw const PornhubClientException(
          'Не удалось получить поток этого ролика. Возможно, он удалён или недоступен в вашем регионе.',
        );
      }
      _record(
        'VIDEO details id=${summary.id} streams='
        '${details.streams.map((stream) => '${stream.quality}/${stream.format}').join(',')} '
        'related=${details.relatedVideos.length}',
      );
      return details;
    } catch (error) {
      _record(
        'VIDEO parse_error id=${summary.id} error=${sanitizeError(error)}',
      );
      rethrow;
    }
  }

  /// Resolves `remote: true` (`/video/get_media?...`) URLs on demand, e.g. as
  /// progressive MP4 fallback when all HLS edges fail playback.
  Future<List<VideoStream>> resolveRemoteMediaStreams(
    VideoDetails details,
  ) async {
    if (details.remoteMediaUrls.isEmpty) return const [];
    return _resolveRemoteMediaUrls(
      details.remoteMediaUrls,
      refererPageUrl: details.summary.pageUrl,
    );
  }

  Future<List<VideoStream>> _resolveRemoteMediaUrls(
    List<String> urls, {
    required String refererPageUrl,
  }) async {
    final resolved = <VideoStream>[];
    final referer = SiteProfile.canonicalPageUrl(refererPageUrl);
    for (final rawUrl in urls) {
      final uri = Uri.tryParse(rawUrl);
      if (uri == null) continue;
      try {
        final response = await _get(
          uri,
          headers: {..._jsonHeaders, 'Referer': referer},
        );
        final parsed = MediaDefinitionParser.parseRemoteResponse(response.body);
        resolved.addAll(parsed);
        _record(
          'VIDEO remote_media streams='
          '${parsed.map((s) => '${s.quality}/${s.format}').join(',')}',
        );
      } catch (error) {
        _record('VIDEO remote_media_error error=${sanitizeError(error)}');
      }
    }
    return MediaDefinitionParser.deduplicateAndSort(resolved);
  }

  /// Shorts CDN tokens from `view_video.php` often land on dead `h*-h` edges (HTTP 410).
  /// The dedicated shortie page (or embedded `/shorties` payload) serves working
  /// `e*-h` / `*-m` HLS definitions instead.
  Future<VideoDetails> fetchShortDetails(VideoSummary summary) async {
    final cached = _embeddedShortsCache[summary.id];
    if (cached != null) {
      if (cached.streams.isNotEmpty) {
        _record(
          'VIDEO short_details_cache id=${summary.id} streams='
          '${cached.streams.map((s) => '${s.quality}/${s.format}').join(',')}',
        );
        return cached;
      }
      if (cached.remoteMediaUrls.isNotEmpty) {
        final remote = await _resolveRemoteMediaUrls(
          cached.remoteMediaUrls,
          refererPageUrl: cached.summary.pageUrl,
        );
        if (remote.isNotEmpty) {
          final updated = cached.copyWith(streams: remote);
          _rememberEmbeddedShort(summary.id, updated);
          return updated;
        }
      }
    }

    final shortieUri = Uri.https(SiteProfile.host, '/shorties/${summary.id}');
    try {
      final response = await _get(shortieUri, headers: _documentHeaders);
      var details = await _parseOffThread(
        _parseShortDetails,
        response.body,
        summary,
      );
      if (details.remoteMediaUrls.isNotEmpty && details.streams.isEmpty) {
        final remote = await _resolveRemoteMediaUrls(
          details.remoteMediaUrls,
          refererPageUrl: details.summary.pageUrl,
        );
        if (remote.isNotEmpty) {
          details = details.copyWith(
            streams: MediaDefinitionParser.deduplicateAndSort([
              ...details.streams,
              ...remote,
            ]),
          );
        }
      }
      if (details.streams.isEmpty) {
        throw const PornhubClientException(
          'Не удалось получить поток этого Shorts.',
        );
      }
      _rememberEmbeddedShort(summary.id, details);
      _record(
        'VIDEO short_details id=${summary.id} streams='
        '${details.streams.map((stream) => '${stream.quality}/${stream.format}').join(',')}',
      );
      return details;
    } catch (error) {
      // Without a connection the second page would fail the same way, only
      // after another full timeout.
      if (error is PornhubClientException && error.offline) rethrow;
      _record(
        'VIDEO short_details_fallback id=${summary.id} '
        'error=${sanitizeError(error)}',
      );
      final viewUrl = Uri.https(SiteProfile.host, '/view_video.php', {
        'viewkey': summary.id,
      }).toString();
      return fetchVideoDetails(summary.copyWith(pageUrl: viewUrl));
    }
  }

  VideoDetails parseShortDetails(VideoSummary summary, String source) =>
      ShortsPageParser.parseDetails(summary, source);

  Future<List<VideoSummary>> fetchRelated(VideoSummary summary) async {
    var source = summary;
    if (source.categories.isEmpty && source.tags.isEmpty) {
      // Catalog cards no longer carry metadata; one lookup for the open
      // video is enough to find its category.
      try {
        source = await refreshSummary(summary.id);
      } catch (error) {
        _record('RELATED metadata_failure error=${sanitizeError(error)}');
      }
    }
    final category = source.categories.isEmpty ? null : source.categories.first;
    final query = category == null && source.tags.isNotEmpty
        ? source.tags.first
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
      VideoPageParser.parse(
        summary,
        source,
        categorySlugById: _categorySlugsById,
      );

  String? extractFlashvarsJson(String source) =>
      VideoPageParser.extractFlashvarsJson(source);

  Future<http.Response> _get(
    Uri uri, {
    required Map<String, String> headers,
    bool captureSessionCookies = true,
  }) => _session.get(
    uri,
    headers: headers,
    captureSessionCookies: captureSessionCookies,
  );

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
  const _CachedVideoPage(this.loadedAt, this.videos, this.relatedTags);

  final DateTime loadedAt;
  final List<VideoSummary> videos;
  final List<String> relatedTags;
}

class _CategoryRoute {
  const _CategoryRoute(
    this.id, {
    required this.slug,
    this.segment,
    this.baseSlug,
    this.name = '',
  });

  final int id;
  final String slug;
  final String? segment;
  final String? baseSlug;

  /// Words to search for when the category has no browse page of its own.
  final String name;

  bool get isGay => slug == 'gay' || segment == 'gay';
  bool get isLesbianSegmented => segment == 'lesbian';

  String get key => segment == null ? '$id' : '$id/$segment';
}

/// "big-ass-1" → "big ass": the words the site itself searches for when it
/// redirects a category to its search page.
String _categorySearchWords(String slug) => slug
    .replaceFirst(_trailingOnePattern, '')
    .replaceAll(_categoryWordSeparator, ' ')
    .trim();

/// Combines search terms without repeating words already present (case-insensitive).
String _combineSearchTerms(Iterable<String> parts) {
  final seen = <String>{};
  final words = <String>[];
  for (final part in parts) {
    for (final token in part.trim().split(_whitespaceSplit)) {
      if (token.isEmpty) continue;
      if (seen.add(token.toLowerCase())) words.add(token);
    }
  }
  return words.join(' ');
}

String _relatedTagsKey({String? query, String? category}) =>
    '${(category ?? '').trim().toLowerCase()}|${(query ?? '').trim().toLowerCase()}';

/// Site pages are hundreds of kilobytes of HTML; parsing them on the UI
/// isolate drops frames, which is most visible on TV hardware. Small bodies
/// (error pages, test fixtures) are parsed inline, where an isolate costs more
/// than it saves.
const _inlineParseLimit = 64 * 1024;

/// Runs [parse] on a background isolate. [parse] must be a static or
/// top-level function: the closure built here captures only it and its
/// arguments, never a client instance with live sockets.
Future<R> _parseOffThread<A, R>(
  R Function(String source, A arg) parse,
  String source,
  A arg,
) {
  if (source.length < _inlineParseLimit) {
    return Future.sync(() => parse(source, arg));
  }
  return Isolate.run(() => parse(source, arg), debugName: 'html-parse');
}

List<String> _parseTagList(String source, Object? _) {
  Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    throw const PornhubClientException('Не удалось прочитать теги сайта.');
  }
  if (decoded is! Map) {
    throw const PornhubClientException('Не удалось прочитать теги сайта.');
  }
  final raw = <String>{};
  _collectTagNames(decoded['tags'] ?? decoded, raw);
  // Lowercased once here, so matching on the UI isolate allocates nothing.
  // The site's tags are lowercase but for ~0.2%, and stay unique that way;
  // its search ignores case.
  final result = {for (final tag in raw) tag.toLowerCase()}.toList()..sort();
  return List.unmodifiable(result);
}

List<VideoSummary> _parseHomepageCards(String source, Object? _) {
  final document = html_parser.parse(source);
  for (final chrome in document.querySelectorAll(
    'header, #header, .headerSubMenu, nav, footer, #footer, '
    'ul#hottestMenuSection, ul#recommMenuSection',
  )) {
    chrome.remove();
  }
  for (final selector in const [
    'ul.videoList.clearfix:not(.scrollable) > li[data-video-vkey]',
    'ul#singleFeedSection > li[data-video-vkey]',
    'li[data-video-vkey]',
  ]) {
    final parsed = VideoCardParser.parseDocument(document, selector);
    if (parsed.isNotEmpty) return parsed;
  }
  return const [];
}

({List<VideoSummary> videos, List<VideoSummary> embeddedShorts})
_parseCreatorVideosAndShorts(String source, bool captureShorts) => (
  videos: CreatorPageParser.parseVideos(source),
  embeddedShorts: captureShorts
      ? CreatorPageParser.parseEmbeddedShorts(source)
      : const [],
);

ParsedCatalogPage _parseCatalogPage(
  String source,
  ({String selector, bool search, String? currentCategory}) args,
) => CatalogPageParser.parse(
  source,
  selector: args.selector,
  search: args.search,
  currentCategory: args.currentCategory,
);

(String, ParsedShortsFeed) _parseShortsFeedWithShape(String source, Object? _) {
  final cardVideos = VideoCardParser.parse(
    source,
    PornhubClient._creatorVideoSelector,
  );
  return (
    ShortsPageParser.diagnosticShape(source),
    ShortsPageParser.parseFeed(source, cardVideos: cardVideos),
  );
}

CreatorProfile _parseCreator(String source, CreatorSummary seed) =>
    CreatorPageParser.parse(seed, source);

List<PhotoAlbumSummary> _parseAlbums(String source, String fallbackPageUrl) =>
    PhotoPageParser.parseAlbums(source, fallbackPageUrl: fallbackPageUrl);

(String, List<PhotoItem>) _parsePhotosWithShape(
  String source,
  String albumId,
) => (
  PhotoPageParser.diagnosticShape(source, albumId),
  PhotoPageParser.parsePhotos(source),
);

String _parseFullImage(String source, String fallback) =>
    PhotoPageParser.parseFullImageUrl(source, fallback: fallback);

VideoDetails _parseVideoDetails(
  String source,
  ({VideoSummary summary, Map<int, String> categorySlugById}) args,
) => VideoPageParser.parse(
  args.summary,
  source,
  categorySlugById: args.categorySlugById,
);

VideoDetails _parseShortDetails(String source, VideoSummary summary) =>
    ShortsPageParser.parseDetails(summary, source);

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
    final direct = firstText([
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

String _officialPeriodCode(String? period) => switch (period?.toLowerCase()) {
  'daily' || 'today' || 't' => 't',
  'weekly' || 'week' || 'w' => 'w',
  'monthly' || 'month' || 'm' => 'm',
  'yearly' || 'year' || 'y' => 'y',
  'alltime' || 'all' || 'a' => 'a',
  _ => 'm',
};

Map<String, String> _officialOrderParameters(
  CatalogOrder order, {
  bool search = false,
  String? period,
}) => switch (order) {
  CatalogOrder.featured => const {},
  CatalogOrder.hottest => search ? const {} : const {'o': 'ht'},
  CatalogOrder.newest => {'o': search ? 'mr' : 'cm'},
  CatalogOrder.mostViewed => {
    'o': 'mv',
    if (period != null && period.isNotEmpty) 't': _officialPeriodCode(period),
  },
  CatalogOrder.topRated => {'o': 'tr', 't': _officialPeriodCode(period)},
  CatalogOrder.longest => const {'o': 'lg'},
};

Map<String, String> _officialExtraFilterParameters({
  CatalogProduction production = CatalogProduction.all,
  int? minDuration,
  int? maxDuration,
  bool hdOnly = false,
  int? excludedCategoryId,
}) => {
  if (production != CatalogProduction.all) 'p': production.siteCode,
  if (minDuration != null && minDuration > 0) 'min_duration': '$minDuration',
  if (maxDuration != null && maxDuration > 0) 'max_duration': '$maxDuration',
  if (hdOnly) 'hd': '1',
  if (excludedCategoryId != null && excludedCategoryId > 0)
    'exclude_category': '$excludedCategoryId',
};
