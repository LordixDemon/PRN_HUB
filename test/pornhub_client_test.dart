import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';

void main() {
  const summary = VideoSummary(
    id: 'fixture-id',
    title: 'Fixture video',
    pageUrl: 'https://www.pornhub.com/view_video.php?viewkey=fixture-id',
    thumbnailUrl: 'https://cdn.example/poster.jpg',
    duration: '12:34',
    views: 1200,
    rating: 97,
    ratingCount: 80,
    publishDate: '2026-01-01',
    tags: ['fixture'],
    categories: ['Fixture'],
    performers: [],
  );

  test('parses and sorts HLS streams from flashvars', () {
    final client = PornhubClient();
    addTearDown(client.close);
    final details = client.parseVideoPage(summary, _playerFixture);

    expect(details.streams.map((stream) => stream.height), [240, 720, 1080]);
    expect(details.streams.every((stream) => stream.isHls), isTrue);
    expect(details.streams.last.aspectRatio, closeTo(16 / 9, 0.01));
    expect(details.posterUrl, 'https://cdn.example/poster.jpg');
    expect(details.description, 'Fixture description');
    expect(details.uploader, 'Fixture channel');
    expect(details.creator?.pageUrl, 'https://rt.pornhub.com/model/fixture');
    expect(details.creator?.kind, 'model');
  });

  test('balanced flashvars extraction tolerates braces inside strings', () {
    final client = PornhubClient();
    addTearDown(client.close);
    const source = '''
      <script>
        var flashvars_1 = {"note":"text }; still inside", "nested":{"ok":true}};
        var after = true;
      </script>
    ''';

    final json = client.extractFlashvarsJson(source);
    expect(json, contains('"nested":{"ok":true}'));
    expect(json, isNot(contains('var after')));
  });

  test('ignores zero dimensions when deriving quality labels', () {
    final client = PornhubClient();
    addTearDown(client.close);
    final details = client.parseVideoPage(summary, _zeroDimensionFixture);

    expect(details.streams.map((stream) => stream.height), [720, 1080]);
    expect(details.streams.map((stream) => stream.quality), ['720p', '1080p']);
    expect(
      details.streams.map((stream) => stream.quality),
      isNot(contains('0p')),
    );
  });

  test('uses a nested JSON-LD VideoObject when flashvars are absent', () {
    final client = PornhubClient();
    addTearDown(client.close);

    final details = client.parseVideoPage(summary, _jsonLdOnlyVideoFixture);

    expect(details.streams, hasLength(1));
    expect(details.streams.single.format, 'mp4');
    expect(details.streams.single.quality, 'Авто');
    expect(details.posterUrl, 'https://cdn.example/json-ld-poster.jpg');
    expect(details.description, 'JSON-LD fallback description');
    expect(details.creator?.name, 'JSON-LD creator');
    expect(details.creator?.pageUrl, contains('/model/json-ld-creator'));
  });

  test('decodes HTML entities in the video description', () {
    final client = PornhubClient();
    addTearDown(client.close);
    final details = client.parseVideoPage(
      summary,
      _playerFixture.replaceFirst(
        'Fixture description',
        r'&Scy;&mcy;&ocy;&tcy;&rcy;&iecy;&tcy;&softcy;',
      ),
    );

    expect(details.description, 'Смотреть');
  });

  test('maps official catalog JSON into the domain model', () {
    final video = VideoSummary.fromWebmastersJson({
      'video_id': 'abc',
      'title': 'Catalog fixture',
      'url': 'https://example.test/view_video.php?viewkey=abc',
      'default_thumb': 'https://cdn.example/thumb.jpg',
      'duration': '03:21',
      'views': 12345,
      'rating': 96.5,
      'ratings': 20,
      'publish_date': '2026-01-02',
      'tags': [
        {'tag_name': 'tag'},
      ],
      'categories': [
        {'category': 'category'},
      ],
      'pornstars': [
        {'pornstar_name': 'performer'},
      ],
    });

    expect(video.id, 'abc');
    expect(video.views, 12345);
    expect(video.tags, ['tag']);
    expect(video.categories, ['category']);
    expect(video.performers, ['performer']);
  });

  test('VideoSummary copyWith preserves and can clear nullable fields', () {
    const creator = CreatorSummary(
      name: 'Fixture creator',
      pageUrl: 'https://rt.pornhub.com/model/fixture',
    );
    final original = summary.copyWith(
      previewUrl: 'https://cdn.example/preview.mp4',
      creator: creator,
    );

    final updated = original.copyWith(views: 2400, previewUrl: null);

    expect(updated.views, 2400);
    expect(updated.title, original.title);
    expect(updated.creator, same(creator));
    expect(updated.previewUrl, isNull);
  });

  test('prefers the stable thumbnail CDN exposed by metadata', () {
    final video = VideoSummary.fromWebmastersJson({
      'video_id': 'thumbnail-fixture',
      'title': 'Thumbnail fixture',
      'url': 'https://rt.pornhub.com/view_video.php?viewkey=thumbnail-fixture',
      'default_thumb': 'https://pix-cdn77.phncdn.com/default.jpg',
      'thumbs': [
        {'src': 'https://pix-cdn77.phncdn.com/frame.jpg'},
        {'src': 'https://pix-fl.phncdn.com/frame.jpg'},
      ],
    });

    expect(video.thumbnailUrl, 'https://pix-fl.phncdn.com/frame.jpg');
  });

  test('parses the curated homepage independently from newest', () {
    final client = PornhubClient();
    addTearDown(client.close);
    final videos = client.parseHomepage(_homepageFixture);

    expect(videos, hasLength(1));
    expect(videos.single.id, 'curated-fixture');
    expect(videos.single.title, 'Curated fixture');
    expect(videos.single.pageUrl, contains('view_video.php'));
    expect(videos.single.thumbnailUrl, 'https://cdn.example/thumb.jpg');
    expect(videos.single.views, 1200000);
    expect(videos.single.performers, ['Fixture channel']);
    expect(
      videos.single.creator?.pageUrl,
      'https://rt.pornhub.com/model/fixture',
    );
  });

  test('ignores watched overlay text and uses the displayed thumbnail', () {
    final client = PornhubClient();
    addTearDown(client.close);
    final videos = client.parseHomepage(_watchedOverlayHomepageFixture);

    expect(videos, hasLength(1));
    expect(videos.single.title, 'Actual video title');
    expect(
      videos.single.thumbnailUrl,
      'https://cdn.example/displayed-thumbnail.jpg',
    );
  });

  test('parses a catalog card without the standard title container', () {
    final client = PornhubClient();
    addTearDown(client.close);

    final videos = client.parseHomepage(_minimalVideoCardFixture);

    expect(videos.single.id, 'minimal-card');
    expect(videos.single.title, 'Fallback link title');
    expect(videos.single.duration, '00:11');
    expect(videos.single.pageUrl, contains('viewkey=minimal-card'));
  });

  test('loads further For You pages from paginated recommendations', () async {
    late Uri requestedUri;
    final client = PornhubClient(
      httpClient: MockClient((request) async {
        requestedUri = request.url;
        return http.Response(_homepageFixture, 200);
      }),
    );
    addTearDown(client.close);

    final videos = await client.fetchVideos(page: 2);

    expect(requestedUri.path, '/recommended');
    expect(requestedUri.queryParameters['page'], '2');
    expect(videos.single.id, 'curated-fixture');
  });

  test('refreshes rating metadata by video id', () async {
    late Uri requestedUri;
    final client = PornhubClient(
      httpClient: MockClient((request) async {
        requestedUri = request.url;
        return http.Response(
          r'''{"video":{"video_id":"fixture-id","title":"Fixture video","url":"https://example.test/video","default_thumb":"https://cdn.example/thumb.jpg","rating":91.25,"ratings":48,"views":1500}}''',
          200,
        );
      }),
    );
    addTearDown(client.close);

    final refreshed = await client.refreshSummary('fixture-id');

    expect(requestedUri.path, '/webmasters/video_by_id');
    expect(requestedUri.queryParameters['id'], 'fixture-id');
    expect(requestedUri.queryParameters['thumbsize'], 'large_hd');
    expect(refreshed.rating, 91.25);
    expect(refreshed.ratingCount, 48);
    expect(refreshed.views, 1500);
  });

  test('loads and sorts Best from the official monthly page', () async {
    final requests = <http.Request>[];
    final client = PornhubClient(
      httpClient: MockClient((incoming) async {
        requests.add(incoming);
        if (incoming.url.path == '/video') {
          return http.Response(_topRatedFixture, 200);
        }
        final id = incoming.url.queryParameters['id'];
        final isHigherRated = id == 'best-high';
        return http.Response(
          '''{"video":{"video_id":"$id","title":"Fixture","url":"https://rt.pornhub.com/view_video.php?viewkey=$id","default_thumb":"https://cdn.example/$id.jpg","rating":${isHigherRated ? 98.5 : 91.2},"ratings":${isHigherRated ? 140 : 300},"views":${isHigherRated ? 8000 : 12000}}}''',
          200,
        );
      }),
    );
    addTearDown(client.close);

    final videos = await client.fetchVideos(order: CatalogOrder.topRated);

    final catalogRequest = requests.first;
    expect(catalogRequest.url.host, 'rt.pornhub.com');
    expect(catalogRequest.url.path, '/video');
    expect(catalogRequest.url.queryParameters, containsPair('o', 'tr'));
    expect(catalogRequest.url.queryParameters, containsPair('t', 'm'));
    expect(catalogRequest.headers['Referer'], 'https://rt.pornhub.com/');
    expect(catalogRequest.headers['Sec-Fetch-Mode'], 'navigate');
    expect(
      requests.skip(1).map((request) => request.url.path),
      everyElement('/webmasters/video_by_id'),
    );
    expect(videos.map((video) => video.id), ['best-high', 'best-low']);
    expect(videos.map((video) => video.rating), [98.5, 91.2]);
    expect(videos.first.thumbnailUrl, 'https://cdn.example/high.jpg');
  });

  test('uses the original search route, order, and pagination', () async {
    final requests = <http.Request>[];
    final client = PornhubClient(
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/video/search') {
          return http.Response(_searchResultsFixture, 200);
        }
        return http.Response(
          r'''{"video":{"video_id":"search-result","title":"Search result","url":"https://rt.pornhub.com/view_video.php?viewkey=search-result","default_thumb":"https://cdn.example/search.jpg","rating":94.5,"ratings":80,"views":9000}}''',
          200,
        );
      }),
    );
    addTearDown(client.close);

    final videos = await client.fetchVideos(
      page: 3,
      query: 'fisting lesbian',
      order: CatalogOrder.newest,
    );

    final catalogRequest = requests.first;
    expect(catalogRequest.url.path, '/video/search');
    expect(
      catalogRequest.url.queryParameters,
      containsPair('search', 'fisting lesbian'),
    );
    expect(catalogRequest.url.queryParameters, containsPair('o', 'mr'));
    expect(catalogRequest.url.queryParameters, containsPair('page', '3'));
    expect(catalogRequest.url.queryParameters, isNot(contains('ordering')));
    expect(videos.single.id, 'search-result');
    expect(videos.single.rating, 94.5);
  });

  test('maps a segmented category to the original base category route', () async {
    final requests = <http.Request>[];
    final client = PornhubClient(
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/webmasters/categories') {
          return http.Response(
            r'''{"categories":[{"id":19,"category":"fisting"},{"id":1761,"category":"fisting-lesbian"}]}''',
            200,
          );
        }
        if (request.url.path == '/video') {
          return http.Response(_topRatedFixture, 200);
        }
        final id = request.url.queryParameters['id'];
        return http.Response(
          '''{"video":{"video_id":"$id","title":"Fixture","url":"https://rt.pornhub.com/view_video.php?viewkey=$id","default_thumb":"https://cdn.example/$id.jpg","rating":96,"ratings":100,"views":5000}}''',
          200,
        );
      }),
    );
    addTearDown(client.close);

    final videos = await client.fetchVideos(
      page: 2,
      category: 'fisting-lesbian',
    );

    final catalogRequest = requests.firstWhere(
      (request) => request.url.path == '/video',
    );
    expect(catalogRequest.url.queryParameters, containsPair('c', '19'));
    expect(
      catalogRequest.url.queryParameters,
      containsPair('segment', 'lesbian'),
    );
    expect(catalogRequest.url.queryParameters, containsPair('page', '2'));
    expect(catalogRequest.url.queryParameters, isNot(contains('o')));
    expect(videos, hasLength(2));
  });

  test('refreshes the official session and retries a 403 once', () async {
    final requests = <http.Request>[];
    final networkLog = <String>[];
    var metadataAttempts = 0;
    final client = PornhubClient(
      networkLog: networkLog.add,
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/') {
          return http.Response(
            '<html></html>',
            200,
            headers: {
              'set-cookie':
                  'sessid=session-cookie; Path=/, platform=mobile; Path=/',
            },
          );
        }
        metadataAttempts++;
        if (metadataAttempts == 1) {
          return http.Response('Forbidden', 403);
        }
        return http.Response(
          r'''{"video":{"video_id":"fixture-id","title":"Fixture","url":"https://rt.pornhub.com/view_video.php?viewkey=fixture-id","default_thumb":"https://cdn.example/fixture.jpg","rating":95,"ratings":20,"views":1000}}''',
          200,
        );
      }),
    );
    addTearDown(client.close);

    await client.refreshSummary('fixture-id');

    expect(metadataAttempts, 2);
    expect(requests.map((request) => request.url.path), [
      '/webmasters/video_by_id',
      '/',
      '/webmasters/video_by_id',
    ]);
    final retry = requests.last;
    expect(retry.headers['Cookie'], contains('sessid=session-cookie'));
    expect(retry.headers['Cookie'], contains('platform=mobile'));
    expect(retry.headers['Cache-Control'], 'no-cache');
    expect(networkLog, contains(contains('status=403')));
    expect(networkLog, contains(contains('session_refresh status=200')));
    expect(networkLog.join('\n'), isNot(contains('session-cookie')));
  });

  test('opens official page URLs directly on the regional host', () async {
    late http.Request request;
    final client = PornhubClient(
      httpClient: MockClient((incoming) async {
        request = incoming;
        return http.Response(_playerFixture, 200);
      }),
    );
    addTearDown(client.close);

    final details = await client.fetchVideoDetails(summary);

    expect(details.streams, isNotEmpty);
    expect(request.url.host, 'rt.pornhub.com');
    expect(request.headers['Referer'], 'https://rt.pornhub.com/');
    expect(request.headers['Sec-Fetch-Dest'], 'document');
    final playerHeaders = client.playerHeaders(summary.pageUrl);
    expect(playerHeaders['User-Agent'], contains('Chrome/151'));
    expect(playerHeaders['Referer'], contains('rt.pornhub.com'));
    expect(playerHeaders['Origin'], 'https://rt.pornhub.com');
    expect(playerHeaders['Accept'], '*/*');
    expect(playerHeaders['Accept-Language'], isNotEmpty);
  });

  test('parses creator profile sections and media counts', () {
    final client = PornhubClient();
    addTearDown(client.close);
    const creator = CreatorSummary(
      name: 'Fixture channel',
      pageUrl: 'https://rt.pornhub.com/model/fixture',
      kind: 'model',
    );

    final profile = client.parseCreatorProfile(creator, _creatorFixture);

    expect(profile.creator.name, 'Fixture Creator');
    expect(profile.creator.kind, 'model');
    expect(profile.avatarUrl, 'https://cdn.example/avatar.jpg');
    expect(profile.coverUrl, 'https://cdn.example/cover.jpg');
    expect(profile.description, 'Creator fixture biography.');
    expect(profile.videosUrl, 'https://rt.pornhub.com/model/fixture/videos');
    expect(profile.photosUrl, 'https://rt.pornhub.com/model/fixture/photos');
    expect(profile.shortsUrl, 'https://rt.pornhub.com/model/fixture/shorties');
    expect(profile.videoCount, 42);
    expect(profile.photoCount, 7);
    expect(profile.shortsCount, 3);
  });

  test('creator profile falls back to its canonical page without sections', () {
    final client = PornhubClient();
    addTearDown(client.close);
    const creator = CreatorSummary(
      name: 'Seed creator',
      pageUrl: 'https://rt.pornhub.com/users/seed-creator',
      avatarUrl: 'https://cdn.example/seed-avatar.jpg',
    );

    final profile = client.parseCreatorProfile(creator, _minimalCreatorFixture);

    expect(profile.creator.name, creator.name);
    expect(profile.creator.kind, 'user');
    expect(profile.description, 'Seed & fallback biography');
    expect(profile.avatarUrl, creator.avatarUrl);
    expect(profile.videosUrl, creator.pageUrl);
    expect(profile.photosUrl, isNull);
    expect(profile.shortsUrl, isNull);
  });

  test('loads paginated creator videos from the discovered route', () async {
    final requests = <http.Request>[];
    final client = PornhubClient(
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/model/fixture/videos') {
          return http.Response(_homepageFixture, 200);
        }
        return http.Response(
          r'''{"video":{"video_id":"curated-fixture","title":"Curated fixture","url":"https://rt.pornhub.com/view_video.php?viewkey=curated-fixture","default_thumb":"https://cdn.example/thumb.jpg","rating":96,"ratings":40,"views":1200000}}''',
          200,
        );
      }),
    );
    addTearDown(client.close);
    const creator = CreatorSummary(
      name: 'Fixture Creator',
      pageUrl: 'https://rt.pornhub.com/model/fixture',
      kind: 'model',
    );
    final profile = client.parseCreatorProfile(creator, _creatorFixture);

    final videos = await client.fetchCreatorVideos(profile, page: 2);

    expect(requests.first.url.path, '/model/fixture/videos');
    expect(requests.first.url.queryParameters, containsPair('page', '2'));
    expect(videos.single.id, 'curated-fixture');
    expect(videos.single.rating, 96);
    expect(videos.single.creator?.name, 'Fixture channel');
  });

  test('loads Shorts from the original route with pagination', () async {
    final requests = <http.Request>[];
    final client = PornhubClient(
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/shorties') {
          return http.Response(_shortsFixture, 200);
        }
        return http.Response(
          r'''{"video":{"video_id":"short-fixture","title":"Short fixture","url":"https://rt.pornhub.com/view_video.php?viewkey=short-fixture","default_thumb":"https://cdn.example/short.jpg","rating":95,"ratings":30,"views":8000,"tags":[{"tag_name":"vertical"}]}}''',
          200,
        );
      }),
    );
    addTearDown(client.close);

    final videos = await client.fetchShorts(page: 3);

    expect(requests.first.url.path, '/shorties');
    expect(requests.first.url.queryParameters, containsPair('page', '3'));
    expect(videos.single.id, 'short-fixture');
    expect(videos.single.rating, 95);
    expect(videos.single.creator?.name, 'Short creator');
  });

  test('parses Shorts from embedded application state', () {
    final client = PornhubClient();
    addTearDown(client.close);

    final videos = client.parseShortsPage(_embeddedShortsFixture);

    expect(videos.single.id, 'embedded-short');
    expect(videos.single.title, 'Embedded short');
    expect(videos.single.duration, '00:45');
    expect(videos.single.creator?.pageUrl, contains('/model/embedded'));
  });

  test('parses Shorts from a non-JSON JavaScript object', () {
    final client = PornhubClient();
    addTearDown(client.close);

    final videos = client.parseShortsPage(_javascriptShortsFixture);

    expect(videos.single.id, 'javascript-short');
    expect(videos.single.title, 'JavaScript short');
    expect(videos.single.thumbnailUrl, 'https://cdn.example/javascript.jpg');
  });

  test('parses Shorts from a JSON.parse JavaScript payload', () {
    final client = PornhubClient();
    addTearDown(client.close);

    final videos = client.parseShortsPage(_jsonParseShortsFixture);

    expect(videos.single.id, 'json-parse-short');
    expect(videos.single.title, 'JSON.parse short');
    expect(videos.single.duration, '00:29');
  });

  test(
    'loads tag directory and combines multiple tags in original search',
    () async {
      final requests = <http.Request>[];
      final client = PornhubClient(
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/webmasters/tags') {
            return http.Response(
              r'''{"tags":{"popular":["solo"],"f":[{"tag":"fitness"}]}}''',
              200,
            );
          }
          if (request.url.path == '/video/search') {
            return http.Response(_searchResultsFixture, 200);
          }
          return http.Response(
            r'''{"video":{"video_id":"search-result","title":"Search result","url":"https://rt.pornhub.com/view_video.php?viewkey=search-result","default_thumb":"https://cdn.example/search.jpg","rating":94,"ratings":20,"views":9000,"tags":[{"tag_name":"fitness"},{"tag_name":"solo"}]}}''',
            200,
          );
        }),
      );
      addTearDown(client.close);

      final tags = await client.fetchTags(prefix: 'fitness');
      final videos = await client.fetchTaggedVideos(
        tags: const ['fitness', 'solo', 'FITNESS'],
        page: 2,
        order: CatalogOrder.newest,
      );

      expect(tags, ['fitness', 'solo']);
      final tagRequest = requests.firstWhere(
        (request) => request.url.path == '/webmasters/tags',
      );
      expect(tagRequest.url.queryParameters, containsPair('list', 'f'));
      final search = requests.firstWhere(
        (request) => request.url.path == '/video/search',
      );
      expect(search.url.queryParameters['search'], 'fitness solo');
      expect(search.url.queryParameters, containsPair('o', 'mr'));
      expect(search.url.queryParameters, containsPair('page', '2'));
      expect(videos.single.tags, containsAll(['fitness', 'solo']));
    },
  );

  test(
    'requests the complete desktop layout for creator photo albums',
    () async {
      late http.Request capturedRequest;
      final client = PornhubClient(
        httpClient: MockClient((request) async {
          capturedRequest = request;
          return http.Response(_photoAlbumsFixture, 200);
        }),
      );
      addTearDown(client.close);
      const profile = CreatorProfile(
        creator: CreatorSummary(
          name: 'Fixture',
          pageUrl: 'https://rt.pornhub.com/users/fixture',
        ),
        description: '',
        avatarUrl: '',
        coverUrl: '',
        videosUrl: 'https://rt.pornhub.com/users/fixture/videos',
        photosUrl: 'https://rt.pornhub.com/users/fixture/photos',
      );

      final albums = await client.fetchCreatorPhotoAlbums(profile);

      expect(albums.single.id, '1234');
      expect(capturedRequest.headers['user-agent'], contains('Windows NT'));
    },
  );

  test('parses photo albums, photos, and full-size photo pages', () async {
    final client = PornhubClient(
      httpClient: MockClient(
        (_) async => http.Response(
          '<meta property="og:image" content="https://cdn.example/full.jpg">',
          200,
        ),
      ),
    );
    addTearDown(client.close);

    final albums = client.parsePhotoAlbums(_photoAlbumsFixture);
    final photos = client.parseAlbumPhotos(_albumFixture);
    final full = await client.fetchPhotoDetails(photos.single);

    expect(albums.single.id, '1234');
    expect(albums.single.title, 'Fixture album');
    expect(albums.single.photoCount, 12);
    expect(albums.single.coverUrl, 'https://cdn.example/album.jpg');
    expect(photos.single.id, '9876');
    expect(photos.single.thumbnailUrl, 'https://cdn.example/photo-thumb.jpg');
    expect(full.imageUrl, 'https://cdn.example/full.jpg');
  });

  test('parses album cards that expose data-photo-id only', () {
    final client = PornhubClient();
    addTearDown(client.close);

    final photos = client.parseAlbumPhotos(_dataPhotoAlbumFixture);

    expect(photos.single.id, 'data-photo');
    expect(photos.single.pageUrl, contains('/photo/data-photo'));
    expect(photos.single.thumbnailUrl, 'https://cdn.example/data-photo.jpg');
  });

  test('ignores photos navigation and keeps every real album photo', () {
    final client = PornhubClient();
    addTearDown(client.close);

    final photos = client.parseAlbumPhotos(_mixedAlbumFixture);

    expect(photos.map((photo) => photo.id), [
      'background-photo',
      'first-photo',
      'second-photo',
    ]);
    expect(photos.map((photo) => photo.thumbnailUrl), [
      'https://cdn.example/background.jpg',
      'https://cdn.example/first.jpg',
      'https://cdn.example/second.jpg',
    ]);
  });
}

