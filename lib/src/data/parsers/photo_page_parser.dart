part of '../pornhub_client.dart';

abstract final class _PhotoPageParser {
  static List<PhotoAlbumSummary> parseAlbums(
    String source, {
    String fallbackPageUrl = '',
  }) {
    final document = html_parser.parse(source);
    final albums = <PhotoAlbumSummary>[];
    final knownUrls = <String>{};
    for (final link in document.querySelectorAll('a[href*="/album/"]')) {
      final pageUrl = _absoluteSiteUrl(link.attributes['href'] ?? '');
      if (pageUrl.isEmpty || !knownUrls.add(pageUrl)) continue;
      final container = _mediaContainer(link);
      final image =
          link.querySelector('img') ?? container?.querySelector('img');
      final coverUrl = _firstText([
        _imageUrl(image),
        _imageUrl(link),
        _imageUrl(container),
      ]);
      if (coverUrl.isEmpty) continue;
      final title = _firstText([
        link.attributes['title'],
        container?.querySelector('.title, .albumTitle')?.text,
        link.text,
        image?.attributes['alt'],
        'Фотоальбом',
      ]);
      final uri = Uri.tryParse(pageUrl);
      albums.add(
        PhotoAlbumSummary(
          id: uri?.pathSegments.lastOrNull ?? pageUrl,
          title: title,
          pageUrl: pageUrl,
          coverUrl: coverUrl,
          photoCount: _parseCompactNumber(
            container
                    ?.querySelector('.photoCount, .photosAmount, .count')
                    ?.text ??
                container?.text ??
                '',
          ),
        ),
      );
    }
    if (albums.isNotEmpty || fallbackPageUrl.isEmpty) return albums;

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

  static List<PhotoItem> parsePhotos(String source) {
    final document = html_parser.parse(source);
    final photos = <PhotoItem>[];
    final knownIds = <String>{};

    for (final link in document.querySelectorAll('a[href]')) {
      final pageUrl = _absoluteSiteUrl(link.attributes['href'] ?? '');
      final id = _photoIdFromPageUrl(pageUrl);
      if (id.isEmpty || !knownIds.add(id)) continue;
      final container = _mediaContainer(link);
      final image =
          link.querySelector('img') ?? container?.querySelector('img');
      final thumbnailUrl = _firstText([
        _imageUrl(image),
        _imageUrl(link),
        _imageUrl(container),
      ]);
      if (thumbnailUrl.isEmpty || _isPlaceholderImageUrl(thumbnailUrl)) {
        knownIds.remove(id);
        continue;
      }
      photos.add(
        PhotoItem(
          id: id,
          title: _firstText([
            link.attributes['title'],
            image?.attributes['alt'],
            container?.querySelector('.title')?.text,
            'Фото',
          ]),
          pageUrl: pageUrl,
          imageUrl: _firstText([
            _absoluteSiteUrl(image?.attributes['data-full'] ?? ''),
            _absoluteSiteUrl(image?.attributes['data-original'] ?? ''),
            thumbnailUrl,
          ]),
          thumbnailUrl: thumbnailUrl,
        ),
      );
    }

    for (final card in document.querySelectorAll(
      '[data-photo-id], [data-photoid], [data-photo]',
    )) {
      final id = _firstText([
        card.attributes['data-photo-id'],
        card.attributes['data-photoid'],
        card.attributes['data-photo'],
      ]);
      if (id.isEmpty || !knownIds.add(id)) continue;
      final image = card.localName == 'img' ? card : card.querySelector('img');
      final thumbnailUrl = _firstText([_imageUrl(image), _imageUrl(card)]);
      if (thumbnailUrl.isEmpty || _isPlaceholderImageUrl(thumbnailUrl)) {
        knownIds.remove(id);
        continue;
      }
      final rawUrl = card.localName == 'a'
          ? card.attributes['href'] ?? ''
          : card.querySelector('a[href]')?.attributes['href'] ?? '';
      final candidatePageUrl = _absoluteSiteUrl(rawUrl);
      final pageUrl = _photoIdFromPageUrl(candidatePageUrl).isNotEmpty
          ? candidatePageUrl
          : Uri.https(SiteProfile.host, '/photo/$id').toString();
      photos.add(
        PhotoItem(
          id: id,
          title: _firstText([
            image?.attributes['alt'],
            card.attributes['data-title'],
            'Фото',
          ]),
          pageUrl: pageUrl,
          imageUrl: _firstText([
            _absoluteSiteUrl(image?.attributes['data-full'] ?? ''),
            _absoluteSiteUrl(image?.attributes['data-original'] ?? ''),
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
    return _absoluteSiteUrl(
      _firstText([
        _imageUrl(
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
