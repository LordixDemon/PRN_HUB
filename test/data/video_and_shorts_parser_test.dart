import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/parsers/catalog_page_parser.dart';
import 'package:prn_hub/src/data/parsers/video_page_parser.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player_utils.dart';

import '../support/fake_client.dart';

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

  group('VideoCardParser', () {
    for (final attribute in ['data-webm', 'data-mediabook']) {
      test('normalizes card $attribute preview URLs', () {
        final client = PornhubClient();
        addTearDown(client.close);
        final source = _homepageFixture.replaceFirst(
          'class="imageLink"',
          'class="imageLink" $attribute="//cdn.example/preview.webm"',
        );
        expect(
          client.parseHomepage(source).single.previewUrl,
          'https://cdn.example/preview.webm',
        );
        expect(
          client.parseHomepage(_homepageFixture).single.previewUrl,
          isNull,
        );
      });
    }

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

    test(
      'rejects {index} flipbook data-path templates and uses real thumbnail',
      () {
        const html = r'''
<ul id="videoCategory">
  <li data-video-vkey="flip1">
    <a class="linkVideoThumb" href="/view_video.php?viewkey=flip1">
      <img class="js-videoThumb"
        src="https://pix-cdn77.phncdn.com/videos/thumb1.jpg"
        data-mediumthumb="https://pix-fl.phncdn.com/videos/thumb_hd.jpg"
        data-path="/c6531/videos/69527225/vts:630{index}.jpg"
        alt="Flipbook Test Video">
    </a>
    <div class="duration">10:00</div>
  </li>
</ul>
''';
        final parsed = CatalogPageParser.parse(
          html,
          selector: CatalogPageParser.browseVideoSelector,
          search: false,
        );
        expect(parsed.videos, hasLength(1));
        expect(
          parsed.videos.first.thumbnailUrl,
          'https://pix-fl.phncdn.com/videos/thumb_hd.jpg',
        );
      },
    );

    test('keeps only the clock time from a duration with badges', () {
      final client = PornhubClient();
      addTearDown(client.close);
      String duration(String markup) => client
          .parseHomepage(
            _homepageFixture.replaceFirst(
              '<div class="duration">08:42</div>',
              markup,
            ),
          )
          .single
          .duration;

      expect(
        duration('<div class="duration"><span>VR</span>\n   12:36 </div>'),
        '12:36',
      );
      expect(duration('<div class="duration">HD 1:02:03</div>'), '1:02:03');
      expect(
        duration(
          '<div class="duration"><span>RU</span>'
          '<span class="bgEffect time">33:16</span></div>',
        ),
        '33:16',
      );
      expect(duration('<div class="duration">105:28</div>'), '105:28');
      expect(duration('<div data-duration="95"></div>'), '1:35');
      expect(duration('<div class="duration">VR</div>'), '');
    });

    test('marks verified creators and keeps the mark in storage', () {
      final client = PornhubClient();
      addTearDown(client.close);
      final verified = client
          .parseHomepage(
            _homepageFixture.replaceFirst(
              '</a>\n    <div class="videoViews">',
              '</a><span class="badgeIcon ph-icon-badge-verified"></span>\n'
                  '    <div class="videoViews">',
            ),
          )
          .single
          .creator!;
      final plain = client.parseHomepage(_homepageFixture).single.creator!;

      expect(verified.verified, isTrue);
      expect(plain.verified, isFalse);
      expect(
        CreatorSummary.fromStoredJson(verified.toStoredJson()).verified,
        isTrue,
      );
      expect(plain.toStoredJson(), isNot(contains('verified')));
    });

    test('reads view counts that use thousands separators', () {
      final client = PornhubClient();
      addTearDown(client.close);
      int views(String text) => client
          .parseHomepage(_homepageFixture.replaceFirst('1.2M views', text))
          .single
          .views;

      expect(views('1,234,567 views'), 1234567);
      expect(views('12\u00A0345 просмотров'), 12345);
      expect(views('1.2M views'), 1200000);
      expect(views('2,5 тыс.'), 2500);
    });

    test(
      'parses live .verified-icon badges, inline .rating percentages, and VR badges',
      () {
        final client = PornhubClient();
        addTearDown(client.close);
        const html = r'''
<ul class="videoList clearfix">
  <li data-video-vkey="vr-rated-card">
    <a class="imageLink" href="/view_video.php?viewkey=vr-rated-card">
      <img class="videoThumb" src="https://cdn.example/vr.jpg">
    </a>
    <div class="duration"><span class="vr-thumbnail">VR</span> 15:02</div>
    <div class="rating neutral"><i class="ph-icon-thumb-up"></i>85%</div>
    <a class="uploaderLink" href="/model/vr-creator">VR Creator</a>
    <i class="bg-sprite-icons-profile verified-icon userBadges"></i>
    <a class="thumbnailTitle" href="/view_video.php?viewkey=vr-rated-card">VR Card</a>
  </li>
</ul>
''';
        final card = client.parseHomepage(html).single;
        expect(card.rating, 85.0);
        expect(card.isVr, isTrue);
        expect(card.duration, '15:02');
        expect(card.creator?.verified, isTrue);
        expect(VideoSummary.fromStoredJson(card.toStoredJson()).isVr, isTrue);
      },
    );

    test('parseHomepage excludes desktop header dropdown menu cards', () {
      final client = PornhubClient();
      addTearDown(client.close);
      const html = r'''
<html><body>
  <header>
    <ul id="hottestMenuSection">
      <li data-video-vkey="header-leak">
        <a class="imageLink" href="/view_video.php?viewkey=header-leak"><img src="https://cdn.example/h.jpg"></a>
        <a class="thumbnailTitle" href="/view_video.php?viewkey=header-leak">Header Leak</a>
      </li>
    </ul>
  </header>
  <ul class="videoList clearfix">
    <li data-video-vkey="real-home">
      <a class="imageLink" href="/view_video.php?viewkey=real-home"><img src="https://cdn.example/r.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=real-home">Real Home</a>
    </li>
  </ul>
</body></html>
''';
      final videos = client.parseHomepage(html);
      expect(videos.map((v) => v.id), ['real-home']);
    });
  });

  group('CatalogPageParser', () {
    test(
      'parses ul#videoCategory, skips .scrollable carousel, and extracts incategories companion tags',
      () {
        const html = r'''
<html><body>
  <a href="/video/incategories/lesbian/big-tits">Большая грудь</a>
  <a href="/video/incategories/amateur/lesbian">Любительское</a>
  <ul id="videoCategory" class="nf-videos videos">
    <li data-video-vkey="desk1">
      <a class="imageLink" href="/view_video.php?viewkey=desk1"><img class="videoThumb" src="https://cdn.example/d1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=desk1">Desktop Layout Card</a>
      <div class="duration">12:30</div>
    </li>
  </ul>
  <ul class="videoList clearfix scrollable">
    <li data-video-vkey="promo1">
      <a class="imageLink" href="/view_video.php?viewkey=promo1"><img class="videoThumb" src="https://cdn.example/p1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=promo1">Promo Strip Item</a>
      <div class="duration">01:00</div>
    </li>
  </ul>
</body></html>
''';
        final parsed = CatalogPageParser.parse(
          html,
          selector: CatalogPageParser.browseVideoSelector,
          search: false,
          currentCategory: 'lesbian',
        );
        expect(parsed.videos.map((v) => v.id), ['desk1']);
        expect(parsed.relatedTags, ['big tits', 'amateur']);
      },
    );

    test(
      'extracts #relatedSearchTermsSlider search pills while skipping sort tabs',
      () {
        const html = r'''
<html><body>
  <div id="relatedSearchTermsSlider">
    <a class="relatedSearchTermsItem" href="/video/search?search=solo&amp;o=mr">Самые последние</a>
    <a class="relatedSearchTermsItem gtm-event-related-searches" data-ga="solo girl" data-label="search_pill" href="/video/search?search=solo+girl">solo girl</a>
    <a class="relatedSearchTermsItem gtm-event-related-searches" data-ga="amateur solo" data-label="search_pill" href="/video/search?search=amateur+solo">amateur solo</a>
  </div>
  <ul id="videoListSearchResults">
    <li data-video-vkey="s1">
      <a class="imageLink" href="/view_video.php?viewkey=s1"><img class="videoThumb" src="https://cdn.example/s1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=s1">Search 1</a>
      <div class="duration">12:00</div>
    </li>
  </ul>
</body></html>
''';
        final parsed = CatalogPageParser.parse(
          html,
          selector: CatalogPageParser.searchVideoSelector,
          search: true,
        );
        expect(parsed.videos.map((v) => v.id), ['s1']);
        expect(parsed.relatedTags, ['solo girl', 'amateur solo']);
      },
    );

    test(
      'relatedTags skips nav/sort incategories links and normalizes -1 disambiguator suffixes',
      () {
        const html = r'''
<html><body>
  <nav><a href="/video/incategories/180-1/nav-leak">Nav Leak</a></nav>
  <a href="/video/incategories/180-1/lesbian?o=mv">Sort Link</a>
  <a href="/video/incategories/180-1/60fps-1">60fps</a>
  <a href="/video/incategories/180-1/360-1">360</a>
  <ul id="singleFeedSection">
    <li data-video-vkey="sf1">
      <a class="imageLink" href="/view_video.php?viewkey=sf1"><img src="https://cdn.example/sf1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=sf1">Single Feed</a>
    </li>
  </ul>
</body></html>
''';
        final parsed = CatalogPageParser.parse(
          html,
          selector: CatalogPageParser.searchVideoSelector,
          search: true,
          currentCategory: '180-1',
        );
        expect(parsed.videos.map((v) => v.id), ['sf1']);
        expect(parsed.relatedTags, ['60fps', 'vr 360']);
      },
    );
  });

  group('VideoPageParser', () {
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
      expect(details.streams.map((stream) => stream.quality), [
        '720p',
        '1080p',
      ]);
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

    test(
      'resolves remote:true get_media MP4 streams when inline HLS is empty',
      () async {
        const seed = VideoSummary(
          id: '6aed2d807798b',
          title: 'Remote only video',
          pageUrl:
              'https://rt.pornhub.com/view_video.php?viewkey=6aed2d807798b',
          thumbnailUrl: 'https://cdn.example/poster.jpg',
          duration: '10:00',
          views: 1000,
          rating: 0,
          ratingCount: 0,
          publishDate: '',
          tags: [],
          categories: [],
          performers: [],
        );
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/view_video.php') {
              return http.Response(_remoteOnlyVideoHtml, 200);
            }
            if (request.url.path == '/video/get_media') {
              return http.Response(_getMediaResponse, 200);
            }
            return http.Response('not found', 404);
          }),
        );
        addTearDown(client.close);

        final details = await client.fetchVideoDetails(seed);

        expect(requests.map((r) => r.url.path), [
          '/view_video.php',
          '/video/get_media',
        ]);
        expect(
          requests.last.headers['Referer'],
          'https://rt.pornhub.com/view_video.php?viewkey=6aed2d807798b',
        );
        expect(details.streams.map((s) => s.quality), [
          '240p',
          '720p',
          '1080p',
        ]);
        expect(details.streams.every((s) => s.format == 'mp4'), isTrue);
        expect(details.streams.last.url, startsWith('https://em.phncdn.com/'));
      },
    );

    test(
      'portrait videos and Shorts label 240p..1080p while keeping 9:16 aspectRatio',
      () {
        final client = PornhubClient();
        addTearDown(client.close);

        final details = client.parseVideoPage(summary, _portraitVideoHtml);
        expect(details.streams.map((s) => s.quality), [
          '480p',
          '720p',
          '1080p',
        ]);
        expect(details.streams.last.width, 1080);
        expect(details.streams.last.height, 1920);
        expect(details.streams.last.effectiveQuality, 1080);
        expect(details.streams.last.aspectRatio, closeTo(9 / 16, 0.01));
        expect(selectDefaultVideoStream(details.streams).quality, '1080p');

        final shortDetails = client.parseShortDetails(
          summary.copyWith(id: 'portrait-short'),
          _portraitShortHtml,
        );
        expect(shortDetails.streams.map((s) => s.quality), ['480p', '1080p']);
        expect(shortDetails.streams.last.aspectRatio, closeTo(9 / 16, 0.01));
      },
    );

    test('takes the creator from page data, never from a comment', () {
      final client = PornhubClient();
      addTearDown(client.close);
      const source = r'''
<html><head><script type="application/ld+json">
{"@context":"https://schema.org","@type":"VideoObject","name":"Fixture",
 "contentUrl":"https://cdn.example/master.m3u8",
 "author":{"@type":"Person","name":"Real Creator","url":"https://rt.pornhub.com/model/real-creator"}}
</script></head><body>
  <div class="imageContainer"><a href="/model/real-creator">
    <img class="userAva" src="https://cdn.example/avatar.jpg"></a></div>
  <div class="commentWrap"><div class="boxUserSlim">
    <span class="usernameBadgesWrapper">
      <a href="/users/commenter" class="usernameLink">commenter</a>
    </span>
  </div></div>
</body></html>
''';

      final creator = client
          .parseVideoPage(summary.copyWith(creator: null), source)
          .creator!;

      expect(creator.name, 'Real Creator');
      expect(creator.pageUrl, 'https://rt.pornhub.com/model/real-creator');
      expect(creator.avatarUrl, 'https://cdn.example/avatar.jpg');
      expect(creator.kind, 'model');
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

    test(
      'parses real ul#relatedVideos, HTML tags, categories, and performers',
      () {
        final client = PornhubClient();
        addTearDown(client.close);
        final details = client.parseVideoPage(
          createTestVideo(0),
          _videoWithRelatedAndMetaHtml,
        );
        expect(details.relatedVideos.map((v) => v.id), ['rel-1']);
        expect(details.tags, ['solo play', 'redhead']);
        expect(details.categories, ['teen']);
        expect(details.performers, ['Jane Star']);
        expect(details.summary.title, 'Decoded & HTML Title');
      },
    );

    test('skips data-translated duplicate tags and maps /hd to hd-porn', () {
      const html = r'''
<html><body>
  <script>
    var flashvars_9 = {
      "image_url": "https://cdn.example/p.jpg",
      "mediaDefinitions": [
        {"format":"hls","quality":"720","width":1280,"height":720,"videoUrl":"https://em-h.phncdn.com/720.m3u8"}
      ]
    };
  </script>
  <div class="videoCtaPill">
    <a href="/hd" data-label="category"><span>HD Порно</span></a>
    <a href="/categories/teen" data-label="category"><span>18-25 Лет</span></a>
    <a class="isTag" href="/video/search?search=%D0%B0%D0%BD%D0%B0%D0%BB" data-translated="translated-tags"><span>анал</span></a>
    <a class="isTag" href="/video/search?search=anal"><span>anal</span></a>
    <a class="isTag" href="/video/search?search=bbc"><span>bbc</span></a>
  </div>
</body></html>
''';
      final details = VideoPageParser.parse(createTestVideo(1), html);
      expect(details.tags, ['anal', 'bbc']);
      expect(details.categories, ['hd-porn', 'teen']);
    });

    test(
      'parses JSON-LD stats/duration/date, filters SEO boilerplate, keeps performer URLs, resolves cold category IDs, and reads desktop relatedVideosListing',
      () {
        const html = r'''
<html>
<head>
  <script type="application/ld+json">
  {
    "@context": "https://schema.org",
    "@type": "VideoObject",
    "name": "Live Schema Video",
    "description": "Смотрите Live Schema Video на Pornhub.com, лучшем сайте с хардкорным порно.",
    "duration": "PT14M37S",
    "uploadDate": "2026-08-26T15:34:55+00:00",
    "interactionStatistic": [
      {"@type": "InteractionCounter", "interactionType": "https://schema.org/WatchAction", "userInteractionCount": 3260823},
      {"@type": "InteractionCounter", "interactionType": "https://schema.org/LikeAction", "userInteractionCount": 900}
    ],
    "author": {"@type": "Person", "name": "Verified Star", "url": "/pornstar/verified-star"}
  }
  </script>
</head>
<body>
  <div id="videoUploaderBlock">
    <a class="uploaderLink" href="/pornstar/verified-star">Verified Star</a>
    <i class="verified-icon userBadges"></i>
  </div>
  <span class="votesDown">100</span>
  <div class="videoCtaPill">
    <a href="/video?c=9" data-label="category">Блондинки</a>
    <a href="/gay/video?c=48" data-label="category">Азиаты Гей</a>
    <a href="/pornstar/bonnie-blue" data-label="pornstar">Bonnie Blue</a>
    <a href="/model/sweetie-fox" data-label="pornstar">Sweetie Fox</a>
  </div>
  <ul id="relatedVideosListing">
    <li data-video-vkey="desk-rel-1">
      <a class="imageLink" href="/view_video.php?viewkey=desk-rel-1"><img class="videoThumb" src="https://cdn.example/dr1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=desk-rel-1">Desktop Related</a>
      <div class="duration">06:10</div>
    </li>
  </ul>
  <script>
    var flashvars_77 = {
      "image_url": "https://cdn.example/vr-poster.jpg",
      "isVR": 3,
      "mediaDefinitions": [
        {"format":"hls","quality":"1440","width":2880,"height":1440,"videoUrl":"https://em-h.phncdn.com/1440.m3u8"}
      ]
    };
  </script>
</body>
</html>
''';
        const bareSummary = VideoSummary(
          id: 'schema-v1',
          title: 'Initial',
          pageUrl: 'https://rt.pornhub.com/view_video.php?viewkey=schema-v1',
          thumbnailUrl: '',
          duration: '',
          views: 0,
          rating: 0,
          ratingCount: 0,
          publishDate: '',
          tags: [],
          categories: [],
          performers: [],
        );
        final details = VideoPageParser.parse(bareSummary, html);

        expect(details.description, isEmpty);
        expect(details.summary.views, 3260823);
        expect(details.summary.duration, '14:37');
        expect(details.summary.publishDate, '2026-08-26T15:34:55+00:00');
        expect(details.summary.rating, closeTo(90.0, 0.1));
        expect(details.summary.ratingCount, 1000);
        expect(details.summary.isVr, isTrue);
        expect(details.creator?.verified, isTrue);
        expect(details.categories, ['blonde', 'asian-gay']);
        expect(details.performers, ['Bonnie Blue', 'Sweetie Fox']);
        expect(details.performerProfiles.map((p) => p.pageUrl), [
          'https://rt.pornhub.com/pornstar/bonnie-blue',
          'https://rt.pornhub.com/model/sweetie-fox',
        ]);
        expect(details.relatedVideos.map((v) => v.id), ['desk-rel-1']);
      },
    );
  });

  group('ShortsPageParser', () {
    test(
      'loads Shorts from the original route with pagination without per-card lookups',
      () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            return http.Response(_shortsFixture, 200);
          }),
        );
        addTearDown(client.close);

        final videos = await client.fetchShorts(page: 3);

        expect(requests.single.url.path, '/shorties');
        expect(requests.single.url.queryParameters, containsPair('page', '3'));
        expect(videos.single.id, 'short-fixture');
        expect(videos.single.creator?.name, 'Short creator');
      },
    );

    test('parses Shorts from embedded application state', () {
      final client = PornhubClient();
      addTearDown(client.close);

      final videos = client.parseShortsPage(_embeddedShortsFixture);

      expect(videos.single.id, 'embedded-short');
      expect(videos.single.title, 'Embedded short');
      expect(videos.single.duration, '00:45');
      expect(videos.single.creator?.pageUrl, contains('/model/embedded'));
    });

    test('reads a Shorts creator stored flat on the video object', () {
      final client = PornhubClient();
      addTearDown(client.close);
      final source = _embeddedShortsFixture.replaceFirst(
        RegExp(r'"author": \{[^}]*\}'),
        '"avatar": "https://cdn.example/flat.jpg", '
        '"profileUrl": "/model/flat", "name": "Flat creator", '
        '"entityType": "Mpp", "badges": {"verified": true}',
      );

      final creator = client.parseShortsPage(source).single.creator;

      expect(creator?.name, 'Flat creator');
      expect(creator?.pageUrl, contains('/model/flat'));
      expect(creator?.avatarUrl, 'https://cdn.example/flat.jpg');
      expect(creator?.verified, isTrue);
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

    test('parses Shorts playback streams from shortie page payload', () {
      final client = PornhubClient();
      addTearDown(client.close);
      const short = VideoSummary(
        id: 'shortie-fixture',
        title: 'Shortie fixture',
        pageUrl:
            'https://rt.pornhub.com/view_video.php?viewkey=shortie-fixture',
        thumbnailUrl: 'https://cdn.example/shortie.jpg',
        duration: '00:30',
        views: 100,
        rating: 90,
        ratingCount: 10,
        publishDate: '',
        tags: [],
        categories: [],
        performers: [],
      );

      final details = client.parseShortDetails(short, _shortieDetailsFixture);

      expect(details.streams.map((stream) => stream.height), [480, 720, 1080]);
      expect(details.streams.every((stream) => stream.isHls), isTrue);
      expect(details.streams.last.url, contains('em-h.phncdn.com'));
      expect(details.summary.pageUrl, contains('/shorties/shortie-fixture'));
      expect(details.posterUrl, 'https://cdn.example/shortie-poster.jpg');
      expect(details.hasIntro, isTrue);

      final withoutIntro = client.parseShortDetails(
        short,
        _shortieDetailsFixture.replaceFirst(
          '"intro": true,',
          '"intro": false,',
        ),
      );
      expect(withoutIntro.hasIntro, isFalse);
    });

    test(
      'fetchShortDetails prefers the shortie route over view_video',
      () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/shorties/shortie-fixture') {
              return http.Response(_shortieDetailsFixture, 200);
            }
            return http.Response('missing', 404);
          }),
        );
        addTearDown(client.close);
        const short = VideoSummary(
          id: 'shortie-fixture',
          title: 'Shortie fixture',
          pageUrl:
              'https://rt.pornhub.com/view_video.php?viewkey=shortie-fixture',
          thumbnailUrl: 'https://cdn.example/shortie.jpg',
          duration: '00:30',
          views: 100,
          rating: 90,
          ratingCount: 10,
          publishDate: '',
          tags: [],
          categories: [],
          performers: [],
        );

        final details = await client.fetchShortDetails(short);

        expect(requests.single.url.path, '/shorties/shortie-fixture');
        expect(details.streams, isNotEmpty);
        expect(details.streams.first.url, contains('.m3u8'));
      },
    );

    test(
      'embedded Shorts cache avoids duplicate shortie request and computes like rating',
      () async {
        final paths = <String>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            paths.add(request.url.path);
            if (request.url.path == '/shorties') {
              return http.Response(_portraitShortHtml, 200);
            }
            return http.Response('unexpected', 500);
          }),
        );
        addTearDown(client.close);

        final feed = await client.fetchShorts();
        expect(feed, hasLength(1));
        expect(feed.single.rating, closeTo(90.0, 0.1));
        expect(feed.single.ratingCount, 100);

        final details = await client.fetchShortDetails(feed.single);
        expect(details.streams.map((s) => s.quality), ['480p', '1080p']);
        expect(paths, ['/shorties']);
      },
    );

    test(
      'parses JSON shortie objects inside mixed JS scripts preserving verified, shortieUrl, and tracking duration',
      () {
        final client = PornhubClient();
        addTearDown(client.close);
        const mixedScriptHtml = r'''
<html><body><script>
  var pageBoot = true;
  var JSON_SHORTIES = [{
    "vkey": "live-short-1",
    "videoTitle": "Live Short Title",
    "shortieUrl": "/shorties/live-short-1",
    "imageUrl": "https://cdn.example/short-live.jpg",
    "name": "KLX",
    "profileUrl": "/model/klx",
    "avatar": "https://cdn.example/klx.jpg",
    "badges": {"verified": true},
    "likeNumber": 180,
    "dislikeNumber": 20,
    "trackingTimeWatched": {"video_id": 999, "video_duration": 65},
    "tags": ["solo", "pov"],
    "mediaDefinitions": [
      {"format":"hls","quality":"720","width":406,"height":720,"videoUrl":"https://em-h.phncdn.com/s720.m3u8"}
    ]
  }];
</script></body></html>
''';
        final videos = client.parseShortsPage(mixedScriptHtml);
        expect(videos, hasLength(1));
        final item = videos.single;
        expect(item.id, 'live-short-1');
        expect(item.pageUrl, 'https://rt.pornhub.com/shorties/live-short-1');
        expect(item.duration, '01:05');
        expect(item.creator?.name, 'KLX');
        expect(item.creator?.verified, isTrue);
        expect(item.rating, closeTo(90.0, 0.1));
        expect(item.tags, ['solo', 'pov']);
      },
    );
  });
}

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