const _playerFixture = r'''
<!doctype html>
<html>
<head>
  <script type="application/ld+json">
  {
    "@context": "https://schema.org",
    "@type": "VideoObject",
    "description": "Fixture description",
    "thumbnailUrl": "https://cdn.example/poster.jpg",
    "author": {"@type": "Organization", "name": "Fixture channel", "url": "/model/fixture"}
  }
  </script>
</head>
<body>
  <div id="videoUploaderBlock">
    <a class="uploaderLink" href="/model/fixture">Fixture channel</a>
  </div>
  <script>
    var flashvars_123 = {
      "image_url": "https://cdn.example/poster.jpg",
      "mediaDefinitions": [
        {"format":"hls","quality":"1080","width":1920,"height":1080,"videoUrl":"https://cdn.example/1080.m3u8?token=a"},
        {"format":"hls","quality":"1080","width":1920,"height":1080,"videoUrl":"https://backup.example/1080.m3u8?token=a"},
        {"format":"hls","quality":"240","width":426,"height":240,"videoUrl":"https://cdn.example/240.m3u8?token=b"},
        {"format":"hls","quality":"720","width":1280,"height":720,"videoUrl":"https://cdn.example/720.m3u8?token=c"},
        {"format":"mp4","quality":[],"videoUrl":"https://example.test/get_media?s=fixture"}
      ]
    };
  </script>
</body>
</html>
''';

