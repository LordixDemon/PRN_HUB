// Unified live Android Phone E2E suite against the real network and real
// ExoPlayer decoder (no fakes/mocks):
//
//   flutter drive --profile --no-dds -d emulator-5554 \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/phone_live_e2e_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/app.dart';
import 'package:prn_hub/src/data/catalog_filters.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';
import 'package:prn_hub/src/ui/screens/shorts_screen.dart';
import 'package:prn_hub/src/ui/screens/tag_screen.dart';
import 'package:prn_hub/src/ui/screens/video_screen.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/integration_helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Live client & viewer contract', () {
    testWidgets(
      'creators, photo albums, full photos, shorts, and multi-tag queries',
      (_) async {
        final client = PornhubClient();
        addTearDown(client.close);

        final newest = await client.fetchVideos(order: CatalogOrder.newest);
        expect(newest, isNotEmpty);
        expect(
          newest.every(
            (video) =>
                video.title.trim().toLowerCase() != 'просмотрено' &&
                video.thumbnailUrl.startsWith('https://'),
          ),
          isTrue,
        );

        final shorts = await client.fetchShorts();
        expect(shorts, isNotEmpty);
        expect(
          shorts.first.pageUrl,
          anyOf(contains('/shorties/'), contains('viewkey=')),
        );
        final shortDetails = await client.fetchShortDetails(shorts.first);
        expect(shortDetails.streams, isNotEmpty);
        expect(shortDetails.streams.last.height, greaterThan(0));

        const creator = CreatorSummary(
          name: 'Madelaine Rousset',
          pageUrl: 'https://rt.pornhub.com/model/madelaine-rousset',
          kind: 'model',
        );
        final profile = await client.fetchCreatorProfile(creator);
        expect(profile.creator.name.toLowerCase(), contains('madelaine'));
        expect(profile.videosUrl, contains('/model/madelaine-rousset'));

        final creatorVideos = await client.fetchCreatorVideos(profile);
        expect(creatorVideos, isNotEmpty);
        expect(
          creatorVideos.every((video) => video.pageUrl.isNotEmpty),
          isTrue,
        );

        final albums = await client.fetchCreatorPhotoAlbums(profile);
        expect(albums, isNotEmpty);
        expect(albums.every((a) => !a.title.contains('\n')), isTrue);
        var photos = <PhotoItem>[];
        for (final album in albums.take(5)) {
          photos = await client.fetchAlbumPhotos(album);
          if (photos.isNotEmpty) break;
        }
        expect(photos, isNotEmpty);
        final fullPhoto = await client.fetchPhotoDetails(photos.first);
        expect(fullPhoto.imageUrl, startsWith('https://'));

        const reportedVideo = VideoSummary(
          id: '684c544e1f724',
          title: 'Reported album fixture',
          pageUrl:
              'https://rt.pornhub.com/view_video.php?viewkey=684c544e1f724',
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
        final reportedDetails = await client.fetchVideoDetails(reportedVideo);
        final reportedCreator = reportedDetails.creator;
        expect(reportedCreator, isNotNull);
        expect(reportedCreator!.name, isNotEmpty);
        expect(reportedCreator.canOpen, isTrue);
        final reportedProfile = await client.fetchCreatorProfile(
          reportedCreator,
        );
        final reportedAlbums = await client.fetchCreatorPhotoAlbums(
          reportedProfile,
        );
        expect(reportedAlbums, isNotEmpty);
        var reportedPhotos = <PhotoItem>[];
        for (final album in reportedAlbums.take(5)) {
          reportedPhotos = await client.fetchAlbumPhotos(album);
          if (reportedPhotos.length > 1) break;
        }
        expect(reportedPhotos.length, greaterThan(1));
        expect(
          reportedPhotos.every(
            (photo) =>
                photo.pageUrl.contains('/photo/') &&
                photo.thumbnailUrl.startsWith('https://'),
          ),
          isTrue,
        );

        final jTags = await client.fetchTags(prefix: 'joi');
        final sTags = await client.fetchTags(prefix: 'solo');
        expect(jTags, contains('joi'));
        expect(sTags, contains('solo'));
        final tagged = await client.fetchTaggedVideos(
          tags: const ['joi', 'solo'],
        );
        expect(tagged, isNotEmpty);
        expect(
          tagged.every(
            (video) =>
                video.tags.isEmpty ||
                ({
                  for (final tag in video.tags) tag.toLowerCase(),
                }.containsAll(const {'joi', 'solo'})),
          ),
          isTrue,
        );
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });

  group('Live phone UI & ExoPlayer E2E', () {
    testWidgets(
      'feed scroll, filters, 10+ real ExoPlayer videos, tags, categories, shorts, search',
      (tester) async {
        tester.testTextInput.register();
        addTearDown(tester.testTextInput.unregister);
        SharedPreferences.setMockInitialValues({});
        final client = PornhubClient();
        final library = await LocalLibrary.load();
        addTearDown(() {
          client.close();
          library.dispose();
        });

        await tester.pumpWidget(
          PrnHubApp(
            client: client,
            library: library,
            television: false,
            disposeDependencies: false,
          ),
        );

        // 1) Home feed initial load & infinite scroll pagination.
        await pumpUntil(
          tester,
          () => find.byType(VideoCard).evaluate().length >= 4,
          reason: 'Home feed VideoCards',
          failOnException: true,
        );
        final initialIds = find
            .byType(VideoCard)
            .evaluate()
            .map((e) => (e.widget as VideoCard).video.id)
            .toSet();
        final homeScrollable = find.byType(CustomScrollView).first;
        for (var i = 0; i < 6; i++) {
          await tester.drag(homeScrollable, const Offset(0, -900));
          await tester.pump(const Duration(milliseconds: 400));
        }
        await pumpUntil(
          tester,
          () {
            final currentIds = find
                .byType(VideoCard)
                .evaluate()
                .map((e) => (e.widget as VideoCard).video.id)
                .toSet();
            return currentIds.difference(initialIds).isNotEmpty;
          },
          reason: 'scrolled Home feed cards',
          failOnException: true,
        );

        // Scroll back to top and test original-site filters (Hottest + 10-20 min + Homemade + HD).
        for (var i = 0; i < 8; i++) {
          await tester.drag(homeScrollable, const Offset(0, 1200));
          await tester.pump(const Duration(milliseconds: 200));
        }
        await tester.tap(find.text('Горячее'));
        await tester.pump(const Duration(milliseconds: 400));
        await pumpUntil(
          tester,
          () => find.byType(VideoCard).evaluate().length >= 4,
          reason: 'Hottest feed cards',
          failOnException: true,
        );

        await tester.tap(find.byTooltip('Фильтры каталога'));
        await tester.pumpAndSettle(const Duration(milliseconds: 400));
        await tester.tap(find.text('10–20 мин'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('Домашнее'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('Только HD'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('Применить'));
        await tester.pump(const Duration(milliseconds: 500));
        await pumpUntil(
          tester,
          () => find.byType(VideoCard).evaluate().length >= 4,
          reason: 'Hottest + 10-20 min + Homemade + HD filtered catalog',
          failOnException: true,
        );
        expect(find.text('10–20 мин'), findsOneWidget);
        expect(find.text('Домашнее'), findsOneWidget);
        expect(find.text('Только HD'), findsOneWidget);

        // 2) Verify real ExoPlayer playback across 10 live videos plus remote
        //    get_media progressive MP4 fallback.
        final featured = await client.fetchVideos(order: CatalogOrder.featured);
        final newest = await client.fetchVideos(order: CatalogOrder.newest);
        final topRated = await client.fetchVideos(order: CatalogOrder.topRated);

        const remoteOnlyVideo = VideoSummary(
          id: '6aed2d807798b',
          title: 'Remote get_media MP4 verification',
          pageUrl:
              'https://rt.pornhub.com/view_video.php?viewkey=6aed2d807798b',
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
        final remoteDetails = await client.fetchVideoDetails(remoteOnlyVideo);
        expect(remoteDetails.streams.length, greaterThanOrEqualTo(3));
        expect(remoteDetails.streams.every((s) => s.format == 'mp4'), isTrue);

        final candidateVideos = <VideoSummary>[
          ...featured.take(7),
          ...newest.take(2),
          ...topRated.take(1),
        ];

        final navState = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );

        final firstDetails = await client.fetchVideoDetails(
          candidateVideos.first,
        );
        final mp4Fallback = await client.resolveRemoteMediaStreams(
          firstDetails,
        );
        expect(
          mp4Fallback,
          isNotEmpty,
          reason: 'Expected remote get_media MP4 fallback streams',
        );
        navState.push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Center(
                child: NativeVideoPlayer(
                  streams: mp4Fallback,
                  headers: client.playerHeaders(firstDetails.summary.pageUrl),
                  headersProvider: () =>
                      client.playerHeaders(firstDetails.summary.pageUrl),
                  posterUrl: firstDetails.posterUrl,
                  initialPosition: Duration.zero,
                  onPositionChanged: (_) {},
                  onFullscreenChanged: (_, _) {},
                ),
              ),
            ),
          ),
        );
        await waitForExoPlayerPlayback(
          tester,
          label: 'get_media MP4 (${firstDetails.summary.id})',
        );
        navState.pop();
        await tester.pump(const Duration(milliseconds: 500));

        var verifiedTagsCount = 0;
        for (var i = 0; i < candidateVideos.length; i++) {
          final video = candidateVideos[i];
          navState.push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  VideoScreen(summary: video, client: client, library: library),
            ),
          );
          await pumpUntil(
            tester,
            () => find.byType(NativeVideoPlayer).evaluate().isNotEmpty,
            timeout: const Duration(seconds: 25),
            reason:
                'NativeVideoPlayer for video ${i + 1}/${candidateVideos.length} (${video.id})',
            failOnException: true,
          );
          final player = tester.widget<NativeVideoPlayer>(
            find.byType(NativeVideoPlayer),
          );
          expect(
            player.streams,
            isNotEmpty,
            reason: 'No streams for ${video.id}',
          );
          for (final s in player.streams) {
            if (s.width > 0 && s.height > s.width) {
              expect(
                const {'426p', '854p', '1280p', '1920p'},
                isNot(contains(s.quality)),
                reason: 'Bogus portrait quality ${s.quality} on ${video.id}',
              );
            }
          }
          await waitForExoPlayerPlayback(
            tester,
            label: 'video #${i + 1} (${video.id})',
          );

          if (verifiedTagsCount == 0) {
            final tagFinders = find.byWidgetPredicate(
              (w) =>
                  w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('video-tag-'),
            );
            if (tagFinders.evaluate().isNotEmpty) {
              verifiedTagsCount++;
              final firstTagKey =
                  (tagFinders.evaluate().first.widget.key! as ValueKey<String>)
                      .value;
              final tagName = firstTagKey.substring('video-tag-'.length);
              await tester.ensureVisible(tagFinders.first);
              await tester.pump(const Duration(milliseconds: 200));
              await tester.tap(tagFinders.first);
              await pumpUntil(
                tester,
                () => find.byType(TagScreen).evaluate().isNotEmpty,
                reason: 'TagScreen from video tag "$tagName"',
                failOnException: true,
              );
              await pumpUntil(
                tester,
                () => find.byType(VideoCard).evaluate().isNotEmpty,
                reason: 'TagScreen videos for "$tagName"',
                failOnException: true,
              );
              final relatedChips = find.descendant(
                of: find.byType(TagScreen),
                matching: find.byType(ActionChip),
              );
              if (relatedChips.evaluate().isNotEmpty) {
                await tester.tap(relatedChips.first);
                await tester.pump(const Duration(milliseconds: 500));
                await pumpUntil(
                  tester,
                  () =>
                      find
                          .descendant(
                            of: find.byType(TagScreen),
                            matching: find.byType(InputChip),
                          )
                          .evaluate()
                          .length >=
                      2,
                  reason: 'stacked additional tag chip',
                  failOnException: true,
                );
                await pumpUntil(
                  tester,
                  () => find.byType(VideoCard).evaluate().isNotEmpty,
                  reason: 'videos for stacked tags',
                  failOnException: true,
                );
              }
              navState.pop();
              await tester.pump(const Duration(milliseconds: 500));
            }
          }

          navState.pop();
          await tester.pump(const Duration(milliseconds: 600));
        }
        expect(
          verifiedTagsCount,
          greaterThan(0),
          reason: 'Expected at least one video with clickable tags',
        );

        // 3) Categories: display-name filter ("60 fps") + companion tags.
        await tapBottomTab(tester, 'Категории');
        await pumpUntil(
          tester,
          () => find.text('60 FPS').evaluate().isNotEmpty,
          reason: 'Categories grid',
          failOnException: true,
        );
        final catSearch = find.byType(TextField).hitTestable().first;
        await tester.enterText(catSearch, '60 fps');
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('60 FPS'), findsOneWidget);
        await tester.enterText(catSearch, 'amateur');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Amateur').first);
        await pumpUntil(
          tester,
          () =>
              find.byType(TagScreen).evaluate().isNotEmpty &&
              find.byType(VideoCard).evaluate().isNotEmpty,
          reason: 'Amateur category TagScreen',
          failOnException: true,
        );
        await pumpUntil(
          tester,
          () => find
              .descendant(
                of: find.byType(TagScreen),
                matching: find.byType(ActionChip),
              )
              .evaluate()
              .isNotEmpty,
          reason: 'companion additional tags on Amateur category page',
          failOnException: true,
        );
        await tester.tap(
          find
              .descendant(
                of: find.byType(TagScreen),
                matching: find.byType(ActionChip),
              )
              .first,
        );
        await pumpUntil(
          tester,
          () => find.byType(VideoCard).evaluate().isNotEmpty,
          reason: 'combined Amateur + additional tag videos',
          failOnException: true,
        );
        navState.pop();
        await tester.pump(const Duration(milliseconds: 500));

        // Search-only & segmented category + tag directly via client.
        final butchSolo = await client.fetchFilteredVideos(
          filters: CatalogFilters(
            category: 'butch-lesbian',
            tags: const ['solo'],
          ),
        );
        final fistingSolo = await client.fetchFilteredVideos(
          filters: CatalogFilters(
            category: 'fisting-lesbian',
            tags: const ['solo'],
          ),
        );
        expect(butchSolo, isNotEmpty);
        expect(fistingSolo, isNotEmpty);

        // 4) Shorts live playback on ExoPlayer (3 consecutive Shorts via vertical swipe).
        await tapBottomTab(tester, 'Shorts');
        await pumpUntil(
          tester,
          () => find.byType(ShortsScreen).evaluate().isNotEmpty,
          reason: 'ShortsScreen',
          failOnException: true,
        );
        await waitForExoPlayerPlayback(tester, label: 'Short #1');
        for (var s = 2; s <= 3; s++) {
          await tester.fling(
            find.byType(PageView).hitTestable().first,
            const Offset(0, -600),
            1500,
          );
          await tester.pump(const Duration(milliseconds: 800));
          await waitForExoPlayerPlayback(tester, label: 'Short #$s');
        }

        // 5) Search + related pills + Library history check.
        await tapBottomTab(tester, 'Поиск');
        final searchField = find.byType(TextField).hitTestable().first;
        await tester.enterText(searchField, 'solo');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await pumpUntil(
          tester,
          () => find.byType(VideoCard).hitTestable().evaluate().length >= 4,
          reason: 'Search results for solo',
          failOnException: true,
        );
        await pumpUntil(
          tester,
          () => find.byType(ActionChip).hitTestable().evaluate().isNotEmpty,
          reason: 'Related search/tag pills for solo',
          failOnException: true,
        );
        await tapBottomTab(tester, 'Моё');
        await tester.tap(find.textContaining('История'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(VideoCard).hitTestable(), findsWidgets);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
  });
}
