import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../models.dart';
import 'html_parsing_utils.dart';
import 'video_card_parser.dart';

final _trailingSlash = RegExp(r'/$');
final _digitsOnly = RegExp(r'^[\d\s.,]*$');
final _leadingBioLabel = RegExp(r'^(?:о|about)\s*:\s*', caseSensitive: false);
final _collapseWhitespace = RegExp(r'\s+');

abstract final class CreatorPageParser {
  static const _embeddedShortiesSelector =
      'ul.modelShorties__recent__videos > li[data-video-vkey]';

  static const _primaryVideoSelectors = <String>[
    'ul#mostRecentVideosSection > li[data-video-vkey]',
    'ul#videoLists > li[data-video-vkey]',
    'ul#claimedVideosSection > li[data-video-vkey]',
    'ul#moreData > li[data-video-vkey]',
    'ul.latestThumbDesign.videoList.clearfix.landing > li[data-video-vkey]',
    'ul.videoList.clearfix:not(.scrollable) > li[data-video-vkey]',
    'li[data-video-vkey], article[data-video-vkey], div[data-video-vkey]',
  ];

  static CreatorProfile parse(CreatorSummary seed, String source) {
    final document = html_parser.parse(source);
    final canonicalUrl = absoluteSiteUrl(
      document.querySelector('link[rel="canonical"]')?.attributes['href'] ??
          seed.pageUrl,
    );
    final kind = seed.kind.isEmpty ? creatorKind(canonicalUrl) : seed.kind;
    final name = firstText([
      document
          .querySelector(
            'h1.username, h1.profile-name, .nameHolder h1, '
            'h1[itemprop="name"], h1',
          )
          ?.text,
      seed.name,
    ]);
    final avatarUrl = firstText([
      imageUrl(
        document.querySelector(
          'img#getAvatar, .avatarWrapper img, img.profileAvatar, '
          '.profile-avatar img, .userAvatar img, .avatar img, '
          'img[itemprop="image"]',
        ),
      ),
      seed.avatarUrl,
    ]);
    final coverUrl = imageUrl(
      document.querySelector(
        '.profileHeader .imageWrapper > img, .coverImage img, '
        '.profile-cover img, .coverPhoto img, .backgroundImage img, '
        'img.profileHeaderBackground',
      ),
    );
    final verified = seed.verified || _hasProfileVerifiedBadge(document);

    // Only the creator's own bio: the page's meta description is the site's
    // SEO boilerplate ("watch … only on …"), not information about them.
    final rawBio = decodeHtmlText(
      firstText([
        document
            .querySelector(
              '.aboutContent p.description, .aboutContent .description, '
              '.aboutMeSection, .channelDescription, .profileBio, '
              '.profile-description, .bio, [itemprop="description"], '
              'p.description',
            )
            ?.text,
      ]),
    );
    final description = _cleanBio(rawBio);

    var discoveredVideosUrl = _sectionUrl(document, canonicalUrl, const [
      'video',
      'upload',
    ]);
    if (kind == 'user' && discoveredVideosUrl != null) {
      discoveredVideosUrl = _normalizeUserVideosUrl(discoveredVideosUrl);
    }
    final videosUrl = discoveredVideosUrl ?? canonicalUrl;
    final photosUrl = _sectionUrl(document, canonicalUrl, const [
      'photo',
      'album',
    ]);
    final discoveredShortsUrl = _sectionUrl(document, canonicalUrl, const [
      'shortie',
      'shorts',
    ]);

    final creatorSummary = CreatorSummary(
      name: name,
      pageUrl: canonicalUrl,
      avatarUrl: avatarUrl,
      kind: kind,
      verified: verified,
    );

    final embeddedShorts =
        VideoCardParser.parseDocument(document, _embeddedShortiesSelector)
            .map(
              (video) => video.creator == null
                  ? video.copyWith(creator: creatorSummary)
                  : video,
            )
            .toList(growable: false);

    final shortsUrl =
        discoveredShortsUrl ??
        (embeddedShorts.isNotEmpty ? '$canonicalUrl#shorties' : null);

    final videoCount = _sectionCount(
      document,
      videosUrl,
      fallbackSelectors: const [
        '.videosCount',
        '[data-videos-count]',
        '.videosSectionCount',
      ],
    );
    final photoCount = photosUrl == null
        ? 0
        : _sectionCount(
            document,
            photosUrl,
            fallbackSelectors: const ['.photosCount', '[data-photos-count]'],
          );
    var shortsCount = shortsUrl == null
        ? 0
        : _sectionCount(
            document,
            shortsUrl,
            fallbackSelectors: const ['.shortiesCount', '.shortsCount'],
          );
    if (shortsCount == 0 && embeddedShorts.isNotEmpty) {
      shortsCount = embeddedShorts.length;
    }

    return CreatorProfile(
      creator: creatorSummary,
      description: description,
      avatarUrl: avatarUrl,
      coverUrl: coverUrl,
      videosUrl: videosUrl,
      photosUrl: photosUrl,
      shortsUrl: shortsUrl,
      videoCount: videoCount,
      photoCount: photoCount,
      shortsCount: shortsCount,
      embeddedShorts: List<VideoSummary>.unmodifiable(embeddedShorts),
    );
  }

