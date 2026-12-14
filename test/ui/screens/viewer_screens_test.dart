import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/screens/creator_screen.dart';
import 'package:prn_hub/src/ui/screens/photo_screens.dart';
import 'package:prn_hub/src/ui/screens/shorts_screen.dart';
import 'package:prn_hub/src/ui/screens/video_screen.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';

import '../../support/fake_client.dart';
import '../../support/fake_video_platform.dart';
import '../../support/test_app.dart';

const _featureVideo = VideoSummary(
  id: 'feature-video',
  title: 'Feature video',
  pageUrl: 'https://rt.pornhub.com/view_video.php?viewkey=feature-video',
  thumbnailUrl: 'https://cdn.example/thumb.jpg',
  duration: '00:30',
  views: 1200,
  rating: 96,
  ratingCount: 20,
  publishDate: '2026-08-16',
  tags: ['fitness', 'solo'],
  categories: ['fitness'],
  performers: [],
  creator: defaultTestCreator,
);

const _secondShort = VideoSummary(
  id: 'feature-short-2',
  title: 'Second short',
  pageUrl: 'https://rt.pornhub.com/view_video.php?viewkey=feature-short-2',
  thumbnailUrl: 'https://cdn.example/short-2.jpg',
  duration: '00:20',
  views: 900,
  rating: 94,
  ratingCount: 15,
  publishDate: '2026-08-15',
  tags: ['fitness'],
  categories: ['fitness'],
  performers: [],
  creator: defaultTestCreator,
);

FakePornhubClient _buildFeatureClient() => FakePornhubClient(
  tags: const ['fitness', 'solo'],
  defaultShorts: const [_featureVideo, _secondShort],
  defaultCreatorVideos: const [_featureVideo],
  defaultCreatorShorts: const [_featureVideo],
  streams: const [
    VideoStream(
      url: 'https://cdn.example/video.m3u8',
      quality: '1080p',
      height: 1080,
      width: 1920,
      format: 'hls',
    ),
  ],
  onRefreshSummary: (_) async => _featureVideo,
  onFetchTaggedVideos:
      ({
        required List<String> tags,
        int page = 1,
        CatalogOrder order = CatalogOrder.featured,
      }) async => page == 1 ? const [_featureVideo] : const [],
);