const _homepageFixture = r'''
<!doctype html>
<html><body><ul>
  <li data-video-vkey="curated-fixture">
    <a class="imageLink" href="/view_video.php?viewkey=curated-fixture">
      <img class="videoThumb" src="https://cdn.example/thumb.jpg" alt="Curated fixture">
    </a>
    <div class="duration">08:42</div>
    <a class="uploaderLink" href="/model/fixture">Fixture channel</a>
    <div class="videoViews">1.2M views</div>
    <a class="thumbnailTitle" href="/view_video.php?viewkey=curated-fixture">Curated fixture</a>
  </li>
</ul></body></html>
''';

const _watchedOverlayHomepageFixture = r'''
<!doctype html>
<html><body><ul>
  <li data-video-vkey="watched-overlay-fixture">
    <a class="imageLink" href="/view_video.php?viewkey=watched-overlay-fixture">
      <img class="videoThumb"
           src="https://cdn.example/displayed-thumbnail.jpg"
           data-path="https://fallback.example/unreliable-thumbnail.jpg"
           alt="Actual video title">
      <div class="watchedVideoText hidden">Просмотрено</div>
    </a>
    <div class="duration"><span class="time">04:04</span></div>
    <div class="underThumb"><div class="title">
      <a href="/view_video.php?viewkey=watched-overlay-fixture">
        Actual video title
      </a>
    </div></div>
  </li>
</ul></body></html>
''';