const _remoteOnlyVideoHtml = r'''
<html><body><script>
var flashvars_1 = {
  "image_url": "https://cdn.example/poster.jpg",
  "mediaDefinitions": [
    {"format":"mp4","quality":[],"width":1920,"height":1080,"remote":true,"defaultQuality":true,"videoUrl":"/video/get_media?s=abc"}
  ]
};
</script></body></html>
''';

const _getMediaResponse = r'''
[
  {"format":"mp4","quality":"240","videoUrl":"https://em.phncdn.com/240.mp4"},
  {"format":"mp4","quality":"720","videoUrl":"https://em.phncdn.com/720.mp4"},
  {"format":"mp4","quality":"1080","videoUrl":"https://em.phncdn.com/1080.mp4"}
]
''';

const _portraitVideoHtml = r'''
<html><body><script>
var flashvars_2 = {
  "image_url": "https://cdn.example/portrait.jpg",
  "mediaDefinitions": [
    {"format":"hls","quality":"480","width":480,"height":854,"videoUrl":"https://em-h.phncdn.com/480.m3u8"},
    {"format":"hls","quality":"","width":720,"height":1280,"videoUrl":"https://em-h.phncdn.com/master.m3u8"},
    {"format":"hls","quality":"1080","width":1080,"height":1920,"videoUrl":"https://em-h.phncdn.com/1080.m3u8"}
  ]
};
</script></body></html>
''';