void main() {
  setUp(() {
    FakeVideoPlayerPlatform.install();
  });

  group('VideoScreen', () {
    testWidgets('video page opens its creator and tag collections', (
      tester,
    ) async {
      final library = await loadEmptyLibrary();
      final client = _buildFeatureClient();
      addTearDown(client.close);

      await pumpTestScreen(
        tester,
        VideoScreen(summary: _featureVideo, client: client, library: library),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text(defaultTestCreator.name), findsOneWidget);
      expect(find.text('Fitness', findRichText: true), findsOneWidget);

      await tester.ensureVisible(find.text(defaultTestCreator.name));
      await tester.pump();
      await tester.tap(find.text(defaultTestCreator.name));
      await tester.pumpAndSettle();
      expect(find.text('Видео 1'), findsOneWidget);

      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('Fitness', findRichText: true));
      await tester.pump();
      final tagInkWell = tester.widget<InkWell>(
        find.byKey(const ValueKey('video-tag-fitness')),
      );
      expect(tagInkWell.onTap, isNotNull);
      tagInkWell.onTap!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('Теги'), findsOneWidget);
      expect(find.text('#fitness'), findsOneWidget);

      await unmountApp(tester);
    });

    testWidgets(
      'uses HTML related videos and renders performers & title cleanly',
      (tester) async {
        final library = await loadEmptyLibrary();
        final client = FakePornhubClient(
          onFetchVideoDetails: (video) async => VideoDetails(
            summary: video.copyWith(title: 'Refreshed Title'),
            streams: defaultTestStreams,
            posterUrl: '',
            description: '',
            creator: null,
            relatedVideos: [createTestVideo(55, title: 'Related From HTML')],
            tags: const ['solo'],
            categories: const ['amateur'],
            performers: const ['Jane Star'],
          ),
          onRefreshSummary: (_) async => throw StateError('webmasters offline'),
        );
        addTearDown(client.close);

        await pumpTestScreen(
          tester,
          VideoScreen(
            summary: createTestVideo(0),
            client: client,
            library: library,
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(client.fetchRelatedCalls, 0);
        expect(find.text('Refreshed Title'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('video-performer-Jane Star')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Related From HTML'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Related From HTML'), findsOneWidget);

        await unmountApp(tester);
      },
    );

    testWidgets(
      'performer chip with profile URL opens CreatorScreen and verified creator shows badge',
      (tester) async {
        final library = await loadEmptyLibrary();
        const verifiedUploader = CreatorSummary(
          name: 'Verified Uploader',
          pageUrl: 'https://rt.pornhub.com/model/verified-uploader',
          kind: 'model',
          verified: true,
        );
        const performerProfile = CreatorSummary(
          name: 'Bonnie Blue',
          pageUrl: 'https://rt.pornhub.com/pornstar/bonnie-blue',
          kind: 'pornstar',
          verified: true,
        );
        final client = FakePornhubClient(
          defaultCreatorProfile: const CreatorProfile(
            creator: performerProfile,
            description: 'Bio',
            avatarUrl: '',
            coverUrl: '',
            videosUrl: 'https://rt.pornhub.com/pornstar/bonnie-blue/videos',
          ),
          onFetchVideoDetails: (video) async => VideoDetails(
            summary: video.copyWith(views: 42000, rating: 92),
            streams: defaultTestStreams,
            posterUrl: '',
            description: '',
            creator: verifiedUploader,
            performers: const ['Bonnie Blue', 'Unnamed Guest'],
            performerProfiles: const [
              performerProfile,
              CreatorSummary(name: 'Unnamed Guest', pageUrl: ''),
            ],
          ),
          onRefreshSummary: (_) async => throw StateError('offline'),
        );
        addTearDown(client.close);

        await pumpTestScreen(
          tester,
          VideoScreen(
            summary: createTestVideo(0, views: 0, rating: 0),
            client: client,
            library: library,
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
        expect(find.textContaining('92%'), findsOneWidget);

        final performerChip = find.byKey(
          const ValueKey('video-performer-Bonnie Blue'),
        );
        await tester.ensureVisible(performerChip);
        await tester.pump();
        final performerInkWell = tester.widget<InkWell>(performerChip);
        expect(performerInkWell.onTap, isNotNull);
        performerInkWell.onTap!();
        await tester.pumpAndSettle();
        expect(find.byType(CreatorScreen), findsOneWidget);
        expect(find.text('Bonnie Blue'), findsWidgets);

        await unmountApp(tester);
      },
    );
  });

  group('CreatorScreen', () {
    testWidgets('creator page exposes videos, photos, and Shorts', (
      tester,
    ) async {
      final library = await loadEmptyLibrary();
      final client = _buildFeatureClient();
      VideoSummary? openedVideo;
      addTearDown(client.close);

      await pumpTestScreen(
        tester,
        CreatorScreen(
          creator: defaultTestCreator,
          client: client,
          library: library,
          onOpenVideo: (_, video) => openedVideo = video,
        ),
        settle: true,
      );

      expect(find.text('Fixture Creator'), findsWidgets);
      expect(find.text('Видео 1'), findsOneWidget);
      expect(find.text('Фото 1'), findsOneWidget);
      expect(find.text('Shorts 1'), findsOneWidget);
      expect(find.text(_featureVideo.title), findsOneWidget);

      await tester.tap(find.text(_featureVideo.title));
      await tester.pump();
      expect(openedVideo?.id, _featureVideo.id);

      await tester.tap(find.text('Фото 1'));
      await tester.pumpAndSettle();
      expect(find.text('Fixture album'), findsOneWidget);

      await tester.tap(find.text('Fixture album'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Открыть фото 1'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Открыть фото 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
    });

    testWidgets(
      'creator screen toggles follow state, renders verified icon, switches sort order, and opens shorts via short details',
      (tester) async {
        final library = await loadEmptyLibrary();
        const verifiedCreator = CreatorSummary(
          name: 'Verified Model',
          pageUrl: 'https://rt.pornhub.com/model/verified-model',
          kind: 'model',
          verified: true,
        );
        final shortVideo = createTestVideo(
          9,
          id: 'creator-short-9',
          title: 'Creator Short 9',
        );
        final client = FakePornhubClient(
          defaultCreatorProfile: const CreatorProfile(
            creator: verifiedCreator,
            description: 'Bio',
            avatarUrl: '',
            coverUrl: '',
            videosUrl: 'https://rt.pornhub.com/model/verified-model/videos',
            shortsUrl: 'https://rt.pornhub.com/model/verified-model#shorties',
          ),
          defaultCreatorVideos: const [_featureVideo],
          defaultCreatorShorts: [shortVideo],
        );
        addTearDown(client.close);

        await pumpTestScreen(
          tester,
          CreatorScreen(
            creator: verifiedCreator,
            client: client,
            library: library,
            onOpenVideo: (_, _) {},
          ),
          settle: true,
        );

        expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
        expect(find.text('Подписаться'), findsOneWidget);
        await tester.tap(find.text('Подписаться'));
        await tester.pumpAndSettle();
        expect(find.text('В подписках'), findsOneWidget);
        expect(library.isFollowingCreator(verifiedCreator.pageUrl), isTrue);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Популярные'));
        await tester.pumpAndSettle();
        expect(client.lastCreatorOrder, CatalogOrder.mostViewed);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Лучшие'));
        await tester.pumpAndSettle();
        expect(client.lastCreatorOrder, CatalogOrder.topRated);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Shorts'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Creator Short 9'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(VideoScreen), findsOneWidget);
        expect(client.shortCalls['creator-short-9'], 1);

        await unmountApp(tester);
      },
    );
  });

  group('ShortsScreen', () {
    testWidgets('Shorts uses a vertical feed with viewer actions', (
      tester,
    ) async {
      final library = await loadEmptyLibrary();
      final client = _buildFeatureClient();
      addTearDown(client.close);

      await pumpTestScreen(
        tester,
        ShortsScreen(client: client, library: library, active: true),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final pageView = tester.widget<PageView>(find.byType(PageView));
      expect(pageView.scrollDirection, Axis.vertical);
      expect(find.text(_featureVideo.title), findsOneWidget);
      expect(find.text(defaultTestCreator.name), findsOneWidget);
      expect(find.byKey(const ValueKey('short-tag-fitness')), findsOneWidget);
      expect(find.byTooltip('Сохранить'), findsOneWidget);
      expect(find.byTooltip('Поделиться'), findsOneWidget);

      final player = tester.widget<NativeVideoPlayer>(
        find.byType(NativeVideoPlayer),
      );
      expect(player.interactionMode, VideoInteractionMode.shorts);
      expect(player.posterUrl, isEmpty);
      expect(find.byType(CachedNetworkImage), findsNothing);
      expect(find.byType(Slider), findsNothing);
      expect(find.byTooltip('Качество видео'), findsNothing);
      expect(
        find.byKey(const ValueKey('shorts-pause-indicator')),
        findsNothing,
      );

      final controller = pageView.controller!;
      await tester.fling(find.byType(PageView), const Offset(0, -600), 1200);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.page, closeTo(1, 0.01));
      expect(find.text(_secondShort.title), findsOneWidget);

      await unmountApp(tester);
    });

    testWidgets('shows a tappable Retry button on Phone errors', (
      tester,
    ) async {
      final library = await loadEmptyLibrary();
      late FakePornhubClient client;
      client = FakePornhubClient(
        onFetchShortDetails: (video) async {
          if (video.id == 'tv-video-0' &&
              client.shortCalls['tv-video-0'] == 1) {
            throw StateError('temp error');
          }
          return client.defaultDetailsFor(video);
        },
      );
      addTearDown(client.close);

      await pumpTestScreen(
        tester,
        ShortsScreen(client: client, library: library, active: true),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Повторить'), findsOneWidget);
      expect(find.textContaining('Нажмите OK'), findsNothing);
      await tester.tap(find.text('Повторить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(client.shortCalls['tv-video-0'], 2);
      expect(find.byType(NativeVideoPlayer), findsOneWidget);

      await unmountApp(tester);
    });

    testWidgets(
      'Shorts displays verified creator badge and merges detail tags with video tags',
      (tester) async {
        final library = await loadEmptyLibrary();
        const verifiedCreator = CreatorSummary(
          name: 'Verified Short Star',
          pageUrl: 'https://rt.pornhub.com/model/verified-short',
          kind: 'model',
          verified: true,
        );
        final shortSeed = createTestVideo(
          0,
          id: 'short-tag-merge',
          tags: const ['initial'],
          creator: verifiedCreator,
        );
        final client = FakePornhubClient(
          defaultShorts: [shortSeed],
          onFetchShortDetails: (video) async => VideoDetails(
            summary: video,
            streams: defaultTestStreams,
            posterUrl: '',
            description: '',
            creator: verifiedCreator,
            tags: const ['from-detail'],
          ),
        );
        addTearDown(client.close);

        await pumpTestScreen(
          tester,
          ShortsScreen(client: client, library: library, active: true),
        );
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
        expect(
          find.byKey(const ValueKey('short-tag-from-detail')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('short-tag-initial')), findsOneWidget);

        await unmountApp(tester);
      },
    );
  });

  group('PhotoViewerScreen', () {
    testWidgets('a pinch-zoomed photo pans instead of changing the page', (
      tester,
    ) async {
      final client = FakePornhubClient();
      addTearDown(client.close);
      await pumpTestScreen(
        tester,
        PhotoViewerScreen(
          client: client,
          initialIndex: 0,
          photos: List.generate(2, createTestPhoto),
        ),
      );

      ScrollPhysics? pagePhysics() =>
          tester.widget<PageView>(find.byType(PageView)).physics;
      expect(pagePhysics(), isNull);

      final center = tester.getCenter(find.byType(InteractiveViewer).first);
      final first = await tester.startGesture(center - const Offset(0, 20));
      final second = await tester.startGesture(
        center + const Offset(0, 20),
        pointer: 2,
      );
      for (var i = 1; i <= 6; i++) {
        await first.moveTo(center - Offset(0, 20.0 + i * 20));
        await second.moveTo(center + Offset(0, 20.0 + i * 20));
        await tester.pump();
      }
      await first.up();
      await second.up();
      await tester.pump(const Duration(milliseconds: 600));

      expect(pagePhysics(), isA<NeverScrollableScrollPhysics>());
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets(
      'photo prefetch errors are contained and details can be retried',
      (tester) async {
        final client = FakePornhubClient(
          onFetchPhotoDetails: (_) async => throw StateError('offline photo'),
        );
        addTearDown(client.close);
        await pumpTestScreen(
          tester,
          PhotoViewerScreen(
            photos: [
              createTestPhoto(0, imageUrl: '', thumbnailUrl: ''),
              createTestPhoto(1, imageUrl: '', thumbnailUrl: ''),
            ],
            initialIndex: 0,
            client: client,
          ),
          television: true,
          wrapInScaffold: true,
        );
        await tester.pump(const Duration(milliseconds: 500));

        expect(client.photoCalls, {'0': 1, '1': 1});
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Повторить').first);
        await tester.pump();
        expect(client.photoCalls['0'], 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('empty photo album has a stable empty view', (tester) async {
      final client = FakePornhubClient();
      addTearDown(client.close);
      await pumpTestScreen(
        tester,
        PhotoViewerScreen(photos: const [], initialIndex: 0, client: client),
        television: true,
        wrapInScaffold: true,
      );
      expect(find.text('Фото не найдены'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
