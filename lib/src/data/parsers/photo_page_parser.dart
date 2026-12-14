import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../core/site_profile.dart';
import '../models.dart';
import 'html_parsing_utils.dart';

final _explicitPhotoCountPattern = RegExp(
  r'((?:\d{1,3}(?:,\d{3})+|\d+(?:[.,]\d+)?)(?:[ \t]?(?:k|m|к|м|тыс|млн))?)[ \t]*(?:photos?|фото\S*|pics?|images?)',
  caseSensitive: false,
);
final _collapseWhitespace = RegExp(r'\s+');
final _trailingAlbumNoise = RegExp(
  r'(?:\s+\d+(?:[.,]\d+)?[ \t]*(?:photos?|фото\S*|pics?|images?)|\s+\d{1,3}%)+$',
  caseSensitive: false,
);

abstract final class PhotoPageParser {
  /// The site header carries a dropdown of popular albums and photos on every
  /// page; left in, a creator without photos would show strangers' albums.
  static html_dom.Document _contentOnly(String source) {
    final document = html_parser.parse(source);
    for (final chrome in document.querySelectorAll(
      'header, #header, .headerSubMenu, nav, footer, #footer',
    )) {
      chrome.remove();
    }
    return document;
  }

  static List<PhotoAlbumSummary> parseAlbums(
    String source, {
    String fallbackPageUrl = '',
  }) {
    final document = _contentOnly(source);
    final albums = <PhotoAlbumSummary>[];
    final knownUrls = <String>{};
    for (final link in document.querySelectorAll('a[href*="/album/"]')) {
      final pageUrl = absoluteSiteUrl(link.attributes['href'] ?? '');
      if (pageUrl.isEmpty || !knownUrls.add(pageUrl)) continue;
      final container = mediaContainer(link);
      final image =
          link.querySelector('img') ?? container?.querySelector('img');
      final coverUrl = firstText([
        imageUrl(image),
        imageUrl(link),
        imageUrl(container),
      ]);
      if (coverUrl.isEmpty) continue;
      final rawTitle = firstText([
        container
            ?.querySelector('.title-album, .album-title, .title, .albumTitle')
            ?.text,
        container?.attributes['title'],
        link.parent?.attributes['title'],
        link.attributes['title'],
        image?.attributes['alt'],
        _cleanFallbackAlbumTitle(link.text),
        'Фотоальбом',
      ]);
      final title = decodeHtmlText(
        rawTitle.replaceAll(_collapseWhitespace, ' ').trim(),
      );
      final uri = Uri.tryParse(pageUrl);
      albums.add(
        PhotoAlbumSummary(
          id: uri?.pathSegments.lastOrNull ?? pageUrl,
          title: title,
          pageUrl: pageUrl,
          coverUrl: coverUrl,
          photoCount: _extractPhotoCount(container),
        ),
      );
    }
    if (albums.isNotEmpty || fallbackPageUrl.isEmpty) return albums;
    // "No photos yet" page: nothing to fall back to.
    if (document.querySelector('.noResults') != null) return const [];

    final photos = parsePhotos(source);
    if (photos.isEmpty) return const [];
    return [
      PhotoAlbumSummary(
        id: 'profile-photos',
        title: 'Фото',
        pageUrl: fallbackPageUrl,
        coverUrl: photos.first.thumbnailUrl,
        photoCount: photos.length,
      ),
    ];
  }

  static String _cleanFallbackAlbumTitle(String raw) => raw
      .replaceAll(_collapseWhitespace, ' ')
      .trim()
      .replaceFirst(_trailingAlbumNoise, '')
      .trim();

  static int _extractPhotoCount(html_dom.Element? container) {
    if (container == null) return 0;
    final explicitNode = container.querySelector(
      '.album-photo-counter, .photoCount, .photosAmount, .albumCount, .count, '
      '[data-photo-count]',
    );
    if (explicitNode != null) {
      final count = parseCompactNumber(
        firstText([
          explicitNode.attributes['data-photo-count'],
          explicitNode.text,
        ]),
      );
      if (count > 0) return count;
    }
    final attrCount = parseCompactNumber(
      container.attributes['data-photo-count'] ?? '',
    );
    if (attrCount > 0) return attrCount;
    final match = _explicitPhotoCountPattern.firstMatch(container.text);
    if (match != null) {
      return parseCompactNumber(match.group(1) ?? '');
    }
    return 0;
  }