const _minimalVideoCardFixture = r'''
<!doctype html>
<html><body><ul>
  <li data-video-vkey="minimal-card" data-duration="00:11">
    <a href="/view_video.php?viewkey=minimal-card" title="Fallback link title">
      <img data-src="https://cdn.example/minimal.jpg">
    </a>
  </li>
</ul></body></html>
''';

const _topRatedFixture = r'''
<!doctype html>
<html><body>
  <ul class="videoList clearfix browseVideo-tabSplit">
    <li data-video-vkey="best-low">
      <a class="imageLink" href="/view_video.php?viewkey=best-low">
        <img class="videoThumb" src="https://cdn.example/low.jpg" alt="Lower rated">
      </a>
      <div class="duration">04:12</div>
      <div class="views">12K views</div>
      <div class="underThumb"><div class="title">
        <a href="/view_video.php?viewkey=best-low">Lower rated</a>
      </div></div>
    </li>
    <li data-video-vkey="best-high">
      <a class="imageLink" href="/view_video.php?viewkey=best-high">
        <img class="videoThumb" src="https://cdn.example/high.jpg" alt="Higher rated">
      </a>
      <div class="duration">05:30</div>
      <div class="views">8K views</div>
      <div class="underThumb"><div class="title">
        <a href="/view_video.php?viewkey=best-high">Higher rated</a>
      </div></div>
    </li>
  </ul>
</body></html>
''';

