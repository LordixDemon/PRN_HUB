part of '../pornhub_client.dart';

abstract final class _CreatorPageParser {
  static CreatorProfile parse(CreatorSummary seed, String source) {
    final document = html_parser.parse(source);
    final canonicalUrl = _absoluteSiteUrl(
      document.querySelector('link[rel="canonical"]')?.attributes['href'] ??
          seed.pageUrl,
    );
    final name = _firstText([
      document
          .querySelector(
            'h1.username, h1.profile-name, .nameHolder h1, '
            'h1[itemprop="name"], h1',
          )
          ?.text,
      seed.name,
    ]);
    final avatarUrl = _firstText([
      _imageUrl(
        document.querySelector(
          'img.profileAvatar, .profile-avatar img, .userAvatar img, '
          '.avatar img, img[itemprop="image"]',
        ),
      ),
      seed.avatarUrl,
    ]);
    final coverUrl = _imageUrl(
      document.querySelector(
        '.coverImage img, .profile-cover img, .coverPhoto img, '
        '.backgroundImage img, img.profileHeaderBackground',
      ),
    );
    final description = _decodeHtmlText(
      _firstText([
        document
            .querySelector(
              '.aboutMeSection, .profileBio, .profile-description, '
              '[itemprop="description"]',
            )
            ?.text,
        document
            .querySelector('meta[name="description"]')
            ?.attributes['content'],
      ]),
    );
    final videosUrl =
        _sectionUrl(document, canonicalUrl, const ['video', 'upload']) ??
        canonicalUrl;
    final photosUrl = _sectionUrl(document, canonicalUrl, const [
      'photo',
      'album',
    ]);
    final shortsUrl = _sectionUrl(document, canonicalUrl, const [
      'shortie',
      'shorts',
    ]);

    return CreatorProfile(
      creator: CreatorSummary(
        name: name,
        pageUrl: canonicalUrl,
        avatarUrl: avatarUrl,
        kind: seed.kind.isEmpty ? _creatorKind(canonicalUrl) : seed.kind,
      ),
      description: description,
      avatarUrl: avatarUrl,
      coverUrl: coverUrl,
      videosUrl: videosUrl,
      photosUrl: photosUrl,
      shortsUrl: shortsUrl,
      videoCount: _sectionCount(document, videosUrl),
      photoCount: photosUrl == null ? 0 : _sectionCount(document, photosUrl),
      shortsCount: shortsUrl == null ? 0 : _sectionCount(document, shortsUrl),
    );
  }

  static String? _sectionUrl(
    html_dom.Document document,
    String creatorUrl,
    List<String> keywords,
  ) {
    final baseUri = Uri.tryParse(creatorUrl);
    if (baseUri == null) return null;
    final basePath = baseUri.path.replaceFirst(RegExp(r'/$'), '');
    for (final link in document.querySelectorAll('a[href]')) {
      final absolute = _absoluteSiteUrl(link.attributes['href'] ?? '');
      final uri = Uri.tryParse(absolute);
      if (uri == null || uri.host != baseUri.host) continue;
      final path = uri.path.replaceFirst(RegExp(r'/$'), '');
      if (basePath.isNotEmpty && !path.startsWith(basePath)) continue;
      final signal = '${uri.path}?${uri.query} ${link.text}'.toLowerCase();
      if (keywords.any(signal.contains)) return absolute;
    }
    return null;
  }

  static int _sectionCount(html_dom.Document document, String route) {
    final target = Uri.tryParse(route);
    if (target == null) return 0;
    for (final link in document.querySelectorAll('a[href]')) {
      final uri = Uri.tryParse(_absoluteSiteUrl(link.attributes['href'] ?? ''));
      if (uri == null || uri.path != target.path) continue;
      final value = _parseCompactNumber(link.text);
      if (value > 0) return value;
    }
    return 0;
  }
}
