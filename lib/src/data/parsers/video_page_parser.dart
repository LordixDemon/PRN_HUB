part of '../pornhub_client.dart';

abstract final class _VideoPageParser {
  static VideoDetails parse(VideoSummary summary, String source) {
    final flashJson = extractFlashvarsJson(source);
    Map<String, dynamic> flash = const {};
    if (flashJson != null) {
      final decoded = jsonDecode(flashJson);
      if (decoded is Map) flash = Map<String, dynamic>.from(decoded);
    }

    final streams = <VideoStream>[];
    final mediaDefinitions = flash['mediaDefinitions'];
    if (mediaDefinitions is List) {
      for (final rawDefinition in mediaDefinitions.whereType<Map>()) {
        final definition = Map<String, dynamic>.from(rawDefinition);
        final format = definition['format']?.toString().toLowerCase() ?? '';
        final url = definition['videoUrl']?.toString() ?? '';
        if (url.isEmpty || !url.startsWith('http')) continue;
        if (format != 'hls' && !url.contains('.m3u8')) continue;

        final quality = definition['quality']?.toString() ?? '';
        final height =
            _positiveNumber(definition['height']) ??
            _positiveNumber(definition['quality']) ??
            _heightFromText(quality) ??
            _heightFromStreamUrl(url) ??
            0;
        streams.add(
          VideoStream(
            url: url,
            quality: height > 0 ? '${height}p' : 'Авто',
            height: height,
            format: format.isEmpty ? 'hls' : format,
            width: _positiveNumber(definition['width']) ?? 0,
          ),
        );
      }
    }

    final document = html_parser.parse(source);
    Map<String, dynamic> videoObject = const {};
    for (final script in document.querySelectorAll(
      'script[type="application/ld+json"]',
    )) {
      final text = script.text.trim();
      if (text.isEmpty) continue;
      try {
        final decoded = jsonDecode(text);
        final found = _findVideoObject(decoded);
        if (found != null) {
          videoObject = found;
          break;
        }
      } on FormatException {
        // Some unrelated analytics JSON-LD blocks are not strict JSON.
      }
    }

    if (streams.isEmpty) {
      final contentUrl = videoObject['contentUrl']?.toString() ?? '';
      if (contentUrl.startsWith('http')) {
        streams.add(
          VideoStream(
            url: contentUrl,
            quality: 'Авто',
            height: 0,
            format: contentUrl.contains('.m3u8') ? 'hls' : 'mp4',
          ),
        );
      }
    }

    final uniqueStreams = <String, VideoStream>{};
    for (final stream in streams) {
      final qualityKey = stream.height > 0 ? '${stream.height}p' : 'auto';
      uniqueStreams.putIfAbsent('$qualityKey:${stream.format}', () => stream);
    }
    final sortedStreams = uniqueStreams.values.toList()
      ..sort((a, b) => a.height.compareTo(b.height));
    if (sortedStreams.isEmpty) {
      throw const PornhubClientException(
        'Не удалось получить поток этого ролика. Возможно, он удалён или недоступен в вашем регионе.',
      );
    }

    final posterUrl = _firstText([
      flash['image_url'],
      _thumbnailFromJsonLd(videoObject['thumbnailUrl']),
      summary.thumbnailUrl,
    ]);
    final description = _decodeHtmlText(
      _firstText([
        videoObject['description'],
        document
            .querySelector('meta[name="description"]')
            ?.attributes['content'],
      ]),
    );
    final creator = _creatorFromVideoPage(
      document,
      videoObject,
      flash,
      fallback: summary.creator,
    );

    return VideoDetails(
      summary: summary,
      streams: sortedStreams,
      posterUrl: posterUrl,
      description: description,
      creator: creator,
    );
  }

