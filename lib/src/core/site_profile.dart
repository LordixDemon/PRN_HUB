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

  static Uri canonicalize(Uri uri) {
    if (uri.host == 'www.pornhub.com' || uri.host == 'pornhub.com') {
      return uri.replace(host: host);
    }
    return uri;
  }

  static String canonicalPageUrl(String pageUrl) {
    final uri = Uri.tryParse(pageUrl);
    return uri == null ? '$origin/' : canonicalize(uri).toString();
  }

  static Map<String, String> playerHeaders(String pageUrl) => {
    'User-Agent': userAgent,
    'Referer': canonicalPageUrl(pageUrl),
    'Origin': origin,
    'Accept': '*/*',
    'Accept-Language': acceptLanguage,
  };
}