const _searchResultsFixture = r'''
<!doctype html>
<html><body>
  <ul class="latestThumbDesign videoList" id="videoListSearchResults">
    <li data-video-vkey="search-result">
      <a class="imageLink" href="/view_video.php?viewkey=search-result">
        <img class="videoThumb" src="https://cdn.example/search.jpg" alt="Search result">
      </a>
      <div class="duration">07:15</div>
      <div class="videoViews">9K views</div>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=search-result">Search result</a>
    </li>
  </ul>
</body></html>
''';

const _creatorFixture = r'''
<!doctype html>
<html><head>
  <link rel="canonical" href="https://rt.pornhub.com/model/fixture">
  <meta name="description" content="Creator fixture biography.">
</head><body>
  <div class="coverImage"><img src="https://cdn.example/cover.jpg"></div>
  <img class="profileAvatar" src="https://cdn.example/avatar.jpg">
  <h1 class="username">Fixture Creator</h1>
  <div class="aboutMeSection">Creator fixture biography.</div>
  <nav>
    <a href="/model/fixture/videos">Videos 42</a>
    <a href="/model/fixture/photos">Photos 7</a>
    <a href="/model/fixture/shorties">Shorties 3</a>
  </nav>
</body></html>
''';

const _minimalCreatorFixture = r'''
<!doctype html>
<html><head>
  <link rel="canonical" href="https://rt.pornhub.com/users/seed-creator">
  <meta name="description" content="Seed &amp; fallback biography">
</head><body></body></html>
''';