const _videoWithRelatedAndMetaHtml = r'''
<html><body>
  <script>
    var flashvars_9 = {
      "video_title": "Decoded &amp; HTML Title",
      "image_url": "https://cdn.example/p.jpg",
      "mediaDefinitions": [
        {"format":"hls","quality":"720","width":1280,"height":720,"videoUrl":"https://cdn.example/720.m3u8"}
      ]
    };
  </script>
  <div class="videoCtaPill">
    <a class="item isTag" data-label="tag" href="/video/search?search=solo+play"><span>solo play</span></a>
    <a class="item isTag" data-label="tag" href="/video/search?search=redhead"><span>redhead</span></a>
    <a data-label="category" href="/categories/teen">18-25 лет</a>
    <a data-label="pornstar" href="/pornstar/jane-star">Jane Star</a>
  </div>
  <ul id="relatedVideos">
    <li data-video-vkey="rel-1">
      <a class="imageLink" href="/view_video.php?viewkey=rel-1"><img class="videoThumb" src="https://cdn.example/rel1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=rel-1">Related 1</a>
      <div class="duration">08:00</div>
    </li>
  </ul>
</body></html>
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

const _shortieDetailsFixture = r'''
<!doctype html>
<html><body>
  <script>
    window.shortiesPlayer = {
      "videoId": 12345,
      "vkey": "shortie-fixture",
      "videoTitle": "Shortie fixture title",
      "shortieUrl": "https://rt.pornhub.com/shorties/shortie-fixture",
      "linkUrl": "/view_video.php?viewkey=shortie-fixture",
      "imageUrl": "https://cdn.example/shortie-poster.jpg",
      "intro": true,
      "mediaDefinitions": [
        {
          "format": "hls",
          "quality": 1080,
          "height": 1080,
          "width": 608,
          "videoUrl": "https://em-h.phncdn.com/hls/videos/202411/shortie/1080P.mp4/master.m3u8"
        },
        {
          "format": "hls",
          "quality": 720,
          "height": 720,
          "width": 406,
          "videoUrl": "https://em-h.phncdn.com/hls/videos/202411/shortie/720P.mp4/master.m3u8"
        },
        {
          "format": "hls",
          "quality": 480,
          "height": 480,
          "width": 270,
          "videoUrl": "https://em-h.phncdn.com/hls/videos/202411/shortie/480P.mp4/master.m3u8"
        },
        {
          "format": "mp4",
          "quality": [],
          "videoUrl": "https://rt.pornhub.com/video/get_media?x=1"
        }
      ]
    };
  </script>
</body></html>
''';

const _portraitShortHtml = r'''
<html><body><script type="application/json" id="initial-state">
{
  "videos": [{
    "vkey": "portrait-short",
    "videoTitle": "Portrait Short",
    "imageUrl": "https://cdn.example/short.jpg",
    "shortieUrl": "https://rt.pornhub.com/shorties/portrait-short",
    "duration": 30,
    "likeNumber": 90,
    "dislikeNumber": 10,
    "mediaDefinitions": [
      {"format":"hls","quality":"480","width":480,"height":854,"videoUrl":"https://em-h.phncdn.com/s480.m3u8"},
      {"format":"hls","quality":"1080","width":1080,"height":1920,"videoUrl":"https://em-h.phncdn.com/s1080.m3u8"}
    ]
  }]
}
</script></body></html>
''';