  static String? extractFlashvarsJson(String source) {
    final assignment = RegExp(r'var\s+flashvars_\d+\s*=\s*').firstMatch(source);
    if (assignment == null) return null;
    final start = source.indexOf('{', assignment.end);
    if (start == -1) return null;

    var depth = 0;
    var inString = false;
    var escaped = false;
    var quote = '';
    for (var index = start; index < source.length; index++) {
      final char = source[index];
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
      if (char == '"' || char == "'") {
        inString = true;
        quote = char;
      } else if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
        if (depth == 0) return source.substring(start, index + 1);
      }
    }
    return null;
  }

  static Map<String, dynamic>? _findVideoObject(Object? node) {
    if (node is Map) {
      final map = Map<String, dynamic>.from(node);
      final type = map['@type'];
      if (type == 'VideoObject' ||
          (type is List &&
              type.map((item) => '$item').contains('VideoObject'))) {
        return map;
      }
      final graph = map['@graph'];
      final nested = _findVideoObject(graph);
      if (nested != null) return nested;
    } else if (node is List) {
      for (final item in node) {
        final found = _findVideoObject(item);
        if (found != null) return found;
      }
    }
    return null;
  }

  static int? _positiveNumber(Object? value) {
    final number = _number(value);
    return number != null && number > 0 ? number : null;
  }

  static int? _heightFromText(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized == '4k' || normalized == 'uhd') return 2160;
    if (normalized == '2k' || normalized == 'qhd') return 1440;
    final match = RegExp(
      r'(?<!\d)(\d{3,4})(?:p)?(?!\d)',
    ).firstMatch(normalized);
    return _positiveNumber(match?.group(1));
  }

  static int? _heightFromStreamUrl(String url) {
    final path = Uri.tryParse(url)?.path ?? url;
    final match = RegExp(
      r'(?:^|[/_-])(\d{3,4})p(?:[/_.-]|$)',
      caseSensitive: false,
    ).firstMatch(path);
    return _positiveNumber(match?.group(1));
  }

  static String _thumbnailFromJsonLd(Object? value) {
    if (value is List && value.isNotEmpty) return value.first.toString();
    return value?.toString() ?? '';
  }

  static String _authorName(Object? author) {
    if (author is Map) return author['name']?.toString().trim() ?? '';
    if (author is List && author.isNotEmpty && author.first is Map) {
      return (author.first as Map)['name']?.toString().trim() ?? '';
    }
    return '';
  }

  static String _authorUrl(Object? author) {
    if (author is Map) return author['url']?.toString().trim() ?? '';
    if (author is List && author.isNotEmpty && author.first is Map) {
      return (author.first as Map)['url']?.toString().trim() ?? '';
    }
    return '';
  }

  static String _authorImage(Object? author) {
    if (author is Map) {
      return _firstText([
        author['image'],
        author['logo'],
        author['thumbnailUrl'],
      ]);
    }
    if (author is List && author.isNotEmpty && author.first is Map) {
      return _authorImage(author.first);
    }
    return '';
  }

  static CreatorSummary? _creatorFromVideoPage(
    html_dom.Document document,
    Map<String, dynamic> videoObject,
    Map<String, dynamic> flash, {
    CreatorSummary? fallback,
  }) {
    final rawAuthor = videoObject['author'];
    var name = _firstText([
      _authorName(rawAuthor),
      flash['userName'],
      flash['username'],
      fallback?.name,
    ]);
    var pageUrl = _absoluteSiteUrl(
      _firstText([
        _authorUrl(rawAuthor),
        flash['userUrl'],
        flash['userLink'],
        fallback?.pageUrl,
      ]),
    );
    var avatarUrl = _absoluteSiteUrl(
      _firstText([
        _authorImage(rawAuthor),
        flash['userAvatar'],
        fallback?.avatarUrl,
      ]),
    );

    final candidates = document.querySelectorAll(
      'a.uploaderLink, #videoUploaderBlock a[href], '
      '.videoUploaderBlock a[href], .usernameBadgesWrapper a[href], '
      '.video-detailed-info a[href^="/model/"], '
      '.video-detailed-info a[href^="/pornstar/"], '
      '.video-detailed-info a[href^="/channels/"], '
      '.video-detailed-info a[href^="/users/"]',
    );
    html_dom.Element? selected;
    final normalizedName = name.toLowerCase();
    if (normalizedName.isNotEmpty) {
      for (final candidate in candidates) {
        if (candidate.text.trim().toLowerCase() == normalizedName) {
          selected = candidate;
          break;
        }
      }
    }
    selected ??= candidates.firstOrNull;
    if (selected != null) {
      name = _firstText([selected.text, name]);
      final candidateUrl = _absoluteSiteUrl(selected.attributes['href'] ?? '');
      if (_creatorKind(candidateUrl).isNotEmpty) pageUrl = candidateUrl;
      avatarUrl = _firstText([
        _imageUrl(selected.querySelector('img')),
        _imageUrl(selected.parent?.querySelector('img')),
        avatarUrl,
      ]);
    }

    if (name.isEmpty) return null;
    return CreatorSummary(
      name: name,
      pageUrl: pageUrl,
      avatarUrl: avatarUrl,
      kind: _creatorKind(pageUrl),
    );
  }
}