const _shortsFixture = r'''
<!doctype html>
<html><body>
  <div class="shortie" data-video-vkey="short-fixture">
    <a class="imageLink" href="/view_video.php?viewkey=short-fixture">
      <img data-src="https://cdn.example/short.jpg" alt="Short fixture">
    </a>
    <span class="duration">00:35</span>
    <span class="views">8K views</span>
    <a class="uploaderLink" href="/model/short-creator">Short creator</a>
    <a class="thumbnailTitle" href="/view_video.php?viewkey=short-fixture">Short fixture</a>
  </div>
</body></html>
''';

const _embeddedShortsFixture = r'''
<!doctype html>
<html><body>
  <script type="application/json" id="initial-state">
    {
      "props": {
        "videos": [{
          "videoId": "embedded-short",
          "title": "Embedded short",
          "thumbnailUrl": "https://cdn.example/embedded.jpg",
          "duration": 45,
          "views": 3000,
          "author": {
            "name": "Embedded creator",
            "url": "/model/embedded"
          }
        }]
      }
    }
  </script>
</body></html>
''';

const _javascriptShortsFixture = r'''
<!doctype html>
<html><body>
  <script>
    window.shortiesData = {
      items: [{
        video_id: 'javascript-short',
        title: 'JavaScript short',
        imageUrl: 'https://cdn.example/javascript.jpg',
        linkUrl: '/view_video.php?viewkey=javascript-short',
        duration: 31,
        viewCount: 4000,
        callback: function () { return true; }
      }]
    };
  </script>
</body></html>
''';

