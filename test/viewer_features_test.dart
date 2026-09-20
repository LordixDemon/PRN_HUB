import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prn_hub/src/core/app_theme.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';
import 'package:prn_hub/src/ui/screens/creator_screen.dart';
import 'package:prn_hub/src/ui/screens/shorts_screen.dart';
import 'package:prn_hub/src/ui/screens/tag_screen.dart';
import 'package:prn_hub/src/ui/screens/video_screen.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('creator page exposes videos, photos, and Shorts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final library = await LocalLibrary.load();
    final client = _FeatureClient();
    VideoSummary? openedVideo;
    addTearDown(() {
      client.close();
      library.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CreatorScreen(
          creator: _creator,
          client: client,
          library: library,
          onOpenVideo: (_, video) => openedVideo = video,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fixture Creator'), findsWidgets);
    expect(find.text('Видео 1'), findsOneWidget);
    expect(find.text('Фото 1'), findsOneWidget);
    expect(find.text('Shorts 1'), findsOneWidget);
    expect(find.text(_video.title), findsOneWidget);

    await tester.tap(find.text(_video.title));
    await tester.pump();
    expect(openedVideo?.id, _video.id);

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

  testWidgets('tag page combines and removes tags without leaving the page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final library = await LocalLibrary.load();
    final client = _FeatureClient();
    VideoSummary? openedVideo;
    addTearDown(() {
      client.close();
      library.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: TagScreen(
          initialTags: const ['fitness'],
          client: client,
          library: library,
          onOpenVideo: (_, video) => openedVideo = video,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('#fitness'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'solo');
    await tester.tap(find.byTooltip('Добавить тег'));
    await tester.pumpAndSettle();

    expect(client.lastTags, ['fitness', 'solo']);
    expect(client.lastTagPrefix, 's');
    expect(find.text('#fitness'), findsOneWidget);
    expect(find.text('#solo'), findsOneWidget);
    expect(find.text(_video.title), findsOneWidget);

    await tester.tap(find.text(_video.title));
    await tester.pump();
    expect(openedVideo?.id, _video.id);

    final fitnessChip = tester.widget<InputChip>(
      find.widgetWithText(InputChip, '#fitness'),
    );
    fitnessChip.onDeleted!();
    await tester.pumpAndSettle();
    expect(client.lastTags, hasLength(1));
  });

  testWidgets('Shorts uses a vertical feed with viewer actions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final library = await LocalLibrary.load();
    final client = _FeatureClient();
    addTearDown(() {
      client.close();
      library.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: ShortsScreen(client: client, library: library, active: true),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.scrollDirection, Axis.vertical);
    expect(find.text(_video.title), findsOneWidget);
    expect(find.text(_creator.name), findsOneWidget);
    expect(find.byKey(const ValueKey('short-tag-fitness')), findsOneWidget);
    expect(find.byTooltip('Сохранить'), findsOneWidget);
    expect(find.byTooltip('Поделиться'), findsOneWidget);
    final player = tester.widget<NativeVideoPlayer>(
      find.byType(NativeVideoPlayer),
    );
    expect(player.interactionMode, VideoInteractionMode.shorts);
    expect(find.byType(Slider), findsNothing);
    expect(find.byTooltip('Качество видео'), findsNothing);
    expect(find.byKey(const ValueKey('shorts-pause-indicator')), findsNothing);

    final controller = pageView.controller!;
    await tester.fling(find.byType(PageView), const Offset(0, -600), 1200);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.page, closeTo(1, 0.01));
    expect(find.text(_secondShort.title), findsOneWidget);
  });

  testWidgets('video page opens its creator and tag collections', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final library = await LocalLibrary.load();
    final client = _FeatureClient();
    addTearDown(() {
      client.close();
      library.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: VideoScreen(summary: _video, client: client, library: library),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text(_creator.name), findsOneWidget);
    expect(find.text('fitness', findRichText: true), findsOneWidget);

    await tester.ensureVisible(find.text(_creator.name));
    await tester.pump();
    await tester.tap(find.text(_creator.name));
    await tester.pumpAndSettle();
    expect(find.text('Видео 1'), findsOneWidget);

    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('fitness', findRichText: true));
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
  });
}

const _creator = CreatorSummary(
  name: 'Fixture Creator',
  pageUrl: 'https://rt.pornhub.com/model/fixture',
  kind: 'model',
);

const _video = VideoSummary(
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
  creator: _creator,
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
  creator: _creator,
);

const _profile = CreatorProfile(
  creator: _creator,
  description: 'Fixture profile',
  avatarUrl: '',
  coverUrl: '',
  videosUrl: 'https://rt.pornhub.com/model/fixture/videos',
  photosUrl: 'https://rt.pornhub.com/model/fixture/photos',
  shortsUrl: 'https://rt.pornhub.com/model/fixture/shorties',
  videoCount: 1,
  photoCount: 1,
  shortsCount: 1,
);

const _album = PhotoAlbumSummary(
  id: 'album',
  title: 'Fixture album',
  pageUrl: 'https://rt.pornhub.com/album/album',
  coverUrl: 'https://cdn.example/album.jpg',
  photoCount: 1,
);

const _photo = PhotoItem(
  id: 'photo',
  title: 'Fixture photo',
  pageUrl: 'https://rt.pornhub.com/photo/photo',
  imageUrl: 'https://cdn.example/photo.jpg',
  thumbnailUrl: 'https://cdn.example/photo-thumb.jpg',
);

class _FeatureClient extends PornhubClient {
  _FeatureClient()
    : super(httpClient: MockClient((_) async => http.Response('{}', 200)));

  List<String> lastTags = const [];
  String lastTagPrefix = '';

  @override
  Future<CreatorProfile> fetchCreatorProfile(CreatorSummary creator) async {
    return _profile;
  }

  @override
  Future<List<VideoSummary>> fetchCreatorVideos(
    CreatorProfile profile, {
    int page = 1,
  }) async => page == 1 ? const [_video] : const [];

  @override
  Future<List<PhotoAlbumSummary>> fetchCreatorPhotoAlbums(
    CreatorProfile profile, {
    int page = 1,
  }) async => page == 1 ? const [_album] : const [];

  @override
  Future<List<VideoSummary>> fetchCreatorShorts(
    CreatorProfile profile, {
    int page = 1,
  }) async => page == 1 ? const [_video] : const [];

  @override
  Future<List<PhotoItem>> fetchAlbumPhotos(
    PhotoAlbumSummary album, {
    int page = 1,
  }) async => page == 1 ? const [_photo] : const [];

  @override
  Future<PhotoItem> fetchPhotoDetails(PhotoItem photo) async => photo;

  @override
  Future<List<String>> fetchTags({String prefix = ''}) async {
    lastTagPrefix = prefix;
    return const ['fitness', 'solo'];
  }

  @override
  Future<List<VideoSummary>> fetchTaggedVideos({
    required List<String> tags,
    int page = 1,
    CatalogOrder order = CatalogOrder.featured,
  }) async {
    lastTags = List.of(tags);
    return page == 1 ? const [_video] : const [];
  }

  @override
  Future<List<VideoSummary>> fetchShorts({int page = 1}) async {
    return page == 1 ? const [_video, _secondShort] : const [];
  }

  @override
  Future<VideoDetails> fetchVideoDetails(VideoSummary summary) async {
    return VideoDetails(
      summary: summary,
      streams: const [
        VideoStream(
          url: 'https://cdn.example/video.m3u8',
          quality: '1080p',
          height: 1080,
          width: 1920,
          format: 'hls',
        ),
      ],
      posterUrl: summary.thumbnailUrl,
      description: '',
      creator: summary.creator,
    );
  }

  @override
  Future<VideoSummary> refreshSummary(String videoId) async => _video;

  @override
  Future<List<VideoSummary>> fetchRelated(VideoSummary summary) async {
    return const [];
  }
}
