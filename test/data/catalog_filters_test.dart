import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prn_hub/src/data/catalog_filters.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';

void main() {
  group('Formatting & Labels', () {
    test('durations share one display format', () {
      expect(compactDuration('00:43'), '0:43');
      expect(compactDuration('01:18'), '1:18');
      expect(compactDuration('12:36'), '12:36');
      expect(compactDuration('0:05:10'), '5:10');
      expect(compactDuration('1:02:03'), '1:02:03');
      expect(compactDuration('60:00'), '1:00:00');
      expect(compactDuration('105:28'), '1:45:28');
      expect(compactDuration('408:01'), '6:48:01');
      expect(compactDuration('VR'), 'VR');
    });

    test('category slugs get readable labels', () {
      expect(categoryLabel('60fps-1'), '60 FPS');
      expect(categoryLabel('180-1'), 'VR 180°');
      expect(categoryLabel('3d'), '3D');
      expect(categoryLabel('18-25'), '18–25');
      expect(categoryLabel('ai-gay'), 'AI · Gay');
      expect(categoryLabel('amateur-lesbian'), 'Amateur · Lesbian');
      expect(categoryLabel('big-ass'), 'Big Ass');
      expect(categoryLabel('pov'), 'POV');
      expect(categoryLabel('Amateur'), 'Amateur');
      expect(categoryLabel(''), '');
    });

    test('matchesCategoryFilter matches both raw slug and formatted label', () {
      expect(matchesCategoryFilter('60fps-1', '60 fps'), isTrue);
      expect(matchesCategoryFilter('180-1', 'vr 180'), isTrue);
      expect(matchesCategoryFilter('big-ass', 'big ass'), isTrue);
      expect(matchesCategoryFilter('big-ass', 'big-ass'), isTrue);
      expect(matchesCategoryFilter('amateur', 'lesbian'), isFalse);
    });
  });

  group('CatalogFilters Model', () {
    test('normalizes explicit tags, preserves phrases, and freezes input', () {
      final input = [' # Nature ', 'city   walk', 'NATURE', '', '##music'];
      final filters = CatalogFilters(tags: input, category: ' Travel ');
      input.clear();
      expect(filters.tags, ['Nature', 'city walk', 'music']);
      expect(filters.category, 'Travel');
      expect(() => filters.tags.add('other'), throwsUnsupportedError);
      expect(CatalogFilters(tags: [' # '], category: ' ').isEmpty, isTrue);
    });

    test(
      'batch input splits delimiters and hashtags without splitting phrases',
      () {
        expect(
          CatalogFilters.parseInput(
            ' #Nature, city   walk; MUSIC\n##nature #travel',
          ),
          ['Nature', 'city walk', 'MUSIC', 'travel'],
        );
      },
    );

    test('supports value equality, hashCode, copyWith, and extra count', () {
      final a = CatalogFilters(
        tags: ['solo'],
        category: 'amateur',
        order: CatalogOrder.mostViewed,
        period: CatalogPeriod.week,
        production: CatalogProduction.homemade,
        duration: CatalogDuration.medium,
        hdOnly: true,
        excludedCategory: 'lesbian',
      );
      final b = a.copyWith();
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.activeExtraFilterCount, 5);
    });
  });

  group('Filter & Category+Tag Routing', () {
    test(
      'combined category and tags retain all query parameters and server rows',
      () async {
        final requests = <http.Request>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/webmasters/categories') {
              return http.Response(
                '{"categories":[{"id":7,"category":"Nature"}]}',
                200,
              );
            }
            if (request.url.path == '/video/search') {
              return http.Response(_resultsHtml, 200);
            }
            // Optional metadata doesn't contain every search term. Keep server rows.
            return http.Response(
              '{"video":{"video_id":"result","title":"Result","tags":[{"tag_name":"other"}]}}',
              200,
            );
          }),
        );
        addTearDown(client.close);

        final videos = await client.fetchFilteredVideos(
          filters: CatalogFilters(
            tags: ['travel', 'city walk'],
            category: 'NATURE',
            order: CatalogOrder.newest,
          ),
          page: 2,
        );
        final search = requests
            .singleWhere((r) => r.url.path == '/video/search')
            .url;
        expect(search.queryParameters, {
          'search': 'travel city walk',
          'filter_category': '7',
          'o': 'mr',
          'page': '2',
        });
        expect(
          requests.where((r) => r.url.path == '/webmasters/search'),
          isEmpty,
        );
        expect(videos.single.id, 'result');
      },
    );

    test(
      'period codes map daily->t and yearly->y on browse and search',
      () async {
        final requests = <Uri>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request.url);
            return http.Response(_catalogHtml, 200);
          }),
        );
        addTearDown(client.close);

        await client.fetchVideos(order: CatalogOrder.topRated, period: 'daily');
        await client.fetchVideos(
          query: 'solo',
          order: CatalogOrder.topRated,
          period: 'yearly',
        );
        await client.fetchVideos(order: CatalogOrder.hottest);
        await client.fetchVideos(order: CatalogOrder.longest);

        expect(requests[0].queryParameters, {'o': 'tr', 't': 't'});
        expect(requests[1].path, '/video/search');
        expect(requests[1].queryParameters, {
          'search': 'solo',
          'o': 'tr',
          't': 'y',
        });
        expect(requests[2].queryParameters, {'o': 'ht'});
        expect(requests[3].queryParameters, {'o': 'lg'});
      },
    );

    test(
      'forwards extra filter params and caches contextual related tags',
      () async {
        final filters = CatalogFilters(
          tags: ['solo'],
          category: 'amateur',
          order: CatalogOrder.mostViewed,
          period: CatalogPeriod.week,
          production: CatalogProduction.homemade,
          duration: CatalogDuration.medium,
          hdOnly: true,
          excludedCategory: 'lesbian',
        );

        final requests = <Uri>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request.url);
            if (request.url.path == '/webmasters/categories') {
              return http.Response(
                '{"categories":[{"id":3,"category":"amateur"},{"id":27,"category":"lesbian"}]}',
                200,
              );
            }
            return http.Response(
              _searchWithDrawerHtml,
              200,
              headers: const {'content-type': 'text/html; charset=utf-8'},
            );
          }),
        );
        addTearDown(client.close);

        await client.fetchFilteredVideos(filters: filters);
        final searchUri = requests.lastWhere((u) => u.path == '/video/search');
        expect(searchUri.queryParameters, {
          'search': 'solo',
          'filter_category': '3',
          'o': 'mv',
          't': 'w',
          'p': 'homemade',
          'min_duration': '10',
          'max_duration': '20',
          'hd': '1',
          'exclude_category': '27',
        });
        expect(client.relatedTagsFor(filters), ['solo girl', 'amateur solo']);
      },
    );

    test(
      'search-only and segmented categories preserve category words when combined with tags',
      () async {
        final requests = <Uri>[];
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            requests.add(request.url);
            if (request.url.path == '/webmasters/categories') {
              return http.Response(
                '{"categories":['
                '{"id":3,"category":"amateur"},'
                '{"id":19,"category":"fisting"},'
                '{"id":27,"category":"lesbian"},'
                '{"id":252,"category":"amateur-gay"},'
                '{"id":1621,"category":"butch-lesbian"},'
                '{"id":2421,"category":"ai"}'
                ']}',
                200,
              );
            }
            if (request.url.path == '/video' &&
                request.url.queryParameters['c'] == '1621') {
              return http.Response('not found', 404);
            }
            return http.Response(
              _searchWithDrawerHtml,
              200,
              headers: const {'content-type': 'text/html; charset=utf-8'},
            );
          }),
        );
        addTearDown(client.close);

        // Search-only lesbian category without a base browse slug uses lesbian
        // search (filter_category=27) and preserves its words when tags are added.
        await client.fetchVideos(category: 'butch-lesbian');
        await client.fetchFilteredVideos(
          filters: CatalogFilters(category: 'butch-lesbian', tags: ['solo']),
        );
        expect(requests.last.path, '/video/search');
        expect(requests.last.queryParameters['search'], 'butch solo');
        expect(requests.last.queryParameters['filter_category'], '27');

        // Direct search-only category + tag detects unsupported filter_category
        // from the filter drawer and requeries with the category words included.
        await client.fetchFilteredVideos(
          filters: CatalogFilters(category: 'ai', tags: ['solo']),
        );
        expect(requests.last.queryParameters['search'], 'ai solo');

        // Segmented lesbian category + tag keeps base words + filter_category=27.
        await client.fetchFilteredVideos(
          filters: CatalogFilters(category: 'fisting-lesbian', tags: ['solo']),
        );
        expect(requests.last.queryParameters['search'], 'fisting solo');
        expect(requests.last.queryParameters['filter_category'], '27');
        expect(requests.last.queryParameters, isNot(contains('segment')));

        // Segmented gay category + tag routes to /gay/video/search (never straight).
        await client.fetchFilteredVideos(
          filters: CatalogFilters(category: 'amateur-gay', tags: ['solo']),
        );
        expect(requests.last.path, '/gay/video/search');
        expect(requests.last.queryParameters['search'], 'amateur solo');
        expect(requests.last.queryParameters, isNot(contains('segment')));
      },
    );

    test(
      'category browse passes slug as currentCategory so companion tags exclude itself',
      () async {
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            if (request.url.path == '/webmasters/categories') {
              return http.Response(
                '{"categories":[{"id":3,"category":"amateur"}]}',
                200,
              );
            }
            return http.Response('''
<html><body>
  <a href="/video/incategories/amateur/japanese">Japanese</a>
  <a href="/video/incategories/amateur/60fps-1">60fps</a>
  <ul class="browseVideo-tabSplit">
    <li data-video-vkey="v1">
      <a class="imageLink" href="/view_video.php?viewkey=v1"><img class="videoThumb" src="https://cdn.example/v1.jpg"></a>
      <a class="thumbnailTitle" href="/view_video.php?viewkey=v1">Video 1</a>
      <div class="duration">05:00</div>
    </li>
  </ul>
</body></html>
''', 200);
          }),
        );
        addTearDown(client.close);

        await client.fetchVideos(category: 'amateur');
        expect(client.relatedTagsFor(CatalogFilters(category: 'amateur')), [
          'japanese',
          '60fps',
        ]);
      },
    );

    test(
      'relatedTagsForQuery looks up cached tags scoped to an active search category',
      () async {
        final client = PornhubClient(
          httpClient: MockClient((request) async {
            if (request.url.path == '/webmasters/categories') {
              return http.Response(
                '{"categories":[{"id":3,"category":"amateur"}]}',
                200,
              );
            }
            return http.Response(
              _searchWithDrawerHtml,
              200,
              headers: const {'content-type': 'text/html; charset=utf-8'},
            );
          }),
        );
        addTearDown(client.close);

        await client.fetchCatalog(
          filters: CatalogFilters(category: 'amateur'),
          query: 'solo',
        );
        expect(client.relatedTagsForQuery('solo', category: 'amateur'), [
          'solo girl',
          'amateur solo',
        ]);
      },
    );

    test('empty filters do not send a request', () async {
      var calls = 0;
      final client = PornhubClient(
        httpClient: MockClient((_) async {
          calls++;
          return http.Response('', 500);
        }),
      );
      addTearDown(client.close);
      expect(
        await client.fetchFilteredVideos(filters: CatalogFilters()),
        isEmpty,
      );
      expect(calls, 0);
    });

    test('an empty result container is a valid empty page', () async {
      final client = PornhubClient(
        httpClient: MockClient(
          (_) async =>
              http.Response('<ul id="videoListSearchResults"></ul>', 200),
        ),
      );
      addTearDown(client.close);
      expect(
        await client.fetchTaggedVideos(tags: ['nature', 'music']),
        isEmpty,
      );
    });

    test('a present but unreadable video is still a parsing error', () async {
      final client = PornhubClient(
        httpClient: MockClient(
          (_) async => http.Response(
            '<ul id="videoListSearchResults"><li data-video-vkey="broken"></li></ul>',
            200,
          ),
        ),
      );
      addTearDown(client.close);
      await expectLater(
        client.fetchTaggedVideos(tags: ['nature']),
        throwsA(isA<PornhubClientException>()),
      );
    });
  });
}

const _resultsHtml = '''
<ul id="videoListSearchResults"><li data-video-vkey="result">
  <a class="imageLink" href="/view_video.php?viewkey=result"><img class="videoThumb" src="https://cdn.example/result.jpg"></a>
  <a class="thumbnailTitle" href="/view_video.php?viewkey=result">Result</a><span class="duration">01:00</span>
</li></ul>
''';

const _catalogHtml = r'''
<ul class="browseVideo-tabSplit" id="videoListSearchResults">
  <li data-video-vkey="v1">
    <a class="imageLink" href="/view_video.php?viewkey=v1"><img class="videoThumb" src="https://cdn.example/v1.jpg"></a>
    <a class="thumbnailTitle" href="/view_video.php?viewkey=v1">Video 1</a>
    <div class="duration">05:00</div>
  </li>
</ul>
''';

const _searchWithDrawerHtml = r'''
<html><body>
  <input type="checkbox" id="includedCats_3">
  <input type="checkbox" id="includedCats_19">
  <input type="checkbox" id="includedCats_27">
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