const _jsonParseShortsFixture = r'''
<!doctype html>
<html><body>
  <script>
    window.shortiesState = JSON.parse("{\"videos\":[{\"video_id\":\"json-parse-short\",\"title\":\"JSON.parse short\",\"thumbnailUrl\":\"https://cdn.example/json-parse.jpg\",\"duration\":29}]}" );
  </script>
</body></html>
''';

const _photoAlbumsFixture = r'''
<!doctype html>
<html><body><ul>
  <li class="photoAlbumListBlock">
    <a href="/album/1234" title="Fixture album">
      <img data-src="https://cdn.example/album.jpg" alt="Fixture album">
    </a>
    <span class="photoCount">12 photos</span>
  </li>
</ul></body></html>
''';

const _albumFixture = r'''
<!doctype html>
<html><body><ul>
  <li class="photoItem">
    <a href="/photo/9876" title="Fixture photo">
      <img data-src="https://cdn.example/photo-thumb.jpg" alt="Fixture photo">
    </a>
  </li>
</ul></body></html>
''';

const _dataPhotoAlbumFixture = r'''
<!doctype html>
<html><body>
  <div class="photoTile" data-photo-id="data-photo">
    <img data-original="https://cdn.example/data-photo.jpg" alt="Data photo">
  </div>
</body></html>
''';

