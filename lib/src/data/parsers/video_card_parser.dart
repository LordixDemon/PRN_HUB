import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../models.dart';
import 'html_parsing_utils.dart';

abstract final class VideoCardParser {
  static const verifiedBadgeSelector =
      '.ph-icon-badge-verified, .verified-icon, .verifiedIcon, '
      '.award-icon, .channel-icon, .producer-icon';
  static final RegExp _percentPattern = RegExp(r'(\d+(?:\.\d+)?)\s*%');
  static final RegExp _vrTokenPattern = RegExp(r'\bVR\b');

  static List<VideoSummary> parse(String source, String selector) {
    return parseDocument(html_parser.parse(source), selector);
  }

  static List<VideoSummary> parseDocument(
    html_dom.Document document,
    String selector,
  ) {
    final videos = <VideoSummary>[];
    final knownIds = <String>{};

    for (final card in document.querySelectorAll(selector)) {
      final id = card.attributes['data-video-vkey']?.trim() ?? '';
      if (id.isEmpty || !knownIds.add(id)) continue;

      final titleLink = card.querySelector(
        '.thumbnailTitle, .thumbnail-info .title a, .underThumb .title a',
      );
      final image = card.querySelector('.videoThumb, .js-videoThumb, img');
      final imageLink = card.querySelector(
        '.imageLink, .linkVideoThumb, a[href*="view_video.php?viewkey="]',
      );
      final fallbackVideoLink = card.querySelector(
        'a[href*="view_video.php?viewkey="]',
      );
      final href =
          titleLink?.attributes['href'] ??
          imageLink?.attributes['href'] ??
          fallbackVideoLink?.attributes['href'] ??
          '';
      final pageUrl = absoluteSiteUrl(href);
      final thumbnailUrl = preferredThumbnailUrl([
        absoluteSiteUrl(image?.attributes['src'] ?? ''),
        absoluteSiteUrl(image?.attributes['data-mediumthumb'] ?? ''),
        absoluteSiteUrl(image?.attributes['data-src'] ?? ''),
        absoluteSiteUrl(image?.attributes['data-thumb_url'] ?? ''),
        absoluteSiteUrl(imageLink?.attributes['data-poster'] ?? ''),
        imageUrl(image),
      ]);
      final title = decodeHtmlText(
        firstText([
          titleLink?.attributes['title'],
          titleLink?.text,
          image?.attributes['alt'],
          card.attributes['data-title'],
          fallbackVideoLink?.attributes['title'],
        ]),
      );
      if (title.isEmpty || pageUrl.isEmpty || thumbnailUrl.isEmpty) continue;

      final durationNode = card.querySelector('.duration, [data-duration]');
      final duration = clockText(
        firstText([
          // Badges (VR, HD, CC, language) share `.duration` with the time.
          durationNode?.querySelector('.time')?.text,
          durationNode?.text,
          durationNode?.attributes['data-duration'],
          card.attributes['data-duration'],
        ]),
      );
      final viewsText =
          card.querySelector('.videoViews, .views')?.text.trim() ?? '';
      final ratingText = firstText([
        card.querySelector('.rating-container .value, .rating .value')?.text,
        card.querySelector('.rating, .videoRating, .ratingPercentage')?.text,
      ]);
      final rating = _parseRatingPercent(ratingText);
      final isVr = _isVrCard(card, durationNode);
      final uploaderLink = card.querySelector(
        '.uploaderLink, .videoUploaderBlock a, a[href^="/model/"], '
        'a[href^="/pornstar/"], a[href^="/channels/"], '
        'a[href^="/users/"]',
      );
      final uploader = uploaderLink?.text.trim() ?? '';
      final creatorUrl = absoluteSiteUrl(
        uploaderLink?.attributes['href'] ?? '',
      );
      videos.add(
        VideoSummary(
          id: id,
          title: title,
          pageUrl: pageUrl,
          thumbnailUrl: thumbnailUrl,
          duration: duration,
          views: parseCompactNumber(viewsText),
          rating: rating,
          ratingCount: 0,
          publishDate: '',
          tags: const [],
          categories: const [],
          performers: uploader.isEmpty ? const [] : [uploader],
          previewUrl: _previewUrl(card, imageLink, image),
          isVr: isVr,
          creator: uploader.isEmpty
              ? null
              : CreatorSummary(
                  name: uploader,
                  pageUrl: creatorUrl,
                  avatarUrl: imageUrl(
                    uploaderLink?.parent?.querySelector('img'),
                  ),
                  kind: creatorKind(creatorUrl),
                  verified: card.querySelector(verifiedBadgeSelector) != null,
                ),
        ),
      );
    }
    return videos;
  }

  static String? _previewUrl(
    html_dom.Element card,
    html_dom.Element? link,
    html_dom.Element? image,
  ) {
    final raw = firstText([
      link?.attributes['data-webm'],
      image?.attributes['data-webm'],
      card.attributes['data-webm'],
      link?.attributes['data-mediabook'],
      image?.attributes['data-mediabook'],
    ]);
    return raw.isEmpty ? null : absoluteSiteUrl(raw);
  }

  static bool _isVrCard(html_dom.Element card, html_dom.Element? durationNode) {
    final attr = card.attributes['data-is-vr']?.trim().toLowerCase() ?? '';
    if (attr == 'true' || (int.tryParse(attr) ?? 0) > 0) return true;
    if (card.querySelector('.vrIcon, .vr-badge, .vr-thumbnail, .ph-icon-vr') !=
        null) {
      return true;
    }
    if (_vrTokenPattern.hasMatch(durationNode?.text ?? '')) return true;
    final hdText = card.querySelector('.hd-thumbnail')?.text ?? '';
    return _vrTokenPattern.hasMatch(hdText);
  }

  static double _parseRatingPercent(String raw) {
    final match = _percentPattern.firstMatch(raw);
    if (match == null) return 0;
    final parsed = double.tryParse(match.group(1) ?? '');
    if (parsed == null || parsed <= 0 || parsed > 100) return 0;
    return parsed;
  }
}
