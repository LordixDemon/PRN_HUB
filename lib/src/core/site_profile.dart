abstract final class SiteProfile {
  static const host = 'rt.pornhub.com';
  static const origin = 'https://rt.pornhub.com';
  static const userAgent =
      'Mozilla/5.0 (Linux; Android 16; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/151.0.0.0 Mobile Safari/537.36';
  static const desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/151.0.0.0 Safari/537.36';
  static const acceptLanguage = 'ru-RU,ru;q=0.9,en;q=0.8';

  static const imageHeaders = {
    'Referer': 'https://rt.pornhub.com/',
    'User-Agent': userAgent,
    'Accept-Language': acceptLanguage,
  };

  static bool isSiteHost(String hostName) {
    final normalized = hostName.trim().toLowerCase();
    return normalized == 'pornhub.com' || normalized.endsWith('.pornhub.com');
  }

  static Uri canonicalize(Uri uri) {
    var result = uri;
    if (result.scheme == 'http') {
      result = result.replace(scheme: 'https');
    }
    final lowerHost = result.host.toLowerCase();
    if (lowerHost == 'www.pornhub.com' ||
        lowerHost == 'pornhub.com' ||
        lowerHost == 'm.pornhub.com') {
      result = result.replace(host: host);
    }
    return result;
  }

  static String canonicalPageUrl(String pageUrl) {
    final trimmed = pageUrl.trim();
    if (trimmed.isEmpty) return '$origin/';
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return '$origin/';
    if (!uri.hasScheme) {
      if (trimmed.startsWith('//')) {
        final withScheme = Uri.tryParse('https:$trimmed');
        return withScheme == null
            ? '$origin/'
            : canonicalize(withScheme).toString();
      }
      return canonicalize(Uri.parse(origin).resolveUri(uri)).toString();
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return '$origin/';
    return canonicalize(uri).toString();
  }

  static Map<String, String> playerHeaders(String pageUrl) => {
    // CDN edges are pickier about mobile UA on some HLS hosts.
    'User-Agent': desktopUserAgent,
    'Referer': canonicalPageUrl(pageUrl),
    'Origin': origin,
    'Accept': '*/*',
    'Accept-Language': acceptLanguage,
  };
}
