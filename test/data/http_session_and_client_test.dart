import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prn_hub/src/core/site_profile.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/parsers/html_parsing_utils.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';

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

  group('SiteHttpSession & Cookies', () {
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

    test('concurrent 403s share a single session refresh', () async {
      var refreshes = 0;
      var metadataAttempts = 0;
      final client = PornhubClient(
        httpClient: MockClient((request) async {
          if (request.url.path == '/') {
            refreshes++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return http.Response('<html></html>', 200);
          }
          metadataAttempts++;
          if (metadataAttempts <= 3) return http.Response('Forbidden', 403);
          return http.Response(
            r'''{"video":{"video_id":"fixture-id","title":"Fixture","url":"https://rt.pornhub.com/view_video.php?viewkey=fixture-id","default_thumb":"https://cdn.example/fixture.jpg"}}''',
            200,
          );
        }),
      );
      addTearDown(client.close);

      await Future.wait([
        for (var i = 0; i < 3; i++) client.refreshSummary('fixture-id'),
      ]);

      expect(refreshes, 1);
      expect(metadataAttempts, 6);
    });

    test('a 429 without a short Retry-After is not retried at once', () async {
      var attempts = 0;
      final client = PornhubClient(
        httpClient: MockClient((request) async {
          attempts++;
          return http.Response(
            'slow down',
            429,
            headers: {'retry-after': '60'},
          );
        }),
      );
      addTearDown(client.close);

      await expectLater(
        client.refreshSummary('fixture-id'),
        throwsA(
          isA<PornhubClientException>().having(
            (error) => error.statusCode,
            'statusCode',
            429,
          ),
        ),
      );
      expect(attempts, 1);
    });

    test('expired cookies are removed from the session', () async {
      final cookies = <String?>[];
      final client = PornhubClient(
        httpClient: MockClient((request) async {
          cookies.add(request.headers['Cookie']);
          return http.Response(
            _homepageFixture,
            200,
            headers: {
              'set-cookie': cookies.length == 1
                  ? 'keep=1; Path=/, gone=1; Path=/'
                  : 'gone=deleted; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/',
            },
          );
        }),
      );
      addTearDown(client.close);

      await client.fetchVideos(page: 2);
      await client.fetchVideos(page: 3);
      await client.fetchVideos(page: 4);

      expect(cookies[0], contains('accessAgeDisclaimerPH=1'));
      expect(cookies[1], allOf(contains('keep=1'), contains('gone=1')));
      expect(cookies[2], contains('keep=1'));
      expect(cookies[2], isNot(contains('gone=')));
    });

    test(
      'cookies are scoped to *.pornhub.com, preserve commas, and URLs upgrade http->https',
      () async {
        final capturedCookies = <String, String?>{};
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            capturedCookies[request.url.host] = request.headers['Cookie'];
            if (request.url.host == 'rt.pornhub.com') {
              return http.Response(
                _remoteMediaExternalHostHtml,
                200,
                headers: {
                  'set-cookie': 'commaVal=a,b,c; Path=/, other=1; Path=/',
                },
              );
            }
            return http.Response(_getMediaResponse, 200);
          }),
        );
        addTearDown(client.close);

        await client.fetchVideoDetails(
          createTestVideo(
            0,
            pageUrl: 'http://www.pornhub.com/view_video.php?viewkey=abc',
          ),
        );
        expect(
          capturedCookies['rt.pornhub.com'],
          contains('accessAgeDisclaimerPH=1'),
        );
        expect(capturedCookies['external.example'], isNull);
        expect(
          client.playerHeaders('https://rt.pornhub.com/')['Cookie'],
          contains('commaVal=a,b,c'),
        );
        expect(SiteProfile.canonicalPageUrl(''), 'https://rt.pornhub.com/');
        expect(
          SiteProfile.canonicalPageUrl('http://m.pornhub.com/video'),
          'https://rt.pornhub.com/video',
        );
      },
    );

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

    test(
      'follows 301/302 redirects explicitly while preserving mobile UA and capturing hop cookies',
      () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/video/search') {
              return http.Response(
                '',
                301,
                headers: {
                  'location': '/gayporn',
                  'set-cookie':
                      'hop_cookie=ok; Path=/, platform=mobile; Path=/',
                },
              );
            }
            if (request.url.path == '/gayporn') {
              return http.Response(_singleFeedGayFixture, 200);
            }
            return http.Response('unexpected', 404);
          }),
        );
        addTearDown(client.close);

        final videos = await client.fetchVideos(query: 'gay');

        expect(videos.single.id, 'gay-feed-1');
        expect(requests.map((r) => r.url.path), ['/video/search', '/gayporn']);
        expect(requests.every((r) => !r.followRedirects), isTrue);
        expect(requests.last.headers['User-Agent'], SiteProfile.userAgent);
        expect(
          requests.last.headers['Accept-Language'],
          SiteProfile.acceptLanguage,
        );
        expect(requests.last.headers['Cookie'], contains('hop_cookie=ok'));
        expect(requests.last.headers['Cookie'], contains('platform=mobile'));
      },
    );

    test(
      'desktop photo requests never poison mobile session cookies with platform=pc',
      () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/') {
              return http.Response(
                _homepageFixture,
                200,
                headers: {
                  'set-cookie':
                      'platform=mobile; Path=/, ua=mobile_hash; Path=/, sess=abc; Path=/',
                },
              );
            }
            if (request.url.path == '/model/m/photos') {
              return http.Response(
                '<div class="photoAlbumListBlock" title="Set"><a href="/album/1"><img src="https://cdn.example/a.jpg"></a></div>',
                200,
                headers: {
                  'set-cookie': 'platform=pc; Path=/, ua=desktop_hash; Path=/',
                },
              );
            }
            return http.Response(
              _homepageFixture,
              200,
              headers: {'set-cookie': 'platform=pc; Path=/'},
            );
          }),
        );
        addTearDown(client.close);

        await client.fetchVideos();
        const profile = CreatorProfile(
          creator: CreatorSummary(
            name: 'M',
            pageUrl: 'https://rt.pornhub.com/model/m',
          ),
          description: '',
          avatarUrl: '',
          coverUrl: '',
          videosUrl: 'https://rt.pornhub.com/model/m/videos',
          photosUrl: 'https://rt.pornhub.com/model/m/photos',
        );
        await client.fetchCreatorPhotoAlbums(profile);
        await client.fetchVideos(page: 2);

        final photoReq = requests[1];
        expect(photoReq.headers['User-Agent'], SiteProfile.desktopUserAgent);
        expect(photoReq.headers['Cookie'], contains('accessAgeDisclaimerPH=1'));
        expect(photoReq.headers['Cookie'], isNot(contains('platform=mobile')));
        expect(photoReq.headers['Cookie'], isNot(contains('ua=mobile_hash')));

        final nextMobileReq = requests[2];
        expect(nextMobileReq.headers['User-Agent'], SiteProfile.userAgent);
        expect(nextMobileReq.headers['Cookie'], contains('platform=mobile'));
        expect(nextMobileReq.headers['Cookie'], contains('ua=mobile_hash'));
        expect(nextMobileReq.headers['Cookie'], isNot(contains('platform=pc')));
        expect(
          nextMobileReq.headers['Cookie'],
          isNot(contains('desktop_hash')),
        );
        expect(
          client.playerHeaders('https://rt.pornhub.com/')['Cookie'],
          isNot(contains('platform=pc')),
        );
      },
    );
  });

  group('Official Catalog & Routing', () {
    test(
      'loads further For You pages from paginated recommendations',
      () async {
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
      },
    );

    test(
      'loads Best directly from the official monthly page without per-card lookups',
      () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((incoming) async {
            requests.add(incoming);
            return http.Response(_topRatedFixture, 200);
          }),
        );
        addTearDown(client.close);

        final videos = await client.fetchVideos(order: CatalogOrder.topRated);

        final catalogRequest = requests.single;
        expect(catalogRequest.url.host, 'rt.pornhub.com');
        expect(catalogRequest.url.path, '/video');
        expect(catalogRequest.url.queryParameters, containsPair('o', 'tr'));
        expect(catalogRequest.url.queryParameters, containsPair('t', 'm'));
        expect(catalogRequest.headers['Referer'], 'https://rt.pornhub.com/');
        expect(catalogRequest.headers['Sec-Fetch-Mode'], 'navigate');
        expect(videos.map((video) => video.id), ['best-low', 'best-high']);
        expect(videos.first.thumbnailUrl, 'https://cdn.example/low.jpg');
      },
    );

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
      // Search pages are not ordered by rating: no per-card metadata lookups.
      expect(
        requests.where((r) => r.url.path == '/webmasters/video_by_id'),
        isEmpty,
      );
      expect(videos.single.rating, 0);
    });

    group('categories without a browse page', () {
      const directory =
          r'''{"categories":[{"id":2421,"category":"ai"},{"id":1621,"category":"butch-lesbian"},{"id":27,"category":"lesbian"},{"id":201,"category":"big-ass-1"}]}''';

      test('a 404 category is searched by name on every page', () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/webmasters/categories') {
              return http.Response(directory, 200);
            }
            if (request.url.path == '/video') {
              return http.Response('Not found', 404);
            }
            return http.Response(_searchResultsFixture, 200);
          }),
        );
        addTearDown(client.close);

        final first = await client.fetchVideos(category: 'ai');
        final second = await client.fetchVideos(category: 'ai', page: 2);

        expect(first, isNotEmpty);
        expect(second, isNotEmpty);
        final searches = requests
            .where((r) => r.url.path == '/video/search')
            .map((r) => r.url.queryParameters)
            .toList();
        expect(searches.first['search'], 'ai');
        expect(searches.first['filter_category'], '2421');
        expect(searches.last['page'], '2');
        // Page 2 goes straight to search: the browse page is not retried.
        expect(requests.where((r) => r.url.path == '/video'), hasLength(1));
      });

      test(
        'lesbian category without base browse slug searches with lesbian filter_category=27',
        () async {
          final requests = <http.Request>[];
          final client = PornhubClient(
            httpClient: MockClient((request) async {
              requests.add(request);
              if (request.url.path == '/webmasters/categories') {
                return http.Response(directory, 200);
              }
              return http.Response(_searchResultsFixture, 200);
            }),
          );
          addTearDown(client.close);

          final videos = await client.fetchVideos(category: 'butch-lesbian');

          expect(videos, isNotEmpty);
          final search = requests.last.url;
          expect(search.path, '/video/search');
          expect(search.queryParameters['search'], 'butch');
          expect(search.queryParameters['filter_category'], '27');
        },
      );

      test(
        'a category redirected to search keeps paging through search',
        () async {
          final requests = <http.Request>[];
          final client = PornhubClient(
            httpClient: MockClient((request) async {
              requests.add(request);
              if (request.url.path == '/webmasters/categories') {
                return http.Response(directory, 200);
              }
              return http.Response(_searchResultsFixture, 200);
            }),
          );
          addTearDown(client.close);

          expect(await client.fetchVideos(category: 'ai'), isNotEmpty);
          await client.fetchVideos(category: 'ai', page: 2);

          final last = requests.last.url;
          expect(last.path, '/video/search');
          expect(last.queryParameters['search'], 'ai');
          expect(last.queryParameters['filter_category'], '2421');
          expect(last.queryParameters['page'], '2');
        },
      );

      test('search words drop the numeric suffix', () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/webmasters/categories') {
              return http.Response(directory, 200);
            }
            if (request.url.path == '/video') {
              return http.Response('Not found', 404);
            }
            return http.Response(_searchResultsFixture, 200);
          }),
        );
        addTearDown(client.close);

        await client.fetchVideos(category: 'big-ass-1');

        expect(requests.last.url.queryParameters['search'], 'big ass');
      });
    });

    test(
      'maps *-lesbian categories to /video/incategories/<base>/lesbian with search fallback',
      () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/webmasters/categories') {
              return http.Response(
                r'''{"categories":[{"id":19,"category":"fisting"},{"id":27,"category":"lesbian"},{"id":29,"category":"milf"},{"id":1761,"category":"fisting-lesbian"},{"id":1911,"category":"milf-lesbian"}]}''',
                200,
              );
            }
            if (request.url.path == '/video/incategories/fisting/lesbian') {
              return http.Response(_topRatedFixture, 200);
            }
            if (request.url.path == '/video/incategories/milf/lesbian') {
              return http.Response('Not found', 404);
            }
            return http.Response(_searchResultsFixture, 200);
          }),
        );
        addTearDown(client.close);

        final videos = await client.fetchVideos(
          page: 2,
          category: 'fisting-lesbian',
        );
        final incatReq = requests.firstWhere(
          (request) =>
              request.url.path == '/video/incategories/fisting/lesbian',
        );
        expect(incatReq.url.queryParameters, containsPair('page', '2'));
        expect(incatReq.url.queryParameters, isNot(contains('segment')));
        expect(videos, hasLength(2));

        // 404 on incategories falls back to lesbian search with filter_category=27.
        final fallback = await client.fetchVideos(category: 'milf-lesbian');
        expect(fallback, isNotEmpty);
        expect(requests.last.url.path, '/video/search');
        expect(requests.last.url.queryParameters['search'], 'milf');
        expect(requests.last.url.queryParameters['filter_category'], '27');
      },
    );

    test(
      'routes gay and *-gay categories to /gay/video and /gay/video/search',
      () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/webmasters/categories') {
              return http.Response(
                r'''{"categories":[{"id":3,"category":"amateur"},{"id":35,"category":"anal"},{"id":63,"category":"gay"},{"id":252,"category":"amateur-gay"},{"id":2451,"category":"anal-gay"}]}''',
                200,
              );
            }
            if (request.url.path == '/gay/video' &&
                request.url.queryParameters['c'] == '2451') {
              return http.Response('Not found', 404);
            }
            if (request.url.path == '/gay/video/search') {
              return http.Response(_searchResultsFixture, 200);
            }
            return http.Response(_topRatedFixture, 200);
          }),
        );
        addTearDown(client.close);

        await client.fetchVideos(category: 'gay');
        expect(requests.last.url.path, '/gay/video');
        expect(requests.last.url.queryParameters, isEmpty);

        await client.fetchVideos(category: 'amateur-gay');
        expect(requests.last.url.path, '/gay/video');
        expect(requests.last.url.queryParameters, {'c': '252'});

        await client.fetchVideos(category: 'anal-gay');
        expect(requests.last.url.path, '/gay/video/search');
        expect(requests.last.url.queryParameters['search'], 'anal');
        expect(requests.last.url.queryParameters, isNot(contains('segment')));
      },
    );

    test(
      'zero-result search returning HTTP 404 on page 1 returns empty list cleanly',
      () async {
        final client = PornhubClient(
          httpClient: MockClient((_) async => http.Response('Not Found', 404)),
        );
        addTearDown(client.close);

        expect(
          await client.fetchVideos(query: 'zzz_no_results_99999'),
          isEmpty,
        );
      },
    );

    test(
      'deleted video HTTP 404/410 surfaces a friendly Russian unavailable message',
      () async {
        for (final status in const [404, 410]) {
          final client = PornhubClient(
            httpClient: MockClient((_) async => http.Response('Gone', status)),
          );
          addTearDown(client.close);

          await expectLater(
            client.fetchVideoDetails(summary),
            throwsA(
              isA<PornhubClientException>()
                  .having((e) => e.statusCode, 'statusCode', status)
                  .having(
                    (e) => e.message,
                    'message',
                    'Этот ролик удалён или недоступен.',
                  ),
            ),
          );
        }
      },
    );

    test(
      'fetchShorts page 1 omits trailing question mark on /shorties',
      () async {
        late Uri requested;
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requested = request.url;
            return http.Response(_homepageFixture, 200);
          }),
        );
        addTearDown(client.close);

        await client.fetchShorts();
        expect(requested.toString(), 'https://rt.pornhub.com/shorties');
        expect(requested.hasQuery, isFalse);
      },
    );

    test(
      'pageUri resolves relative paths and parseCompactNumber supports Cyrillic k/m',
      () {
        expect(
          pageUri('/model/foo/videos', 1).toString(),
          'https://rt.pornhub.com/model/foo/videos',
        );
        expect(
          pageUri('/model/foo/videos', 2, extraQuery: {'o': 'mv'}).toString(),
          'https://rt.pornhub.com/model/foo/videos?o=mv&page=2',
        );
        expect(parseCompactNumber('2,5к'), 2500);
        expect(parseCompactNumber('1.2м'), 1200000);
      },
    );

    test(
      'concurrent fetchCategories coalesces to one request and caches result',
      () async {
        var calls = 0;
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            calls++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return http.Response(
              '{"categories":[{"id":3,"category":"amateur"}]}',
              200,
            );
          }),
        );
        addTearDown(client.close);

        final results = await Future.wait([
          client.fetchCategories(),
          client.fetchCategories(),
          client.fetchCategories(),
        ]);
        expect(calls, 1);
        expect(results.every((r) => r.single == 'amateur'), isTrue);
        expect(await client.fetchCategories(), ['amateur']);
        expect(calls, 1);
      },
    );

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
        expect(videos, hasLength(1));
        expect(
          requests.where((r) => r.url.path == '/webmasters/video_by_id'),
          isEmpty,
        );
      },
    );

    test(
      'fetchTags skips non-ASCII Cyrillic prefixes without HTTP request',
      () async {
        var calls = 0;
        final client = PornhubClient(
          httpClient: MockClient((_) async {
            calls++;
            return http.Response('{}', 200);
          }),
        );
        addTearDown(client.close);

        expect(await client.fetchTags(prefix: 'рыжая'), isEmpty);
        expect(calls, 0);
      },
    );

    test('a page past the end of a feed is empty, not an error', () async {
      final client = PornhubClient(
        httpClient: MockClient((request) async {
          if (request.url.queryParameters['page'] == '2') {
            return http.Response('<html><body></body></html>', 200);
          }
          return http.Response('Not found', 404);
        }),
      );
      addTearDown(client.close);

      expect(await client.fetchVideos(page: 2), isEmpty);
      expect(await client.fetchVideos(page: 3), isEmpty);
      expect(
        await client.fetchVideos(page: 3, order: CatalogOrder.newest),
        isEmpty,
      );
      await expectLater(
        client.fetchVideos(),
        throwsA(isA<PornhubClientException>()),
      );
    });

    test('creator/album/photo 404 on page > 1 returns empty list', () async {
      final client = PornhubClient(
        httpClient: MockClient((_) async => http.Response('not found', 404)),
      );
      addTearDown(client.close);
      const profile = CreatorProfile(
        creator: CreatorSummary(
          name: 'M',
          pageUrl: 'https://rt.pornhub.com/model/m',
        ),
        description: '',
        avatarUrl: '',
        coverUrl: '',
        videosUrl: 'https://rt.pornhub.com/model/m/videos',
        photosUrl: 'https://rt.pornhub.com/model/m/photos',
        shortsUrl: 'https://rt.pornhub.com/model/m/shorties',
      );
      const album = PhotoAlbumSummary(
        id: 'a1',
        title: 'Album',
        pageUrl: 'https://rt.pornhub.com/album/a1',
        coverUrl: 'https://cdn.example/c.jpg',
        photoCount: 10,
      );

      expect(await client.fetchCreatorVideos(profile, page: 2), isEmpty);
      expect(await client.fetchCreatorShorts(profile, page: 2), isEmpty);
      expect(await client.fetchCreatorPhotoAlbums(profile, page: 2), isEmpty);
      expect(await client.fetchAlbumPhotos(album, page: 2), isEmpty);
    });

    test('parses full-size pages on a background isolate', () async {
      // Real pages are hundreds of KB; this one crosses the inline limit.
      final largePage = _homepageFixture.replaceFirst(
        '</ul>',
        '</ul><!-- ${'x' * (80 * 1024)} -->',
      );
      final client = PornhubClient(
        httpClient: MockClient(
          (request) async => http.Response(largePage, 200),
        ),
      );
      addTearDown(client.close);

      final videos = await client.fetchVideos(page: 2);

      expect(videos.single.id, 'curated-fixture');
      expect(videos.single.views, 1200000);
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

    test("related videos look up the open video's category once", () async {
      final requests = <http.Request>[];
      final client = PornhubClient(
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/webmasters/video_by_id') {
            return http.Response(
              r'''{"video":{"video_id":"fixture-id","title":"Fixture","url":"https://rt.pornhub.com/view_video.php?viewkey=fixture-id","default_thumb":"https://cdn.example/f.jpg","tags":[{"tag_name":"fixture-tag"}]}}''',
              200,
            );
          }
          return http.Response(_searchResultsFixture, 200);
        }),
      );
      addTearDown(client.close);

      await client.fetchRelated(
        summary.copyWith(tags: const [], categories: const []),
      );

      expect(
        requests.where((r) => r.url.path == '/webmasters/video_by_id'),
        hasLength(1),
      );
      final search = requests.lastWhere((r) => r.url.path == '/video/search');
      expect(search.url.queryParameters['search'], 'fixture-tag');
    });
  });

  group('VideoSummary Model', () {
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
        'url':
            'https://rt.pornhub.com/view_video.php?viewkey=thumbnail-fixture',
        'default_thumb': 'https://pix-cdn77.phncdn.com/default.jpg',
        'thumbs': [
          {'src': 'https://pix-cdn77.phncdn.com/frame.jpg'},
          {'src': 'https://pix-fl.phncdn.com/frame.jpg'},
        ],
      });

      expect(video.thumbnailUrl, 'https://pix-fl.phncdn.com/frame.jpg');
    });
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
  <script>
    var flashvars_123 = {
      "image_url": "https://cdn.example/poster.jpg",
      "mediaDefinitions": [
        {"format":"hls","quality":"1080","width":1920,"height":1080,"videoUrl":"https://cdn.example/1080.m3u8?token=a"}
      ]
    };
  </script>
</body>
</html>
''';

const _remoteMediaExternalHostHtml = r'''
<html><body><script>
var flashvars_1 = {
  "image_url": "https://cdn.example/poster.jpg",
  "mediaDefinitions": [
    {"format":"mp4","quality":[],"width":1920,"height":1080,"remote":true,"defaultQuality":true,"videoUrl":"http://external.example/get_media?s=abc"}
  ]
};
</script></body></html>
''';

const _getMediaResponse = r'''
[
  {"format":"mp4","quality":"720","videoUrl":"https://em.phncdn.com/720.mp4"}
]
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

const _singleFeedGayFixture = r'''
<!doctype html>
<html><body>
  <ul id="singleFeedSection">
    <li data-video-vkey="gay-feed-1">
      <a class="imageLink" href="/view_video.php?viewkey=gay-feed-1">
        <img class="videoThumb" src="https://cdn.example/gay1.jpg" alt="Gay feed video">
      </a>
      <div class="duration">11:20</div>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=gay-feed-1">Gay feed video</a>
    </li>
  </ul>
</body></html>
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
