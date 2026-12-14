import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/parsers/creator_page_parser.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';

void main() {
  group('CreatorPageParser', () {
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
      expect(
        profile.shortsUrl,
        'https://rt.pornhub.com/model/fixture/shorties',
      );
      expect(profile.videoCount, 42);
      expect(profile.photoCount, 7);
      expect(profile.shortsCount, 3);
    });

    test('pagination links are not read as a section count', () {
      final client = PornhubClient();
      addTearDown(client.close);
      const source = '''
<html><head><link rel="canonical" href="https://rt.pornhub.com/channels/fixture"></head>
<body><h1>Fixture</h1>
  <a href="/channels/fixture/videos?o=ra">Высшая оценка</a>
  <a href="/channels/fixture/videos?page=2">2</a>
  <a href="/channels/fixture/videos?page=10">10</a>
</body></html>
''';
      final profile = client.parseCreatorProfile(
        const CreatorSummary(
          name: 'Fixture',
          pageUrl: 'https://rt.pornhub.com/channels/fixture',
          kind: 'channel',
        ),
        source,
      );

      expect(profile.videoCount, 0);
    });

    test('reads the current creator header avatar and cover', () {
      final client = PornhubClient();
      addTearDown(client.close);
      const source = '''
<html><head><link rel="canonical" href="https://rt.pornhub.com/model/fixture"></head>
<body><div id="communityProfileWrapper" class="profileHeader">
  <div class="imageWrapper"><img src="https://cdn.example/cover.jpg">
    <div class="avatarWrapper"><img id="getAvatar" src="https://cdn.example/avatar.jpg"></div>
    <h1>Fixture</h1>
  </div>
</div></body></html>
''';
      final profile = client.parseCreatorProfile(
        const CreatorSummary(
          name: 'Fixture',
          pageUrl: 'https://rt.pornhub.com/model/fixture',
          avatarUrl: '',
          kind: 'model',
        ),
        source,
      );

      expect(profile.avatarUrl, 'https://cdn.example/avatar.jpg');
      expect(profile.coverUrl, 'https://cdn.example/cover.jpg');
    });

    test(
      'creator profile falls back to its canonical page without sections',
      () {
        final client = PornhubClient();
        addTearDown(client.close);
        const creator = CreatorSummary(
          name: 'Seed creator',
          pageUrl: 'https://rt.pornhub.com/users/seed-creator',
          avatarUrl: 'https://cdn.example/seed-avatar.jpg',
        );

        final profile = client.parseCreatorProfile(
          creator,
          _minimalCreatorFixture,
        );

        expect(profile.creator.name, creator.name);
        expect(profile.creator.kind, 'user');
        // The meta description is site boilerplate, not the creator's bio.
        expect(profile.description, isEmpty);
        expect(profile.avatarUrl, creator.avatarUrl);
        expect(profile.videosUrl, creator.pageUrl);
        expect(profile.photosUrl, isNull);
        expect(profile.shortsUrl, isNull);
      },
    );

    test('loads paginated creator videos from the discovered route', () async {
      final requests = <http.Request>[];
      final client = PornhubClient(
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/model/fixture/videos') {
            return http.Response(_creatorVideoFixture, 200);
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
      expect(requests, hasLength(1), reason: 'no per-card metadata lookups');
      expect(videos.single.creator?.name, 'Fixture channel');
    });

    test(
      'channels reject sorted videosUrl, parse aboutContent bio, detect verified, and support order sorting',
      () async {
        final requests = <Uri>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request.url);
            return http.Response(_creatorVideoFixture, 200);
          }),
        );
        addTearDown(client.close);
        const channelHtml = r'''
<html><head><link rel="canonical" href="https://rt.pornhub.com/channels/twistys"></head>
<body>
  <h1>Twistys</h1>
  <i class="verified-icon userBadges"></i>
  <div class="content aboutContent"><p class="description">О: Watch exclusive videos!</p></div>
  <a href="/channels/twistys/videos?o=ra">Лучший рейтинг</a>
  <a href="/channels/twistys">Самые последние</a>
  <a href="/channels/twistys/videos?o=vi">Самые просматриваемые</a>
  <a href="/channels/twistys/videos?page=2">2</a>
</body></html>
''';
        final profile = client.parseCreatorProfile(
          const CreatorSummary(
            name: 'Twistys',
            pageUrl: 'https://rt.pornhub.com/channels/twistys',
            kind: 'channel',
          ),
          channelHtml,
        );

        expect(profile.videosUrl, 'https://rt.pornhub.com/channels/twistys');
        expect(profile.description, 'Watch exclusive videos!');
        expect(profile.creator.verified, isTrue);

        await client.fetchCreatorVideos(
          profile,
          page: 2,
          order: CatalogOrder.newest,
        );
        await client.fetchCreatorVideos(
          profile,
          order: CatalogOrder.mostViewed,
        );
        await client.fetchCreatorVideos(profile, order: CatalogOrder.topRated);

        expect(requests[0].path, '/channels/twistys/videos');
        expect(requests[0].queryParameters, {'page': '2'});
        expect(requests[1].path, '/channels/twistys/videos');
        expect(requests[1].queryParameters, {'o': 'vi'});
        expect(requests[2].path, '/channels/twistys/videos');
        expect(requests[2].queryParameters, {'o': 'ra'});
      },
    );

    test(
      'users target /videos/public uploads and ignore card verified icons',
      () {
        final client = PornhubClient();
        addTearDown(client.close);
        const userHtml = r'''
<html><head><link rel="canonical" href="https://rt.pornhub.com/users/sabbirryu"></head>
<body>
  <nav><a href="/users/sabbirryu/videos">Видео</a></nav>
  <ul class="videoList clearfix">
    <li data-video-vkey="fav-1">
      <i class="verified-icon userBadges"></i>
      <a class="uploaderLink" href="/channels/cum4k">Cum4K</a>
    </li>
  </ul>
</body></html>
''';
        final profile = client.parseCreatorProfile(
          const CreatorSummary(
            name: 'sabbirryu',
            pageUrl: 'https://rt.pornhub.com/users/sabbirryu',
            kind: 'user',
          ),
          userHtml,
        );

        expect(
          profile.videosUrl,
          'https://rt.pornhub.com/users/sabbirryu/videos/public',
        );
        expect(profile.creator.verified, isFalse);
      },
    );

    test(
      'models and pornstars extract embedded shorties and scope videos to primary paginated list',
      () async {
        final requests = <Uri>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request.url);
            return http.Response(_creatorVideoFixture, 200);
          }),
        );
        addTearDown(client.close);
        const pornstarHtml = r'''
<html><head><link rel="canonical" href="https://rt.pornhub.com/pornstar/bonnie-blue"></head>
<body>
  <div class="profileHeader">
    <h1>Bonnie Blue</h1>
    <i class="verified-icon userBadges"></i>
  </div>
  <a href="/pornstar/bonnie-blue/videos">ВИДЕО</a>
  <ul class="modelShorties__recent__videos videoList landing">
    <li data-video-vkey="short-pin-1">
      <a class="imageLink" href="/view_video.php?viewkey=short-pin-1"><img src="https://cdn.example/sp1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=short-pin-1">Pinned Shortie</a>
      <div class="duration">0:35</div>
    </li>
  </ul>
  <ul id="uploadedVideosSection">
    <li data-video-vkey="pinned-upload-1">
      <a class="imageLink" href="/view_video.php?viewkey=pinned-upload-1"><img src="https://cdn.example/up1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=pinned-upload-1">Pinned Upload</a>
    </li>
  </ul>
  <ul id="mostRecentVideosSection">
    <li data-video-vkey="recent-main-1">
      <a class="imageLink" href="/view_video.php?viewkey=recent-main-1"><img src="https://cdn.example/m1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=recent-main-1">Main Video</a>
    </li>
  </ul>
</body></html>
''';
        final profile = client.parseCreatorProfile(
          const CreatorSummary(
            name: 'Bonnie Blue',
            pageUrl: 'https://rt.pornhub.com/pornstar/bonnie-blue',
            kind: 'pornstar',
          ),
          pornstarHtml,
        );

        expect(profile.creator.verified, isTrue);
        expect(profile.embeddedShorts.map((v) => v.id), ['short-pin-1']);
        expect(profile.shortsUrl, isNotNull);
        expect(profile.shortsCount, 1);
        expect(await client.fetchCreatorShorts(profile), hasLength(1));
        expect(CreatorPageParser.parseVideos(pornstarHtml).map((v) => v.id), [
          'recent-main-1',
        ]);

        await client.fetchCreatorVideos(
          profile,
          order: CatalogOrder.mostViewed,
        );
        await client.fetchCreatorVideos(profile, order: CatalogOrder.topRated);
        expect(requests[0].queryParameters, {'o': 'mv'});
        expect(requests[1].queryParameters, {'o': 'tr'});
      },
    );
  });

  group('PhotoPageParser', () {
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

    test('ignores the site header photo menu on a creator without photos', () {
      final client = PornhubClient();
      addTearDown(client.close);
      const source = '''
<html><body>
  <header id="header"><div class="headerSubMenu"><ul class="dropdownPhotosList">
    <li><a href="/album/999" title="Someone else">
      <img src="https://cdn.example/other.jpg"></a></li>
  </ul></div></header>
  <div class="noResults">Нет фото</div>
</body></html>
''';

      expect(
        client.parsePhotoAlbums(
          source,
          fallbackPageUrl: 'https://rt.pornhub.com/model/x/photos',
        ),
        isEmpty,
      );
      expect(client.parseAlbumPhotos(source), isEmpty);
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

    test('does not misread year in album title as photo count', () {
      final client = PornhubClient();
      addTearDown(client.close);
      final albums = client.parsePhotoAlbums('''
        <li class="album">
          <a href="/album/55" title="Summer 2026"><img src="https://cdn.example/a.jpg"></a>
          <div class="title">Summer 2026</div>
        </li>
      ''');
      expect(albums.single.title, 'Summer 2026');
      expect(albums.single.photoCount, 0);
    });

    test(
      'parses live desktop .title-album and .album-photo-counter without year/newline corruption',
      () {
        final client = PornhubClient();
        addTearDown(client.close);
        const liveAlbumHtml = r'''
<div class="photoAlbumListBlock js_lazy_bkg" data-bkg="https://cdn.example/esthetic.jpg" title="Esthetic nude 2020">
  <a href="/album/49716351">
    <div class="album-info-wrapper">
      <div class="title-album">Esthetic nude 2020</div>
      <div class="info-album">
        <div class="album-photo-counter">113 Фотографии</div>
        <div class="album-photo-percentage">99%</div>
      </div>
    </div>
  </a>
</div>
<div class="photoAlbumListBlock">
  <a href="/album/777" title="Fallback 2024"><img src="https://cdn.example/f.jpg"></a>
  <div>Fallback 2024
    42 Фотографии
  </div>
</div>
''';
        final albums = client.parsePhotoAlbums(liveAlbumHtml);
        expect(albums, hasLength(2));
        expect(albums[0].title, 'Esthetic nude 2020');
        expect(albums[0].photoCount, 113);
        expect(albums[1].title, 'Fallback 2024');
        expect(albums[1].photoCount, 42);
      },
    );
  });
}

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

const _creatorVideoFixture = r'''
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
