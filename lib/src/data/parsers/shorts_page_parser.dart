part of '../pornhub_client.dart';

abstract final class _ShortsPageParser {
  static List<VideoSummary> parse(
    String source, {
    required List<VideoSummary> cardVideos,
  }) {
    if (cardVideos.isNotEmpty) return cardVideos;

    final document = html_parser.parse(source);
    final videos = <VideoSummary>[];
    final knownIds = <String>{};
    for (final link in document.querySelectorAll(
      'a[href*="view_video.php?viewkey="]',
    )) {
      final pageUrl = _absoluteSiteUrl(link.attributes['href'] ?? '');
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
      final thumbnailUrl = _imageUrl(image);
      final title = _firstText([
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
          duration: _firstText([
            durationNode?.text,
            durationNode?.attributes['data-duration'],
          ]),
          views: _parseCompactNumber(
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
    if (videos.isNotEmpty) return videos;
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
      for (final match in RegExp(
        r'''["']([A-Za-z_][A-Za-z0-9_]{1,60})["']\s*:''',
      ).allMatches(window)) {
        markerKeys.add(match.group(1)!);
      }
      for (final match in RegExp(
        r'''(?:^|[,{\s])([A-Za-z_][A-Za-z0-9_]{1,60})\s*:''',
      ).allMatches(window)) {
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
    final inlineRoutes =
        RegExp(
              r'''["'](/[^"'\\]*(?:short|feed)[^"'\\]*)["']''',
              caseSensitive: false,
            )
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

  static List<VideoSummary> _parseEmbeddedVideos(html_dom.Document document) {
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
        final decoded = _tryDecodeJson(text);
        if (decoded != null) roots.add(decoded);
      }
      if (!isJsonContainer && text.contains('video')) {
        final objectStart = text.indexOf('{');
        final objectEnd = text.lastIndexOf('}');
        if (objectStart >= 0 && objectEnd > objectStart) {
          final decoded = _tryDecodeJson(
            text.substring(objectStart, objectEnd + 1),
          );
          if (decoded != null) roots.add(decoded);
        }
      }
      for (final pattern in const [
        r'JSON\.parse\(\s*"((?:\\.|[^"\\])*)"\s*\)',
        r"JSON\.parse\(\s*'((?:\\.|[^'\\])*)'\s*\)",
      ]) {
        for (final match in RegExp(pattern, dotAll: true).allMatches(text)) {
          final decodedLiteral = _decodeJsLiteral(match.group(1) ?? '');
          final decoded = _tryDecodeJson(decodedLiteral);
          if (decoded != null) roots.add(decoded);
        }
      }
    }

    final videos = <VideoSummary>[];
    final knownIds = <String>{};
    for (final root in roots) {
      _collectEmbeddedVideos(root, videos, knownIds);
    }
    for (final source in scriptSources) {
      if (!source.contains('video_id') && !source.contains('viewkey')) continue;
      for (final candidate in _javascriptObjectCandidates(source)) {
        final video = _embeddedVideoFromJsText(candidate);
        if (video != null && knownIds.add(video.id)) videos.add(video);
      }
    }
    return videos;
  }

  static Object? _tryDecodeJson(String source) {
    try {
      return jsonDecode(source);
    } on FormatException {
      return null;
    }
  }

  static void _collectEmbeddedVideos(
    Object? node,
    List<VideoSummary> videos,
    Set<String> knownIds, [
    int depth = 0,
  ]) {
    if (node == null || depth > 24) return;
    if (node is Map) {
      final map = <String, dynamic>{
        for (final entry in node.entries) '${entry.key}': entry.value,
      };
      final video = _embeddedVideoFromMap(map);
      if (video != null && knownIds.add(video.id)) videos.add(video);
      for (final value in map.values) {
        if (value is Map || value is List) {
          _collectEmbeddedVideos(value, videos, knownIds, depth + 1);
        }
      }
    } else if (node is List) {
      for (final value in node) {
        _collectEmbeddedVideos(value, videos, knownIds, depth + 1);
      }
    }
  }

  static VideoSummary? _embeddedVideoFromMap(Map<String, dynamic> map) {
    var pageUrl = _absoluteSiteUrl(
      _firstText([
        map['pageUrl'],
        map['page_url'],
        map['videoPageUrl'],
        map['link'],
        map['url'],
      ]),
    );
    var id = _firstText([
      map['video_id'],
      map['videoId'],
      map['videoID'],
      map['vkey'],
      map['videoKey'],
      map['viewkey'],
    ]);
    if (id.isEmpty && pageUrl.isNotEmpty) {
      id = Uri.tryParse(pageUrl)?.queryParameters['viewkey']?.trim() ?? '';
    }
    final hasVideoSignal =
        id.isNotEmpty ||
        pageUrl.contains('view_video.php') ||
        pageUrl.contains('viewkey=');
    if (!hasVideoSignal || id.isEmpty) return null;
    if (pageUrl.isEmpty || !pageUrl.contains('viewkey=')) {
      pageUrl = Uri.https(SiteProfile.host, '/view_video.php', {
        'viewkey': id,
      }).toString();
    }

    final title = _firstText([
      map['title'],
      map['name'],
      map['videoTitle'],
      map['video_title'],
    ]);
    final thumbnailUrl = _jsonImageValue(
      map['thumbnailUrl'] ??
          map['thumbnail_url'] ??
          map['thumbnail'] ??
          map['default_thumb'] ??
          map['thumb'] ??
          map['poster'] ??
          map['image'],
    );
    if (title.isEmpty || thumbnailUrl.isEmpty) return null;

    final creator = _jsonCreator(
      map['author'] ?? map['uploader'] ?? map['user'] ?? map['creator'],
    );
    final rawRating = _decimalValue(map['rating'] ?? map['ratingPercentage']);
    return VideoSummary(
      id: id,
      title: title,
      pageUrl: pageUrl,
      thumbnailUrl: thumbnailUrl,
      duration: _durationValue(
        map['duration'] ?? map['videoDuration'] ?? map['length'],
      ),
      views: _number(map['views'] ?? map['viewCount']) ?? 0,
      rating: rawRating > 0 && rawRating <= 1 ? rawRating * 100 : rawRating,
      ratingCount: _number(map['ratings'] ?? map['ratingCount']) ?? 0,
      publishDate: _firstText([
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
      previewUrl: _nullableText(
        map['previewUrl'] ?? map['preview_url'] ?? map['segment'],
      ),
      creator: creator,
    );
  }

  static String _jsonImageValue(Object? value) {
    if (value is String) return _absoluteSiteUrl(value);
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

  static CreatorSummary? _jsonCreator(Object? value) {
    if (value is List && value.isNotEmpty) return _jsonCreator(value.first);
    if (value is! Map) return null;
    final name = _firstText([
      value['name'],
      value['username'],
      value['userName'],
      value['title'],
    ]);
    if (name.isEmpty) return null;
    final pageUrl = _absoluteSiteUrl(
      _firstText([value['url'], value['pageUrl'], value['profileUrl']]),
    );
    return CreatorSummary(
      name: name,
      pageUrl: pageUrl,
      avatarUrl: _jsonImageValue(
        value['avatar'] ?? value['image'] ?? value['thumbnailUrl'],
      ),
      kind: _creatorKind(pageUrl),
    );
  }

  static List<String> _jsonNames(Object? value, List<String> keys) {
    if (value is! List) return const [];
    final names = <String>[];
    for (final item in value) {
      if (item is String && item.trim().isNotEmpty) {
        names.add(item.trim());
      } else if (item is Map) {
        final name = _firstText([for (final key in keys) item[key]]);
        if (name.isNotEmpty) names.add(name);
      }
    }
    return names;
  }

  static double _decimalValue(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  static String? _nullableText(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static String _durationValue(Object? value) {
    if (value is num) return clockTime(Duration(seconds: value.round()));
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty || !text.startsWith('PT')) return text;
    final match = RegExp(
      r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$',
    ).firstMatch(text);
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
          if (candidate.contains('video_id') || candidate.contains('viewkey')) {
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
      'video_id',
      'videoId',
      'videoID',
      'vkey',
      'videoKey',
      'viewkey',
    ]);
    if (id.isEmpty) return null;
    final title = _decodeHtmlText(
      _jsStringField(source, const [
        'title',
        'videoTitle',
        'video_title',
        'name',
      ]),
    );
    final thumbnailUrl = _absoluteSiteUrl(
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

    final rawPageUrl = _absoluteSiteUrl(
      _jsStringField(source, const [
        'pageUrl',
        'page_url',
        'videoPageUrl',
        'linkUrl',
        'shortieUrl',
        'link',
        'url',
      ]),
    );
    final pageUrl = rawPageUrl.contains('viewkey=')
        ? rawPageUrl
        : Uri.https(SiteProfile.host, '/view_video.php', {
            'viewkey': id,
          }).toString();
    final creatorName = _jsStringField(source, const [
      'uploaderName',
      'uploader_name',
      'username',
      'userName',
      'authorName',
    ]);
    final creatorUrl = _absoluteSiteUrl(
      _jsStringField(source, const [
        'uploaderUrl',
        'uploader_url',
        'userUrl',
        'profileUrl',
        'authorUrl',
      ]),
    );
    final durationText = _jsStringField(source, const [
      'duration',
      'videoDuration',
    ]);
    final durationSeconds = _jsNumberField(source, const [
      'duration',
      'videoDuration',
      'length',
    ]);
    final rawRating = _jsNumberField(source, const [
      'rating',
      'ratingPercentage',
    ]).toDouble();
    return VideoSummary(
      id: id,
      title: title,
      pageUrl: pageUrl,
      thumbnailUrl: thumbnailUrl,
      duration: durationText.isNotEmpty
          ? _durationValue(durationText)
          : _durationValue(durationSeconds),
      views: _jsNumberField(source, const ['views', 'viewCount']),
      rating: rawRating > 0 && rawRating <= 1 ? rawRating * 100 : rawRating,
      ratingCount: _jsNumberField(source, const ['ratings', 'ratingCount']),
      publishDate: _jsStringField(source, const [
        'publish_date',
        'publishDate',
        'uploadDate',
      ]),
      tags: const [],
      categories: const [],
      performers: const [],
      previewUrl: _nullableText(
        _jsStringField(source, const ['previewUrl', 'preview_url', 'segment']),
      ),
      creator: creatorName.isEmpty
          ? null
          : CreatorSummary(
              name: creatorName,
              pageUrl: creatorUrl,
              kind: _creatorKind(creatorUrl),
            ),
    );
  }

  static String _jsStringField(String source, List<String> keys) {
    for (final key in keys) {
      final escapedKey = RegExp.escape(key);
      final doubleQuoted = RegExp(
        "(?:[\"']?$escapedKey[\"']?)\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"",
        dotAll: true,
      ).firstMatch(source);
      if (doubleQuoted != null) {
        return _decodeJsLiteral(doubleQuoted.group(1) ?? '').trim();
      }
      final singleQuoted = RegExp(
        "(?:[\"']?$escapedKey[\"']?)\\s*:\\s*'((?:\\\\.|[^'\\\\])*)'",
        dotAll: true,
      ).firstMatch(source);
      if (singleQuoted != null) {
        return _decodeJsLiteral(singleQuoted.group(1) ?? '').trim();
      }
    }
    return '';
  }

  static int _jsNumberField(String source, List<String> keys) {
    for (final key in keys) {
      final match = RegExp(
        "(?:[\"']?${RegExp.escape(key)}[\"']?)\\s*:\\s*(-?\\d+(?:\\.\\d+)?)",
      ).firstMatch(source);
      final value = double.tryParse(match?.group(1) ?? '');
      if (value != null) return value.round();
    }
    return 0;
  }
}
