import 'dart:convert';

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../core/site_profile.dart';

final _clockPattern = RegExp(r'\b\d{1,3}(?::\d{2}){1,2}\b');
final _isoDurationPattern = RegExp(r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$');
final _whitespaceSplit = RegExp(r'\s+');
final _backgroundUrlPattern = RegExp(
  r'''background(?:-image)?\s*:\s*url\(\s*['"]?([^)'"\s]+)''',
  caseSensitive: false,
);
final _nbspPattern = RegExp(r'[\u00a0\u202f]');
final _thousandsSeparator = RegExp(r'(?<=\d)[ ,](?=\d{3}(?!\d))');
final _compactNumberPattern = RegExp(r'(\d+(?:\.\d+)?)\s*([a-zа-я]*)');

int? parseInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

int? positiveInt(Object? value) {
  final number = parseInt(value);
  return number != null && number > 0 ? number : null;
}

double parseDecimal(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

String firstText(List<Object?> values) {
  for (final value in values) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return '';
}

String? nullableText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// Just the clock time from a card's duration element. The site puts badges
/// such as "VR" or "HD" in the same element, so its text can read
/// "VR\n   12:36". Bare second counts (`data-duration`) become m:ss.
String clockText(String raw) {
  final text = raw.trim();
  final clock = _clockPattern.firstMatch(text);
  if (clock != null) return clock.group(0)!;
  final seconds = int.tryParse(text);
  if (seconds != null && seconds > 0) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }
  return '';
}

/// Parses an ISO-8601 duration such as `PT00H09M51S` or `PT14M37S` into
/// `m:ss` / `h:mm:ss` clock notation.
String isoDurationToClock(String raw) {
  final text = raw.trim().toUpperCase();
  if (text.isEmpty || !text.startsWith('PT')) return '';
  final match = _isoDurationPattern.firstMatch(text);
  if (match == null) return '';
  final hours = int.tryParse(match.group(1) ?? '') ?? 0;
  final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
  final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
  final totalSeconds = hours * 3600 + minutes * 60 + seconds;
  if (totalSeconds <= 0) return '';
  return clockText('$totalSeconds');
}

String decodeHtmlText(String value) {
  if (value.isEmpty || !value.contains('&')) return value;
  return (html_parser.parseFragment(value).text ?? '').trim();
}

String creatorKind(String pageUrl) {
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

Uri pageUri(String route, int page, {Map<String, String>? extraQuery}) {
  final normalized = absoluteSiteUrl(route);
  final parsed =
      Uri.tryParse(normalized.isEmpty ? route : normalized) ??
      Uri.https(SiteProfile.host, '/');
  final resolved = parsed.hasScheme && parsed.host.isNotEmpty
      ? parsed
      : Uri.https(SiteProfile.host, '/').resolveUri(parsed);
  final parameters = Map<String, String>.from(resolved.queryParameters);
  if (extraQuery != null) {
    for (final entry in extraQuery.entries) {
      if (entry.value.isEmpty) {
        parameters.remove(entry.key);
      } else {
        parameters[entry.key] = entry.value;
      }
    }
  }
  if (page > 1) {
    parameters['page'] = '$page';
  } else {
    parameters.remove('page');
  }
  // Rebuild without query or fragment so empty parameters never leave `?`.
  final bare = Uri(
    scheme: resolved.scheme,
    host: resolved.host,
    port: resolved.hasPort ? resolved.port : null,
    path: resolved.path,
  );
  return SiteProfile.canonicalize(
    parameters.isEmpty ? bare : bare.replace(queryParameters: parameters),
  );
}

html_dom.Element? mediaContainer(html_dom.Element link) {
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

String imageUrl(html_dom.Element? image) {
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
    final value = absoluteSiteUrl(image.attributes[attribute] ?? '');
    if (value.isNotEmpty && !isPlaceholderImageUrl(value)) return value;
  }
  for (final attribute in const ['data-srcset', 'srcset']) {
    final candidates = (image.attributes[attribute] ?? '').split(',');
    for (final candidate in candidates.reversed) {
      final rawUrl = candidate.trim().split(_whitespaceSplit).firstOrNull ?? '';
      final value = absoluteSiteUrl(rawUrl);
      if (value.isNotEmpty && !isPlaceholderImageUrl(value)) return value;
    }
  }
  final style = image.attributes['style'] ?? '';
  final backgroundMatch = _backgroundUrlPattern.firstMatch(style);
  final backgroundUrl = absoluteSiteUrl(backgroundMatch?.group(1) ?? '');
  if (backgroundUrl.isNotEmpty && !isPlaceholderImageUrl(backgroundUrl)) {
    return backgroundUrl;
  }
  final sourceUrl = absoluteSiteUrl(image.attributes['src'] ?? '');
  return isPlaceholderImageUrl(sourceUrl) ? '' : sourceUrl;
}

String preferredThumbnailUrl(Iterable<Object?> values) {
  var selected = '';
  var selectedScore = -1;
  for (final value in values) {
    final url = absoluteSiteUrl(value?.toString() ?? '');
    if (url.isEmpty || isPlaceholderImageUrl(url)) continue;
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final score = switch (host) {
      'pix-fl.phncdn.com' => 3,
      'pix-cdn77.phncdn.com' => 0,
      _ when SiteProfile.isSiteHost(host) => 0,
      _ => 2,
    };
    if (score > selectedScore) {
      selected = url;
      selectedScore = score;
    }
  }
  return selected;
}

String photoIdFromPageUrl(String pageUrl) {
  final uri = Uri.tryParse(pageUrl);
  if (uri == null) return '';
  final lowerPath = uri.path.toLowerCase();
  final queryId = firstText([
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

bool isPlaceholderImageUrl(String url) {
  final lower = url.toLowerCase();
  if (lower.contains('{index}') || lower.contains('%7bindex%7d')) return true;
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? lower;
  return path.contains('placeholder') ||
      path.endsWith('/blank.gif') ||
      path.endsWith('/spacer.gif') ||
      path.endsWith('/transparent.gif') ||
      path.endsWith('/loading.gif') ||
      path.endsWith('/pixel.gif');
}

String absoluteSiteUrl(String raw) {
  final value = raw.trim().replaceAll(r'\/', '/');
  if (value.isEmpty || value == '#' || value.startsWith('data:')) return '';
  if (value.startsWith('//')) {
    final uri = Uri.tryParse('https:$value');
    return uri == null ? '' : SiteProfile.canonicalize(uri).toString();
  }
  final uri = Uri.tryParse(value);
  if (uri == null) return '';
  if (uri.hasScheme) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return '';
    return SiteProfile.canonicalize(uri).toString();
  }
  return SiteProfile.canonicalize(
    Uri.https(SiteProfile.host).resolveUri(uri),
  ).toString();
}

int parseCompactNumber(String raw) {
  final normalized = raw
      .toLowerCase()
      .replaceAll(_nbspPattern, ' ')
      // Thousands separators: "1,234,567" and "12 345" are whole numbers.
      .replaceAll(_thousandsSeparator, '')
      .replaceAll(',', '.')
      .trim();
  final match = _compactNumberPattern.firstMatch(normalized);
  if (match == null) return 0;
  final number = double.tryParse(match.group(1) ?? '') ?? 0;
  final suffix = match.group(2) ?? '';
  final multiplier = switch (suffix) {
    'k' || 'к' || 'тыс' => 1000,
    'm' || 'м' || 'млн' => 1000000,
    'b' || 'млрд' => 1000000000,
    _ => 1,
  };
  return (number * multiplier).round();
}

int enclosingObjectStart(String source, int fromIndex) {
  var depth = 0;
  for (var index = fromIndex; index >= 0; index--) {
    final char = source[index];
    if (char == '}') {
      depth++;
    } else if (char == '{') {
      if (depth == 0) return index;
      depth--;
    }
  }
  return -1;
}

String? extractBalancedObject(String source, int start) {
  if (start < 0 || start >= source.length || source[start] != '{') {
    return null;
  }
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

Object? tryDecodeJson(String source) {
  try {
    return jsonDecode(source);
  } on FormatException {
    return null;
  }
}
