import 'dart:convert';

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../core/site_profile.dart';
import '../models.dart';
import '../pornhub_exception.dart';
import 'html_parsing_utils.dart';
import 'media_definition_parser.dart';

final _quotedKeyPattern = RegExp(
  r'''["']([A-Za-z_][A-Za-z0-9_]{1,60})["']\s*:''',
);
final _bareKeyPattern = RegExp(
  r'''(?:^|[,{\s])([A-Za-z_][A-Za-z0-9_]{1,60})\s*:''',
);
final _inlineRoutePattern = RegExp(
  r'''["'](/[^"'\\]*(?:short|feed)[^"'\\]*)["']''',
  caseSensitive: false,
);
final _jsonParseDoublePattern = RegExp(
  r'JSON\.parse\(\s*"((?:\\.|[^"\\])*)"\s*\)',
  dotAll: true,
);
final _jsonParseSinglePattern = RegExp(
  r"JSON\.parse\(\s*'((?:\\.|[^'\\])*)'\s*\)",
  dotAll: true,
);
final _profileUrlKeyPattern = RegExp(r"""["']?profileUrl["']?\s*:""");
final _isoDurationPattern = RegExp(r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$');
final _jsVerifiedPattern = RegExp(
  r'''(?:^|[{,\s])["']?verified["']?\s*:\s*true\b''',
);

class ParsedShortsFeed {
  const ParsedShortsFeed({required this.videos, required this.embeddedDetails});

  final List<VideoSummary> videos;
  final Map<String, VideoDetails> embeddedDetails;
}

abstract final class ShortsPageParser {
  static VideoDetails parseDetails(VideoSummary summary, String source) {
    final payload = _shortiePayloadFor(summary.id, source);
    if (payload == null) {
      throw const PornhubClientException(
        'Не удалось прочитать поток этого Shorts.',
      );
    }
    final details = _detailsFromPayload(summary, payload);
    if (details == null) {
      throw const PornhubClientException(
        'Не удалось получить поток этого Shorts.',
      );
    }
    return details;
  }

  static VideoDetails? _detailsFromPayload(
    VideoSummary summary,
    Map<String, dynamic> payload,
  ) {
    final parsedMedia = MediaDefinitionParser.parse(
      payload['mediaDefinitions'],
    );
    if (parsedMedia.streams.isEmpty && parsedMedia.remoteUrls.isEmpty) {
      return null;
    }

    final posterUrl = firstText([
      _jsonImageValue(payload['imageUrl']),
      _jsonImageValue(payload['image_url']),
      summary.thumbnailUrl,
    ]);
    final creator =
        _jsonCreator(
          payload['author'] ??
              payload['uploader'] ??
              payload['user'] ??
              payload['creator'],
        ) ??
        _flatCreator(payload);
    final creatorName = firstText([
      creator?.name,
      payload['username'],
      payload['userName'],
      payload['uploaderName'],
      summary.creator?.name,
    ]);
    final creatorUrl = absoluteSiteUrl(
      firstText([
        creator?.pageUrl,
        payload['userUrl'],
        payload['uploaderUrl'],
        summary.creator?.pageUrl,
      ]),
    );
    final resolvedCreator = creatorName.isEmpty
        ? summary.creator
        : CreatorSummary(
            name: creatorName,
            pageUrl: creatorUrl,
            avatarUrl: absoluteSiteUrl(
              firstText([
                creator?.avatarUrl,
                _jsonImageValue(payload['avatar']),
                summary.creator?.avatarUrl,
              ]),
            ),
            kind: creatorKind(creatorUrl),
            verified: creator?.verified ?? summary.creator?.verified ?? false,
          );
    final pageUrl = absoluteSiteUrl(
      firstText([payload['shortieUrl'], payload['linkUrl'], summary.pageUrl]),
    );
    final tags = _jsonNames(payload['tags'], const [
      'tag_name',
      'name',
      'title',
    ]);
    final categories = _jsonNames(payload['categories'], const [
      'category',
      'name',
      'title',
    ]);

    return VideoDetails(
      summary: summary.copyWith(
        pageUrl: pageUrl.isEmpty ? summary.pageUrl : pageUrl,
        title: decodeHtmlText(
          firstText([payload['videoTitle'], payload['title'], summary.title]),
        ),
        tags: summary.tags.isNotEmpty ? summary.tags : tags,
        categories: summary.categories.isNotEmpty
            ? summary.categories
            : categories,
        creator: resolvedCreator,
      ),
      streams: parsedMedia.streams,
      remoteMediaUrls: parsedMedia.remoteUrls,
      posterUrl: posterUrl,
      description: '',
      creator: resolvedCreator,
      tags: tags,
      categories: categories,
      hasIntro: payload['intro'] == true || payload['intro'] == 1,
    );
  }

  static Map<String, dynamic>? _shortiePayloadFor(
    String videoId,
    String source,
  ) {
    if (videoId.isEmpty) return null;
    final needle = '"$videoId"';
    var searchFrom = 0;
    while (searchFrom < source.length) {
      final idIndex = source.indexOf(needle, searchFrom);
      if (idIndex < 0) break;
      searchFrom = idIndex + needle.length;

      final objectStart = enclosingObjectStart(source, idIndex);
      if (objectStart < 0) continue;
      final objectJson = extractBalancedObject(source, objectStart);
      if (objectJson == null || !objectJson.contains('mediaDefinitions')) {
        continue;
      }
      final decoded = tryDecodeJson(objectJson);
      if (decoded is! Map) continue;
      final map = <String, dynamic>{
        for (final entry in decoded.entries) '${entry.key}': entry.value,
      };
      final id = firstText([
        map['vkey'],
        map['video_id'],
        map['videoId'],
        map['viewkey'],
      ]);
      if (id != videoId) continue;
      if (map['mediaDefinitions'] is List) return map;
    }
    return null;
  }

  static List<VideoSummary> parse(
    String source, {
    required List<VideoSummary> cardVideos,
  }) => parseFeed(source, cardVideos: cardVideos).videos;

  static ParsedShortsFeed parseFeed(
    String source, {
    required List<VideoSummary> cardVideos,
  }) {
    if (cardVideos.isNotEmpty) {
      return ParsedShortsFeed(videos: cardVideos, embeddedDetails: const {});
    }

    final document = html_parser.parse(source);
    final videos = <VideoSummary>[];
    final knownIds = <String>{};
    for (final link in document.querySelectorAll(
      'a[href*="view_video.php?viewkey="]',
    )) {
      final pageUrl = absoluteSiteUrl(link.attributes['href'] ?? '');
      final uri = Uri.tryParse(pageUrl);
      final id = uri?.queryParameters['viewkey']?.trim() ?? '';
      if (id.isEmpty || !knownIds.add(id)) continue;

      html_dom.Element? container = link;
      html_dom.Element? image;
      for (var depth = 0; depth < 5 && container != null; depth++) {
        image = container.querySelector('img');
        if (image != null) break;
        container = container.parent;
      }
      final thumbnailUrl = imageUrl(image);
      final title = firstText([
        link.attributes['title'],
        link.text,
        image?.attributes['alt'],
        container?.attributes['data-title'],
      ]);
      if (title.isEmpty || thumbnailUrl.isEmpty) continue;

      final durationNode = container?.querySelector(
        '.duration, [data-duration]',
      );
      videos.add(
        VideoSummary(
          id: id,
          title: title,
          pageUrl: pageUrl,
          thumbnailUrl: thumbnailUrl,
          duration: clockText(
            firstText([
              durationNode?.text,
              durationNode?.attributes['data-duration'],
            ]),
          ),
          views: parseCompactNumber(
            container?.querySelector('.views, .videoViews')?.text ?? '',
          ),
          rating: 0,
          ratingCount: 0,
          publishDate: '',
          tags: const [],
          categories: const [],
          performers: const [],
          previewUrl: container?.attributes['data-webm'],
        ),
      );
    }
    if (videos.isNotEmpty) {
      return ParsedShortsFeed(videos: videos, embeddedDetails: const {});
    }
    return _parseEmbeddedVideos(document);
  }

  static String diagnosticShape(String source) {
    final document = html_parser.parse(source);
    final scripts = document.querySelectorAll('script');
    final markerScripts = scripts
        .where(
          (script) =>
              script.text.contains('video_id') ||
              script.text.contains('viewkey'),
        )
        .toList();
    final markerKeys = <String>{};
    var candidateObjects = 0;
    for (final script in markerScripts) {
      final text = script.text;
      candidateObjects += _javascriptObjectCandidates(text).length;
      final marker = text.indexOf('video_id');
      final fallbackMarker = marker >= 0 ? marker : text.indexOf('viewkey');
      final start = (fallbackMarker - 6000).clamp(0, text.length);
      final end = (fallbackMarker + 6000).clamp(0, text.length);
      final window = text.substring(start, end);
      for (final match in _quotedKeyPattern.allMatches(window)) {
        markerKeys.add(match.group(1)!);
      }
      for (final match in _bareKeyPattern.allMatches(window)) {
        markerKeys.add(match.group(1)!);
      }
    }
    final scriptRoutes = document
        .querySelectorAll('script[src]')
        .map((script) => Uri.tryParse(script.attributes['src'] ?? ''))
        .whereType<Uri>()
        .map((uri) => uri.path)
        .where((path) => path.toLowerCase().contains('short'))
        .toSet()
        .take(5)
        .join(',');
    final inlineRoutes = _inlineRoutePattern
        .allMatches(source)
        .map((match) => Uri.tryParse(match.group(1) ?? '')?.path ?? '')
        .where((path) => path.isNotEmpty && path.length <= 180)
        .toSet()
        .take(10)
        .join(',');
    final iframeRoutes = document
        .querySelectorAll('iframe[src]')
        .map((iframe) => Uri.tryParse(iframe.attributes['src'] ?? ''))
        .whereType<Uri>()
        .map((uri) => '${uri.host}${uri.path}')
        .take(3)
        .join(',');
    return 'SHORTS shape bytes=${source.length} '
        'data_vkey=${document.querySelectorAll('[data-video-vkey]').length} '
        'data_id=${document.querySelectorAll('[data-video-id]').length} '
        'video=${document.querySelectorAll('video').length} '
        'view_links=${document.querySelectorAll('a[href*="viewkey="]').length} '
        'scripts=${scripts.length} '
        'json_scripts=${document.querySelectorAll('script[type="application/json"]').length} '
        'video_id_scripts=${scripts.where((script) => script.text.contains('video_id')).length} '
        'viewkey_scripts=${scripts.where((script) => script.text.contains('viewkey')).length} '
        'candidate_objects=$candidateObjects '
        'marker_keys=${markerKeys.isEmpty ? '-' : markerKeys.take(45).join(',')} '
        'iframes=${document.querySelectorAll('iframe').length} '
        'iframe_routes=${iframeRoutes.isEmpty ? '-' : iframeRoutes} '
        'script_routes=${scriptRoutes.isEmpty ? '-' : scriptRoutes} '
        'inline_routes=${inlineRoutes.isEmpty ? '-' : inlineRoutes}';
  }

  static ParsedShortsFeed _parseEmbeddedVideos(html_dom.Document document) {
    final roots = <Object?>[];
    final scriptSources = <String>[];
    for (final script in document.querySelectorAll('script')) {
      final text = script.text.trim();
      if (text.isEmpty) continue;
      scriptSources.add(text);
      final type = script.attributes['type']?.toLowerCase() ?? '';
      final isJsonContainer =
          type.contains('json') ||
          script.id == '__NEXT_DATA__' ||
          script.id.toLowerCase().contains('initial');
      if (isJsonContainer || text.startsWith('{') || text.startsWith('[')) {
        final decoded = tryDecodeJson(text);
        if (decoded != null) roots.add(decoded);
      }
      if (!isJsonContainer && text.contains('video')) {
        final objectStart = text.indexOf('{');
        final objectEnd = text.lastIndexOf('}');
        if (objectStart >= 0 && objectEnd > objectStart) {
          final decoded = tryDecodeJson(
            text.substring(objectStart, objectEnd + 1),
          );
          if (decoded != null) roots.add(decoded);
        }
      }
      for (final pattern in [
        _jsonParseDoublePattern,
        _jsonParseSinglePattern,
      ]) {
        for (final match in pattern.allMatches(text)) {
          final decodedLiteral = _decodeJsLiteral(match.group(1) ?? '');
          final decoded = tryDecodeJson(decodedLiteral);
          if (decoded != null) roots.add(decoded);
        }
      }
    }

    final videos = <VideoSummary>[];
    final knownIds = <String>{};
    final embeddedDetails = <String, VideoDetails>{};
    for (final root in roots) {
      _collectEmbeddedVideos(root, videos, knownIds, embeddedDetails);
    }
    for (final source in scriptSources) {
      if (!source.contains('video_id') &&
          !source.contains('viewkey') &&
          !source.contains('vkey')) {
        continue;
      }
      for (final candidate in _javascriptObjectCandidates(source)) {
        VideoSummary? video;
        Map<String, dynamic>? decodedMap;
        final decoded = tryDecodeJson(candidate);
        if (decoded is Map) {
          decodedMap = <String, dynamic>{
            for (final entry in decoded.entries) '${entry.key}': entry.value,
          };
          video = _embeddedVideoFromMap(decodedMap);
        }
        video ??= _embeddedVideoFromJsText(candidate);
        if (video != null && knownIds.add(video.id)) {
          videos.add(video);
          if (decodedMap != null && decodedMap['mediaDefinitions'] is List) {
            final details = _detailsFromPayload(video, decodedMap);
            if (details != null) embeddedDetails[video.id] = details;
          }
        }
      }
    }
    return ParsedShortsFeed(videos: videos, embeddedDetails: embeddedDetails);
  }

  static void _collectEmbeddedVideos(
    Object? node,
    List<VideoSummary> videos,
    Set<String> knownIds,
    Map<String, VideoDetails> embeddedDetails, [
    int depth = 0,
  ]) {
    if (node == null || depth > 24) return;
    if (node is Map) {
      final map = <String, dynamic>{
        for (final entry in node.entries) '${entry.key}': entry.value,
      };
      final video = _embeddedVideoFromMap(map);
      if (video != null && knownIds.add(video.id)) {
        videos.add(video);
        if (map['mediaDefinitions'] is List) {
          final details = _detailsFromPayload(video, map);
          if (details != null) embeddedDetails[video.id] = details;
        }
      }
      for (final value in map.values) {
        if (value is Map || value is List) {
          _collectEmbeddedVideos(
            value,
            videos,
            knownIds,
            embeddedDetails,
            depth + 1,
          );
        }
      }
    } else if (node is List) {
      for (final value in node) {
        _collectEmbeddedVideos(
          value,
          videos,
          knownIds,
          embeddedDetails,
          depth + 1,
        );
      }
    }
  }

  static (double rating, int ratingCount) _ratingFromMap(
    Map<String, dynamic> map,
  ) {
    final rawRating = parseDecimal(map['rating'] ?? map['ratingPercentage']);
    final explicitCount = parseInt(map['ratings'] ?? map['ratingCount']) ?? 0;
    if (rawRating > 0) {
      return (rawRating <= 1 ? rawRating * 100 : rawRating, explicitCount);
    }
    final likes = parseInt(map['likeNumber'] ?? map['likes']) ?? 0;
    final dislikes = parseInt(map['dislikeNumber'] ?? map['dislikes']) ?? 0;
    final total = likes + dislikes;
    if (total > 0) {
      return ((likes * 100) / total, total);
    }
    return (0, explicitCount);
  }

  static VideoSummary? _embeddedVideoFromMap(Map<String, dynamic> map) {
    var pageUrl = absoluteSiteUrl(
      firstText([
        map['shortieUrl'],
        map['pageUrl'],
        map['page_url'],
        map['videoPageUrl'],
        map['linkUrl'],
        map['link'],
        map['url'],
      ]),
    );
    var id = firstText([
      map['vkey'],
      map['video_id'],
      map['videoId'],
      map['videoID'],
      map['videoKey'],
      map['viewkey'],
    ]);
    if (id.isEmpty && pageUrl.isNotEmpty) {
      id = Uri.tryParse(pageUrl)?.queryParameters['viewkey']?.trim() ?? '';
    }
    final hasVideoSignal =
        id.isNotEmpty ||
        pageUrl.contains('view_video.php') ||
        pageUrl.contains('viewkey=') ||
        pageUrl.contains('/shorties/');
    if (!hasVideoSignal || id.isEmpty) return null;
    if (pageUrl.isEmpty ||
        (!pageUrl.contains('viewkey=') && !pageUrl.contains('/shorties/'))) {
      pageUrl = Uri.https(SiteProfile.host, '/view_video.php', {
        'viewkey': id,
      }).toString();
    }

    final title = decodeHtmlText(
      firstText([
        map['title'],
        map['videoTitle'],
        map['video_title'],
        map['name'],
      ]),
    );
    final thumbnailUrl = _jsonImageValue(
      map['thumbnailUrl'] ??
          map['thumbnail_url'] ??
          map['thumbnail'] ??
          map['default_thumb'] ??
          map['thumb'] ??
          map['poster'] ??
          map['imageUrl'] ??
          map['image_url'] ??
          map['image'],
    );
    if (title.isEmpty || thumbnailUrl.isEmpty) return null;

    final creator =
        _jsonCreator(
          map['author'] ?? map['uploader'] ?? map['user'] ?? map['creator'],
        ) ??
        _flatCreator(map);
    final (rating, ratingCount) = _ratingFromMap(map);
    final tracking = map['trackingTimeWatched'];
    final trackingDuration = tracking is Map
        ? tracking['video_duration']
        : null;
    return VideoSummary(
      id: id,
      title: title,
      pageUrl: pageUrl,
      thumbnailUrl: thumbnailUrl,
      duration: _durationValue(
        map['duration'] ??
            map['videoDuration'] ??
            map['video_duration'] ??
            map['length'] ??
            trackingDuration,
      ),
      views: parseInt(map['views'] ?? map['viewCount']) ?? 0,
      rating: rating,
      ratingCount: ratingCount,
      publishDate: firstText([
        map['publish_date'],
        map['publishDate'],
        map['uploadDate'],
      ]),
      tags: _jsonNames(map['tags'], const ['tag_name', 'name', 'title']),
      categories: _jsonNames(map['categories'], const [
        'category',
        'name',
        'title',
      ]),
      performers: _jsonNames(map['pornstars'] ?? map['performers'], const [
        'pornstar_name',
        'name',
        'title',
      ]),
      previewUrl: nullableText(
        map['previewUrl'] ?? map['preview_url'] ?? map['segment'],
      ),
      creator: creator,
    );
  }

  static String _jsonImageValue(Object? value) {
    if (value is String) return absoluteSiteUrl(value);
    if (value is List) {
      for (final item in value) {
        final found = _jsonImageValue(item);
        if (found.isNotEmpty) return found;
      }
    }
    if (value is Map) {
      for (final key in const [
        'url',
        'src',
        'path',
        'imageUrl',
        'thumbnailUrl',
      ]) {
        final found = _jsonImageValue(value[key]);
        if (found.isNotEmpty) return found;
      }
    }
    return '';
  }

  /// Current shortie payloads put the creator flat on the video object:
  /// `avatar`, `profileUrl`, `name`. `name` alone is too generic to trust,
  /// so it counts only next to a `profileUrl`.
  static CreatorSummary? _flatCreator(Map<dynamic, dynamic> map) {
    final profileUrl = map['profileUrl'];
    if (profileUrl is! String || profileUrl.trim().isEmpty) return null;
    final creator = _jsonCreator({
      'name': map['name'],
      'profileUrl': profileUrl,
      'avatar': map['avatar'],
    });
    final badges = map['badges'];
    if (creator == null || badges is! Map || badges['verified'] != true) {
      return creator;
    }
    return CreatorSummary(
      name: creator.name,
      pageUrl: creator.pageUrl,
      avatarUrl: creator.avatarUrl,
      kind: creator.kind,
      verified: true,
    );
  }

  /// [_flatCreator] for object literals that are not valid JSON.
  static (String name, String url, String avatar)? _jsFlatCreator(
    String source,
  ) {
    final match = _profileUrlKeyPattern.firstMatch(source);
    if (match == null) return null;
    final around = source.substring(
      (match.start - 300).clamp(0, source.length),
      (match.end + 400).clamp(0, source.length),
    );
    final after = source.substring(
      match.start,
      (match.end + 400).clamp(0, source.length),
    );
    final name = _jsStringField(after, const ['name']);
    final url = _jsStringField(after, const ['profileUrl']);
    if (name.isEmpty || url.isEmpty) return null;
    return (name, url, _jsStringField(around, const ['avatar']));
  }

  static CreatorSummary? _jsonCreator(Object? value) {
    if (value is List && value.isNotEmpty) return _jsonCreator(value.first);
    if (value is! Map) return null;
    final name = firstText([
      value['name'],
      value['username'],
      value['userName'],
      value['title'],
    ]);
    if (name.isEmpty) return null;
    final pageUrl = absoluteSiteUrl(
      firstText([value['url'], value['pageUrl'], value['profileUrl']]),
    );
    final badges = value['badges'];
    final verified =
        value['verified'] == true ||
        (badges is Map && badges['verified'] == true);
    return CreatorSummary(
      name: name,
      pageUrl: pageUrl,
      avatarUrl: _jsonImageValue(
        value['avatar'] ?? value['image'] ?? value['thumbnailUrl'],
      ),
      kind: creatorKind(pageUrl),
      verified: verified,
    );
  }

  static List<String> _jsonNames(Object? value, List<String> keys) {
    if (value is! List) return const [];
    final names = <String>[];
    for (final item in value) {
      if (item is String && item.trim().isNotEmpty) {
        names.add(item.trim());
      } else if (item is Map) {
        final name = firstText([for (final key in keys) item[key]]);
        if (name.isNotEmpty) names.add(name);
      }
    }
    return names;
  }

  static String _durationValue(Object? value) {
    if (value is num) return clockTime(Duration(seconds: value.round()));
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty || !text.startsWith('PT')) return text;
    final match = _isoDurationPattern.firstMatch(text);
    if (match == null) return text;
    final duration = Duration(
      hours: int.tryParse(match.group(1) ?? '') ?? 0,
      minutes: int.tryParse(match.group(2) ?? '') ?? 0,
      seconds: int.tryParse(match.group(3) ?? '') ?? 0,
    );
    return clockTime(duration);
  }

  static String _decodeJsLiteral(String source) {
    try {
      final decoded = jsonDecode('"$source"');
      if (decoded is String) return decoded;
    } on FormatException {
      // Single-quoted JavaScript strings may contain \' which JSON rejects.
    }
    final normalized = source.replaceAll(r"\'", "'").replaceAll('"', r'\"');
    try {
      final decoded = jsonDecode('"$normalized"');
      return decoded is String ? decoded : source;
    } on FormatException {
      return source;
    }
  }

  static List<String> _javascriptObjectCandidates(String source) {
    final stack = <int>[];
    final candidates = <String>[];
    var inString = false;
    var quote = '';
    var escaped = false;
    var lineComment = false;
    var blockComment = false;

    for (var index = 0; index < source.length; index++) {
      final char = source[index];
      final next = index + 1 < source.length ? source[index + 1] : '';
      if (lineComment) {
        if (char == '\n' || char == '\r') lineComment = false;
        continue;
      }
      if (blockComment) {
        if (char == '*' && next == '/') {
          blockComment = false;
          index++;
        }
        continue;
      }
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (char == '\\') {
          escaped = true;
        } else if (char == quote) {
          inString = false;
        }
        continue;
      }
      if (char == '/' && next == '/') {
        lineComment = true;
        index++;
      } else if (char == '/' && next == '*') {
        blockComment = true;
        index++;
      } else if (char == '"' || char == "'" || char == '`') {
        inString = true;
        quote = char;
      } else if (char == '{') {
        stack.add(index);
      } else if (char == '}' && stack.isNotEmpty) {
        final start = stack.removeLast();
        final length = index - start + 1;
        if (length > 20 && length <= 200000) {
          final candidate = source.substring(start, index + 1);
          if (candidate.contains('video_id') ||
              candidate.contains('viewkey') ||
              candidate.contains('vkey')) {
            candidates.add(candidate);
          }
        }
      }
    }
    candidates.sort((left, right) => left.length.compareTo(right.length));
    return candidates;
  }

  static VideoSummary? _embeddedVideoFromJsText(String source) {
    final id = _jsStringField(source, const [
      'vkey',
      'video_id',
      'videoId',
      'videoID',
      'videoKey',
      'viewkey',
    ]);
    if (id.isEmpty) return null;
    final title = decodeHtmlText(
      _jsStringField(source, const [
        'title',
        'videoTitle',
        'video_title',
        'name',
      ]),
    );
    final thumbnailUrl = absoluteSiteUrl(
      _jsStringField(source, const [
        'default_thumb',
        'thumbnailUrl',
        'thumbnail_url',
        'thumbnail',
        'thumb',
        'poster',
        'imageUrl',
        'image_url',
        'image',
      ]),
    );
    if (title.isEmpty || thumbnailUrl.isEmpty) return null;

    final rawPageUrl = absoluteSiteUrl(
      _jsStringField(source, const [
        'shortieUrl',
        'pageUrl',
        'page_url',
        'videoPageUrl',
        'linkUrl',
        'link',
        'url',
      ]),
    );
    final pageUrl =
        rawPageUrl.contains('viewkey=') || rawPageUrl.contains('/shorties/')
        ? rawPageUrl
        : Uri.https(SiteProfile.host, '/view_video.php', {
            'viewkey': id,
          }).toString();
    final flat = _jsFlatCreator(source);
    final creatorName = firstText([
      _jsStringField(source, const [
        'uploaderName',
        'uploader_name',
        'username',
        'userName',
        'authorName',
      ]),
      flat?.$1,
    ]);
    final creatorUrl = absoluteSiteUrl(
      firstText([
        _jsStringField(source, const [
          'uploaderUrl',
          'uploader_url',
          'userUrl',
          'profileUrl',
          'authorUrl',
        ]),
        flat?.$2,
      ]),
    );
    final durationText = _jsStringField(source, const [
      'duration',
      'videoDuration',
    ]);
    final durationSeconds = _jsNumberField(source, const [
      'duration',
      'videoDuration',
      'video_duration',
      'length',
    ]);
    var rating = _jsNumberField(source, const [
      'rating',
      'ratingPercentage',
    ]).toDouble();
    var ratingCount = _jsNumberField(source, const ['ratings', 'ratingCount']);
    if (rating <= 0) {
      final likes = _jsNumberField(source, const ['likeNumber', 'likes']);
      final dislikes = _jsNumberField(source, const [
        'dislikeNumber',
        'dislikes',
      ]);
      final total = likes + dislikes;
      if (total > 0) {
        rating = (likes * 100) / total;
        ratingCount = total;
      }
    } else if (rating <= 1) {
      rating *= 100;
    }

    return VideoSummary(
      id: id,
      title: title,
      pageUrl: pageUrl,
      thumbnailUrl: thumbnailUrl,
      duration: durationText.isNotEmpty
          ? _durationValue(durationText)
          : _durationValue(durationSeconds),
      views: _jsNumberField(source, const ['views', 'viewCount']),
      rating: rating,
      ratingCount: ratingCount,
      publishDate: _jsStringField(source, const [
        'publish_date',
        'publishDate',
        'uploadDate',
      ]),
      tags: const [],
      categories: const [],
      performers: const [],
      previewUrl: nullableText(
        _jsStringField(source, const ['previewUrl', 'preview_url', 'segment']),
      ),
      creator: creatorName.isEmpty
          ? null
          : CreatorSummary(
              name: creatorName,
              pageUrl: creatorUrl,
              avatarUrl: absoluteSiteUrl(flat?.$3 ?? ''),
              kind: creatorKind(creatorUrl),
              verified: _jsVerifiedPattern.hasMatch(source),
            ),
    );
  }

  static final _doubleQuotedFieldCache = <String, RegExp>{};
  static final _singleQuotedFieldCache = <String, RegExp>{};
  static final _numberFieldCache = <String, RegExp>{};

  static String _jsStringField(String source, List<String> keys) {
    for (final key in keys) {
      final doubleQuoted = _doubleQuotedFieldCache
          .putIfAbsent(
            key,
            () => RegExp(
              "(?:^|[{,\\s])[\"']?${RegExp.escape(key)}[\"']?\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"",
              dotAll: true,
            ),
          )
          .firstMatch(source);
      if (doubleQuoted != null) {
        return _decodeJsLiteral(doubleQuoted.group(1) ?? '').trim();
      }
      final singleQuoted = _singleQuotedFieldCache
          .putIfAbsent(
            key,
            () => RegExp(
              "(?:^|[{,\\s])[\"']?${RegExp.escape(key)}[\"']?\\s*:\\s*'((?:\\\\.|[^'\\\\])*)'",
              dotAll: true,
            ),
          )
          .firstMatch(source);
      if (singleQuoted != null) {
        return _decodeJsLiteral(singleQuoted.group(1) ?? '').trim();
      }
    }
    return '';
  }

  static int _jsNumberField(String source, List<String> keys) {
    for (final key in keys) {
      final match = _numberFieldCache
          .putIfAbsent(
            key,
            () => RegExp(
              "(?:^|[{,\\s])[\"']?${RegExp.escape(key)}[\"']?\\s*:\\s*(-?\\d+(?:\\.\\d+)?)",
            ),
          )
          .firstMatch(source);
      final value = double.tryParse(match?.group(1) ?? '');
      if (value != null) return value.round();
    }
    return 0;
  }
}