  static List<PhotoItem> parsePhotos(String source) {
    final document = _contentOnly(source);
    final photos = <PhotoItem>[];
    final knownIds = <String>{};

    for (final link in document.querySelectorAll('a[href]')) {
      final pageUrl = absoluteSiteUrl(link.attributes['href'] ?? '');
      final id = photoIdFromPageUrl(pageUrl);
      if (id.isEmpty || !knownIds.add(id)) continue;
      final container = mediaContainer(link);
      final image =
          link.querySelector('img') ?? container?.querySelector('img');
      final thumbnailUrl = firstText([
        imageUrl(image),
        imageUrl(link),
        imageUrl(container),
      ]);
      if (thumbnailUrl.isEmpty || isPlaceholderImageUrl(thumbnailUrl)) {
        knownIds.remove(id);
        continue;
      }
      photos.add(
        PhotoItem(
          id: id,
          title: firstText([
            link.attributes['title'],
            image?.attributes['alt'],
            container?.querySelector('.title')?.text,
            'Фото',
          ]),
          pageUrl: pageUrl,
          imageUrl: firstText([
            absoluteSiteUrl(image?.attributes['data-full'] ?? ''),
            absoluteSiteUrl(image?.attributes['data-original'] ?? ''),
            thumbnailUrl,
          ]),
          thumbnailUrl: thumbnailUrl,
        ),
      );
    }

    for (final card in document.querySelectorAll(
      '[data-photo-id], [data-photoid], [data-photo]',
    )) {
      final id = firstText([
        card.attributes['data-photo-id'],
        card.attributes['data-photoid'],
        card.attributes['data-photo'],
      ]);
      if (id.isEmpty || !knownIds.add(id)) continue;
      final image = card.localName == 'img' ? card : card.querySelector('img');
      final thumbnailUrl = firstText([imageUrl(image), imageUrl(card)]);
      if (thumbnailUrl.isEmpty || isPlaceholderImageUrl(thumbnailUrl)) {
        knownIds.remove(id);
        continue;
      }
      final rawUrl = card.localName == 'a'
          ? card.attributes['href'] ?? ''
          : card.querySelector('a[href]')?.attributes['href'] ?? '';
      final candidatePageUrl = absoluteSiteUrl(rawUrl);
      final pageUrl = photoIdFromPageUrl(candidatePageUrl).isNotEmpty
          ? candidatePageUrl
          : Uri.https(SiteProfile.host, '/photo/$id').toString();
      photos.add(
        PhotoItem(
          id: id,
          title: firstText([
            image?.attributes['alt'],
            card.attributes['data-title'],
            'Фото',
          ]),
          pageUrl: pageUrl,
          imageUrl: firstText([
            absoluteSiteUrl(image?.attributes['data-full'] ?? ''),
            absoluteSiteUrl(image?.attributes['data-original'] ?? ''),
            thumbnailUrl,
          ]),
          thumbnailUrl: thumbnailUrl,
        ),
      );
    }
    return photos;
  }

  static String diagnosticShape(String source, String albumId) {
    final document = html_parser.parse(source);
    final scripts = document.querySelectorAll('script');
    final photoRoutes = document
        .querySelectorAll('a[href]')
        .map((link) => Uri.tryParse(link.attributes['href'] ?? '')?.path ?? '')
        .where((path) => path.toLowerCase().contains('photo'))
        .toSet()
        .take(8)
        .join(',');
    return 'ALBUM shape id=$albumId bytes=${source.length} '
        'images=${document.querySelectorAll('img').length} '
        'photo_links=${document.querySelectorAll('a[href*="photo"]').length} '
        'data_photo=${document.querySelectorAll('[data-photo-id], [data-photoid], [data-photo]').length} '
        'photo_id_scripts=${scripts.where((script) => script.text.contains('photo_id') || script.text.contains('photoId')).length} '
        'routes=${photoRoutes.isEmpty ? '-' : photoRoutes}';
  }

  static String parseFullImageUrl(String source, {required String fallback}) {
    final document = html_parser.parse(source);
    return absoluteSiteUrl(
      firstText([
        imageUrl(
          document.querySelector(
            '#photoImageSection img, .photoImageSection img, '
            '.photoWrapper img, img[itemprop="contentUrl"]',
          ),
        ),
        document
            .querySelector('meta[property="og:image"]')
            ?.attributes['content'],
        fallback,
      ]),
    );
  }
}