  /// Parses creator videos from their primary paginated list while excluding
  /// navigation chrome, pinned shorties, and secondary recommendation blocks
  /// that otherwise cause page 1 / page 2 duplicates.
  static List<VideoSummary> parseVideos(String source) {
    final document = html_parser.parse(source);
    for (final excluded in document.querySelectorAll(
      'header, #header, .headerSubMenu, nav, footer, #footer, '
      'ul.modelShorties__recent__videos',
    )) {
      excluded.remove();
    }
    for (final selector in _primaryVideoSelectors) {
      final parsed = VideoCardParser.parseDocument(document, selector);
      if (parsed.isNotEmpty) return parsed;
    }
    return const [];
  }

  static List<VideoSummary> parseEmbeddedShorts(String source) =>
      VideoCardParser.parse(source, _embeddedShortiesSelector);

  static String _normalizeUserVideosUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final cleanPath = uri.path.replaceFirst(_trailingSlash, '');
    if (cleanPath.endsWith('/videos')) {
      return uri.replace(path: '$cleanPath/public').toString();
    }
    return url;
  }

  static String _cleanBio(String raw) {
    final cleaned = raw
        .replaceAll(_collapseWhitespace, ' ')
        .trim()
        .replaceFirst(_leadingBioLabel, '')
        .trim();
    final lower = cleaned.toLowerCase();
    if (lower.contains('pornhub.com') &&
        (lower.startsWith('watch ') || lower.startsWith('смотрите '))) {
      return '';
    }
    return cleaned;
  }

  static bool _insideVideoCardOrChrome(html_dom.Element element) {
    for (var node = element.parent; node != null; node = node.parent) {
      if (node.attributes.containsKey('data-video-vkey')) return true;
      final tag = node.localName;
      if (tag == 'header' || tag == 'nav' || tag == 'footer') return true;
      if (tag == 'ul' && node.className.toLowerCase().contains('videolist')) {
        return true;
      }
    }
    return false;
  }

  static bool _hasProfileVerifiedBadge(html_dom.Document document) {
    for (final badge in document.querySelectorAll(
      '.profileHeader .verified-icon, '
      '.profileHeader .ph-icon-badge-verified, '
      '.profileHeader .verifiedIcon, '
      '.profileHeader .award-icon, '
      '.profileHeader .producer-icon, '
      '.nameHolder .verified-icon, '
      '.nameHolder .ph-icon-badge-verified, '
      '.channelHeader .verified-icon, '
      '.titleBtnWrapper .verified-icon, '
      '.profileUserName .verified-icon, '
      '.modelVerified, '
      'i.verified-icon.userBadges, '
      'span.verified-icon.userBadges, '
      'span.badgeIcon.ph-icon-badge-verified',
    )) {
      if (!_insideVideoCardOrChrome(badge)) return true;
    }
    return false;
  }

  static String? _sectionUrl(
    html_dom.Document document,
    String creatorUrl,
    List<String> keywords,
  ) {
    final baseUri = Uri.tryParse(creatorUrl);
    if (baseUri == null) return null;
    final basePath = baseUri.path.replaceFirst(_trailingSlash, '');
    String? bestUrl;
    var bestScore = -1;
    for (final link in document.querySelectorAll('a[href]')) {
      final absolute = absoluteSiteUrl(link.attributes['href'] ?? '');
      final uri = Uri.tryParse(absolute);
      if (uri == null || uri.host != baseUri.host) continue;
      // Reject sort/pagination links (e.g. `/channels/x/videos?o=ra` or `?page=2`).
      if (uri.queryParameters.containsKey('o') ||
          uri.queryParameters.containsKey('page') ||
          uri.queryParameters.containsKey('t')) {
        continue;
      }
      final path = uri.path.replaceFirst(_trailingSlash, '');
      if (basePath.isNotEmpty &&
          path != basePath &&
          !path.startsWith('$basePath/')) {
        continue;
      }
      final signal = '${uri.path}?${uri.query} ${link.text}'.toLowerCase();
      if (!keywords.any(signal.contains)) continue;
      final cleanUri = Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
        path: path,
        queryParameters: uri.queryParameters.isEmpty
            ? null
            : uri.queryParameters,
      );
      final cleanUrl = cleanUri.toString();
      final subPath = basePath.isNotEmpty && path.startsWith('$basePath/')
          ? path.substring(basePath.length + 1).toLowerCase()
          : '';
      // Prefer direct `/videos`, `/videos/public`, `/photos`, `/shorties` over
      // deeper sub-routes like `/videos/upload` or base page matches.
      var score = 1;
      if (subPath == 'videos/public') {
        score = 5;
      } else if (subPath == 'videos' ||
          subPath == 'photos' ||
          subPath == 'shorties' ||
          subPath == 'shorts') {
        score = 4;
      } else if (subPath.isNotEmpty && !subPath.contains('/')) {
        score = 3;
      } else if (subPath.isNotEmpty) {
        score = 2;
      }
      if (score > bestScore) {
        bestScore = score;
        bestUrl = cleanUrl;
      }
    }
    return bestUrl;
  }

  static int _sectionCount(
    html_dom.Document document,
    String route, {
    List<String> fallbackSelectors = const [],
  }) {
    final target = Uri.tryParse(route);
    if (target != null) {
      final targetPath = target.path.replaceFirst(_trailingSlash, '');
      for (final link in document.querySelectorAll('a[href]')) {
        final uri = Uri.tryParse(
          absoluteSiteUrl(link.attributes['href'] ?? ''),
        );
        if (uri == null) continue;
        final linkPath = uri.path.replaceFirst(_trailingSlash, '');
        if (linkPath != targetPath) continue;
        // Pagination ("2", "3", "10" → /videos?page=N) shares the path; its
        // page number used to be shown as the video count.
        final text = link.text.trim();
        if (uri.queryParameters.containsKey('page') ||
            uri.queryParameters.containsKey('o') ||
            _digitsOnly.hasMatch(text)) {
          continue;
        }
        final value = parseCompactNumber(text);
        if (value > 0) return value;
      }
    }
    for (final selector in fallbackSelectors) {
      final node = document.querySelector(selector);
      if (node == null) continue;
      final value = parseCompactNumber(
        firstText([
          node.attributes['data-videos-count'],
          node.attributes['data-photos-count'],
          node.text,
        ]),
      );
      if (value > 0) return value;
    }
    return 0;
  }
}