const _mixedAlbumFixture = r'''
<!doctype html>
<html><body>
  <nav>
    <a href="/model/fixture/photos">
      <img src="/images/loading.gif" alt="Photos navigation">
    </a>
  </nav>
  <a class="js_lazy_bkg albumPictures"
     href="/photo/background-photo"
     data-bkg="https://cdn.example/background.jpg"></a>
  <div class="photoTile" data-photo-id="first-photo">
    <img src="/images/loading.gif"
         data-srcset="https://cdn.example/first-small.jpg 1x, https://cdn.example/first.jpg 2x">
  </div>
  <a class="photoTile" data-photoid="second-photo" href="javascript:void(0)">
    <img data-lazy-src="https://cdn.example/second.jpg">
  </a>
</body></html>
''';

const _zeroDimensionFixture = r'''
<script>
  var flashvars_55 = {
    "mediaDefinitions": [
      {
        "format": "hls",
        "quality": "1080",
        "width": 0,
        "height": 0,
        "videoUrl": "https://cdn.example/video/master.m3u8"
      },
      {
        "format": "hls",
        "quality": "",
        "width": 0,
        "height": 0,
        "videoUrl": "https://cdn.example/video/720P_4000K/file.mp4/master.m3u8"
      }
    ]
  };
</script>
''';

const _jsonLdOnlyVideoFixture = r'''
<!doctype html>
<html><body>
  <script type="application/ld+json">
    {
      "@context": "https://schema.org",
      "@graph": [
        {"@type": "BreadcrumbList", "name": "Navigation"},
        {
          "@type": "VideoObject",
          "contentUrl": "https://cdn.example/json-ld-video.mp4",
          "thumbnailUrl": ["https://cdn.example/json-ld-poster.jpg"],
          "description": "JSON-LD fallback description",
          "author": {
            "@type": "Person",
            "name": "JSON-LD creator",
            "url": "/model/json-ld-creator",
            "image": "https://cdn.example/json-ld-avatar.jpg"
          }
        }
      ]
    }
  </script>
</body></html>
''';
