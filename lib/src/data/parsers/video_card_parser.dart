part of '../pornhub_client.dart';

abstract final class _VideoCardParser {
  static List<VideoSummary> parse(String source, String selector) {
    final document = html_parser.parse(source);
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
      final pageUrl = _absoluteSiteUrl(href);
      final thumbnailUrl = _preferredThumbnailUrl([
        _absoluteSiteUrl(image?.attributes['src'] ?? ''),
        _absoluteSiteUrl(image?.attributes['data-src'] ?? ''),
        _absoluteSiteUrl(image?.attributes['data-path'] ?? ''),
        _absoluteSiteUrl(imageLink?.attributes['data-poster'] ?? ''),
        _imageUrl(image),
      ]);
      final title = _firstText([
        titleLink?.attributes['title'],
        titleLink?.text,
        image?.attributes['alt'],
        card.attributes['data-title'],
        fallbackVideoLink?.attributes['title'],
      ]);
      if (title.isEmpty || pageUrl.isEmpty || thumbnailUrl.isEmpty) continue;

      final durationNode = card.querySelector('.duration, [data-duration]');
      final duration = _firstText([
        durationNode?.text,
        durationNode?.attributes['data-duration'],
        card.attributes['data-duration'],
      ]);
      final viewsText =
          card.querySelector('.videoViews, .views')?.text.trim() ?? '';
      final uploaderLink = card.querySelector(
        '.uploaderLink, .videoUploaderBlock a, a[href^="/model/"], '
        'a[href^="/pornstar/"], a[href^="/channels/"], '
        'a[href^="/users/"]',
      );
      final uploader = uploaderLink?.text.trim() ?? '';
      final creatorUrl = _absoluteSiteUrl(
        uploaderLink?.attributes['href'] ?? '',
      );
      videos.add(
        VideoSummary(
          id: id,
          title: title,
          pageUrl: pageUrl,
          thumbnailUrl: thumbnailUrl,
          duration: duration,
          views: _parseCompactNumber(viewsText),
          rating: 0,
          ratingCount: 0,
          publishDate: '',
          tags: const [],
          categories: const [],
          performers: uploader.isEmpty ? const [] : [uploader],
          previewUrl: imageLink?.attributes['data-webm']?.trim(),
          creator: uploader.isEmpty
              ? null
              : CreatorSummary(
                  name: uploader,
                  pageUrl: creatorUrl,
                  avatarUrl: _imageUrl(
                    uploaderLink?.parent?.querySelector('img'),
                  ),
                  kind: _creatorKind(creatorUrl),
                ),
        ),
      );
    }
    return videos;
  }
}
