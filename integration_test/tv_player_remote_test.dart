// Deterministic Android TV real-decoder integration suite (neutral media only;
// makes no requests to the original site):
//
//   tool/tv_local.sh drive
//   # or:
//   flutter drive --profile -d <device-id> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/tv_player_remote_test.dart
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/app.dart';
import 'package:prn_hub/src/core/native_platform.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/screens/browse_screens.dart';
import 'package:prn_hub/src/ui/screens/creator_screen.dart';
import 'package:prn_hub/src/ui/screens/photo_screens.dart';
import 'package:prn_hub/src/ui/screens/tag_screen.dart';
import 'package:prn_hub/src/ui/screens/video_screen.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';
import 'package:prn_hub/src/ui/widgets/tv_focus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../test/support/fake_client.dart';
import 'support/integration_helpers.dart';

const _tvCreator = CreatorSummary(
  name: 'Тестовый автор',
  pageUrl: 'https://example.com/creator',
);

const _tvAlbum = PhotoAlbumSummary(
  id: 'album',
  title: 'Тестовый альбом',
  pageUrl: 'https://example.com/album',
  coverUrl: '',
  photoCount: 2,
);

bool _surfaceFocused(WidgetTester tester) {
  final player = find.byType(NativeVideoPlayer, skipOffstage: false);
  return player.evaluate().length == 1 &&
      tester.widget<NativeVideoPlayer>(player).focusNode?.hasPrimaryFocus ==
          true;
}

bool _qualityFocused(WidgetTester tester) => tester
    .widget<FilledButton>(
      find.descendant(
        of: find.byTooltip('Качество видео'),
        matching: find.byType(FilledButton),
      ),
    )
    .focusNode!
    .hasPrimaryFocus;

bool _relatedFocused(WidgetTester tester) {
  final grid = find.descendant(
    of: find.byType(VideoScreen),
    matching: find.byType(VideoGridSliver),
  );
  return grid.evaluate().length == 1 &&
      tester.widget<VideoGridSliver>(grid).firstFocusNode?.hasPrimaryFocus ==
          true;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('TV HLS player & remote navigation', () {
    testWidgets(
      'TV remote with native HLS decoding, seeking and quality',
      (tester) async {
        await DeviceProfile.initialize();
        expect(DeviceProfile.isTelevision, isTrue);
        SharedPreferences.setMockInitialValues({});
        final detailsCompleter = Completer<VideoDetails>();
        final client = FakePornhubClient(
          onPlayerHeaders: (_) => const {},
          onFetchVideoDetails: (_) => detailsCompleter.future,
          onFetchRelated: (_) async =>
              List.generate(12, (i) => createTestVideo(100 + i)),
        );
        final library = await LocalLibrary.load();
        addTearDown(() {
          client.close();
          library.dispose();
        });

        await tester.pumpWidget(
          PrnHubApp(
            client: client,
            library: library,
            disposeDependencies: false,
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.text('Загрузка видео…'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(VideoScreen),
            matching: find.byType(CustomScrollView),
          ),
          findsNothing,
        );

        detailsCompleter.complete(
          VideoDetails(
            summary: createTestVideo(0),
            streams: appleSampleHlsStreams,
            posterUrl: '',
            description: 'Проверка пульта на тестовом HLS-потоке.',
            creator: null,
          ),
        );
        await pumpUntil(
          tester,
          () => find.byType(VideoPlayer).evaluate().length == 1,
          timeout: const Duration(seconds: 30),
          reason: 'Native player initialized',
        );
        var controller = tester
            .widget<VideoPlayer>(find.byType(VideoPlayer))
            .controller;
        expect(controller.viewType, VideoViewType.platformView);
        await pumpUntil(
          tester,
          () => controller.value.position > const Duration(seconds: 1),
          timeout: const Duration(seconds: 30),
          reason: 'Native playback advances',
        );
        expect(_surfaceFocused(tester), isTrue);
        debugPrint('TV_TEST native HLS playing; checking seek burst');

        await sendKey(tester, LogicalKeyboardKey.select);
        expect(controller.value.isPlaying, isFalse);
        final beforeSeek = controller.value.position;
        for (var i = 0; i < 6; i++) {
          await tester.sendKeyEvent(
            LogicalKeyboardKey.arrowRight,
            physicalKey: PhysicalKeyboardKey.arrowRight,
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        final expectedPosition = beforeSeek + const Duration(seconds: 60);
        await pumpUntil(
          tester,
          () =>
              !controller.value.isBuffering &&
              (controller.value.position - expectedPosition).abs() <
                  const Duration(seconds: 3),
          timeout: const Duration(seconds: 30),
          reason: 'Burst seeks settle at the final position',
        );
        expect(
          ((await controller.position)! - expectedPosition).abs(),
          lessThan(const Duration(seconds: 3)),
        );
        debugPrint('TV_TEST seek settled at ${await controller.position}');

        await sendKey(tester, LogicalKeyboardKey.select);
        await pumpUntil(
          tester,
          () =>
              controller.value.position >
              expectedPosition + const Duration(seconds: 2),
          timeout: const Duration(seconds: 30),
          reason: 'Playback continues after a seek',
        );

        await sendKey(tester, LogicalKeyboardKey.mediaPause);
        final beforeQuality = controller.value.position;
        final firstController = controller;
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        expect(_qualityFocused(tester), isTrue);
        await tester.pump(const Duration(seconds: 4));
        expect(_qualityFocused(tester), isTrue);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.byType(AlertDialog), findsOneWidget);
        debugPrint('TV_TEST quality menu open after successful native seek');
        await tester.pump(const Duration(seconds: 3));
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        await pumpUntil(
          tester,
          () =>
              find.byType(VideoPlayer).evaluate().length == 1 &&
              tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller !=
                  firstController,
          timeout: const Duration(seconds: 30),
          reason: 'Quality change creates the new native player',
        );
        controller = tester
            .widget<VideoPlayer>(find.byType(VideoPlayer))
            .controller;
        expect(controller.dataSource, appleSampleHlsStreams.first.url);
        expect(controller.value.isPlaying, isFalse);
        await pumpUntil(
          tester,
          () =>
              !controller.value.isBuffering &&
              (controller.value.position - beforeQuality).abs() <
                  const Duration(seconds: 3),
          timeout: const Duration(seconds: 30),
          reason: 'Quality change preserves position',
        );
        expect(
          ((await controller.position)! - beforeQuality).abs(),
          lessThan(const Duration(seconds: 3)),
        );
        expect(_qualityFocused(tester), isTrue);
        await sendKey(tester, LogicalKeyboardKey.select);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
          same(controller),
        );
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        expect(_surfaceFocused(tester), isTrue);
        await sendKey(tester, LogicalKeyboardKey.mediaPlay);
        await pumpUntil(
          tester,
          () =>
              controller.value.position >
              beforeQuality + const Duration(seconds: 2),
          timeout: const Duration(seconds: 30),
          reason: 'New quality plays and remains responsive',
        );

        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(
          tester
              .widget<NativeVideoPlayer>(find.byType(NativeVideoPlayer))
              .fullscreen,
          isFalse,
        );
        expect(
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
          same(controller),
        );
        final afterFullscreen = controller.value.position;
        await pumpUntil(
          tester,
          () =>
              controller.value.position >
              afterFullscreen + const Duration(seconds: 1),
          timeout: const Duration(seconds: 30),
          reason: 'Native video continues after leaving fullscreen',
        );
        expect(controller.value.hasError, isFalse);

        // A second page must not leave a hidden native decoder playing underneath.
        final navigator = Navigator.of(
          tester.element(find.byType(VideoScreen)),
        );
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Center(child: Text('Проверка возврата'))),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(controller.value.isPlaying, isFalse);
        navigator.pop();
        await tester.pump(const Duration(milliseconds: 500));
        final afterReturn = controller.value.position;
        await pumpUntil(
          tester,
          () =>
              controller.value.position >
              afterReturn + const Duration(seconds: 1),
          timeout: const Duration(seconds: 30),
          reason: 'Native playback resumes after the page returns',
        );
        expect(
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
          same(controller),
        );

        // Speed and bookmarking are reachable from the same remote panel.
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        for (var i = 0; i < 3; i++) {
          await sendKey(tester, LogicalKeyboardKey.arrowRight);
        }
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.text('Скорость воспроизведения'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(controller.value.playbackSpeed, 1.25);
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(library.isFavorite('tv-video-0'), isTrue);
        await sendKey(tester, LogicalKeyboardKey.arrowUp);

        final beforeBrowse = controller.value.position;
        const nativeRelated = bool.fromEnvironment('AUDIT_NATIVE_RELATED');
        if (nativeRelated) {
          debugPrint('TV_TEST NATIVE_RELATED_DOWN_READY');
        } else {
          await sendKey(tester, LogicalKeyboardKey.arrowDown);
        }
        await pumpUntil(
          tester,
          () => _relatedFocused(tester),
          timeout: const Duration(seconds: 30),
          reason: 'Down leaves the player for the first recommendation',
        );
        expect(
          tester
              .widget<VideoPlayer>(
                find.byType(VideoPlayer, skipOffstage: false),
              )
              .controller,
          same(controller),
        );
        await pumpUntil(
          tester,
          () =>
              controller.value.position >
              beforeBrowse + const Duration(seconds: 1),
          timeout: const Duration(seconds: 30),
          reason:
              'Native video keeps playing while recommendations are browsed',
        );
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        if (nativeRelated) {
          debugPrint('TV_TEST NATIVE_RELATED_UP_READY');
        } else {
          await sendKey(tester, LogicalKeyboardKey.arrowUp);
        }
        await pumpUntil(
          tester,
          () => _surfaceFocused(tester),
          timeout: const Duration(seconds: 30),
          reason: 'Up returns from the first row to the player',
        );
        expect(
          tester
              .widget<NativeVideoPlayer>(find.byType(NativeVideoPlayer))
              .fullscreen,
          isTrue,
        );
        expect(
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
          same(controller),
        );

        await sendKey(tester, LogicalKeyboardKey.escape);
        await sendKey(tester, LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(VideoScreen), findsNothing);
        expect(library.history.single.video.id, 'tv-video-0');
        expect(library.positionFor('tv-video-0'), greaterThan(0));
        debugPrint(
          'TV_TEST quality, native position, speed, bookmark, route pause, resume and fullscreen passed',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(minutes: 3)),
      skip: const bool.fromEnvironment('AUDIT_UI_ONLY'),
    );

    testWidgets(
      'TV catalog, categories, keyboard, library, Shorts actions and secondary pages',
      (tester) async {
        final client = FakePornhubClient(
          streams: appleSampleHlsStreams,
          description: 'Тест интерфейса Android TV',
          defaultShorts: [
            createTestVideo(0, creator: _tvCreator, tags: const ['nature']),
            createTestVideo(1),
          ],
          defaultAlbums: const [_tvAlbum],
          defaultAlbumPhotos: List.generate(
            2,
            (i) => PhotoItem(
              id: 'photo-$i',
              title: 'Тестовое фото',
              pageUrl: 'https://example.com/photo/$i',
              imageUrl: flutterSampleThumbUrl,
              thumbnailUrl: flutterSampleThumbUrl,
            ),
          ),
          onPlayerHeaders: (_) => const {},
          onFetchVideoDetails: (video) async => VideoDetails(
            summary: video,
            streams: appleSampleHlsStreams,
            posterUrl: '',
            description: 'Тест интерфейса Android TV',
            creator: _tvCreator,
          ),
          onFetchCreatorProfile: (creator) async => CreatorProfile(
            creator: creator,
            description: 'Проверка разделов автора',
            avatarUrl: '',
            coverUrl: '',
            videosUrl: creator.pageUrl,
            photosUrl: 'https://example.com/photos',
            shortsUrl: 'https://example.com/shorts',
            videoCount: 1,
            photoCount: 2,
            shortsCount: 1,
          ),
          onFetchTaggedVideos:
              ({
                required List<String> tags,
                int page = 1,
                CatalogOrder order = CatalogOrder.featured,
              }) async => page == 1 ? [createTestVideo(0)] : const [],
        );
        SharedPreferences.setMockInitialValues({});
        final library = await LocalLibrary.load();
        addTearDown(() {
          client.close();
          library.dispose();
        });
        await library.toggleFavorite(createTestVideo(0));
        await library.recordOpened(createTestVideo(0));
        await library.savePosition('tv-video-0', 20);

        await tester.pumpWidget(
          PrnHubApp(
            client: client,
            library: library,
            television: true,
            disposeDependencies: false,
          ),
        );
        await tester.pump(const Duration(seconds: 1));

        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.byType(CategoriesScreen), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        await pumpUntil(
          tester,
          () => find.byType(TagScreen).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
          reason: 'Category page opens after the remote activates its card',
        );
        await sendKey(tester, LogicalKeyboardKey.escape);
        await sendKey(tester, LogicalKeyboardKey.escape);

        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.byType(SearchScreen), findsOneWidget);
        const nativeInput = bool.fromEnvironment('AUDIT_NATIVE_INPUT');
        if (!nativeInput) tester.testTextInput.register();
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.byType(AlertDialog), findsOneWidget);
        if (nativeInput) {
          debugPrint('TV_TEST NATIVE_INPUT_READY');
        } else {
          await tester.enterText(find.byType(TextField), 'sample');
          await tester.testTextInput.receiveAction(TextInputAction.search);
        }
        await pumpUntil(
          tester,
          () => client.lastQuery == 'sample',
          timeout: const Duration(seconds: 30),
          reason: 'TV keyboard submits the search after its dialog closes',
        );
        expect(client.lastQuery, 'sample');
        if (!nativeInput) tester.testTextInput.unregister();

        await sendKey(tester, LogicalKeyboardKey.escape);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.byType(LibraryScreen), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.text('История 1'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.text('Очистить историю?'), findsOneWidget);
        // Cancel is focused by default: OK must preserve saved data.
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(library.history, hasLength(1));

        await sendKey(tester, LogicalKeyboardKey.escape);
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        await sendKey(tester, LogicalKeyboardKey.select);
        await pumpUntil(
          tester,
          () => find.byType(VideoPlayer).evaluate().length == 1,
          timeout: const Duration(seconds: 30),
          reason: 'Native Shorts initializes',
        );
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        expect(find.text('Действия с Shorts'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        await pumpUntil(
          tester,
          () => find
              .byWidgetPredicate(
                (widget) =>
                    widget is AlertDialog &&
                    widget.title is Text &&
                    (widget.title as Text).data == 'Качество видео',
              )
              .evaluate()
              .isNotEmpty,
          timeout: const Duration(seconds: 30),
          reason: 'Shorts actions closes before the quality dialog opens',
        );
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        await pumpUntil(
          tester,
          () =>
              find.byType(VideoPlayer).evaluate().length == 1 &&
              tester
                      .widget<VideoPlayer>(find.byType(VideoPlayer))
                      .controller
                      .dataSource ==
                  appleSampleHlsStreams.first.url &&
              tester
                  .widget<VideoPlayer>(find.byType(VideoPlayer))
                  .controller
                  .value
                  .isPlaying,
          timeout: const Duration(seconds: 30),
          reason: 'Shorts quality selected',
        );

        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.select);
        await pumpUntil(
          tester,
          () => find.byType(CreatorScreen).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
          reason: 'Shorts opens its creator page',
        );
        await pumpUntil(
          tester,
          () => find.text('Фото 2').evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
          reason: 'Creator sections load',
        );
        await tester.tap(find.text('Фото 2'));
        await pumpUntil(
          tester,
          () => find.text('Тестовый альбом').evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
          reason: 'Creator albums load',
        );
        await tester.tap(find.text('Тестовый альбом'));
        await pumpUntil(
          tester,
          () => find.bySemanticsLabel('Открыть фото 1').evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
          reason: 'Album photos load',
        );
        expect(find.byType(PhotoAlbumScreen), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Открыть фото 1'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(find.text('1 / 2'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        expect(find.text('2 / 2'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.select);
        expect(find.byTooltip('Обычный масштаб'), findsOneWidget);
        for (var i = 0; i < 3; i++) {
          await sendKey(tester, LogicalKeyboardKey.escape);
        }
        await pumpUntil(
          tester,
          () => find.byType(VideoPlayer).evaluate().length == 1,
          timeout: const Duration(seconds: 30),
          reason: 'Shorts resumes after creator page',
        );

        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        for (var i = 0; i < 4; i++) {
          await sendKey(tester, LogicalKeyboardKey.arrowDown);
        }
        await sendKey(tester, LogicalKeyboardKey.select);
        await pumpUntil(
          tester,
          () => find.byType(TagScreen).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
          reason: 'Shorts opens its tag page',
        );
        expect(
          find.descendant(
            of: find.byType(TagScreen),
            matching: find.text('#nature'),
          ),
          findsOneWidget,
        );
        await sendKey(tester, LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find.byType(VideoPlayer).evaluate().length == 1,
          timeout: const Duration(seconds: 30),
          reason: 'Shorts resumes after tag page',
        );
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester.widget<PageView>(find.byType(PageView)).controller!.page,
          1,
        );
        debugPrint(
          'TV_TEST catalog, category, search, history, Shorts quality, creator, album, photo zoom and tags passed',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });

  group('TV catalog filters, batch tags & keyboard', () {
    testWidgets(
      'TV category, batch tags, suggestions, sorting, removal and back',
      (tester) async {
        await DeviceProfile.initialize();
        expect(DeviceProfile.isTelevision, isTrue);
        SharedPreferences.setMockInitialValues({});

        List<VideoSummary> samplePage(int page) => page > 2
            ? const []
            : List.generate(
                24,
                (i) => createTestVideo(
                  (page - 1) * 24 + i,
                  thumbnailUrl: flutterSampleThumbUrl,
                ),
              );

        final client = FakePornhubClient(
          tags: const ['nature', 'music', 'travel'],
          onFetchVideos:
              ({
                int page = 1,
                String? category,
                String? query,
                CatalogOrder order = CatalogOrder.featured,
                String? period,
              }) async => samplePage(page),
          onFetchFilteredVideos: ({required filters, int page = 1}) async =>
              samplePage(page),
        );
        final library = await LocalLibrary.load();
        addTearDown(() {
          client.close();
          library.dispose();
        });

        await tester.pumpWidget(
          PrnHubApp(
            client: client,
            library: library,
            disposeDependencies: false,
          ),
        );
        await tester.pump(const Duration(seconds: 1));

        // Enter a category using only the remote from the main menu.
        await sendKey(
          tester,
          LogicalKeyboardKey.arrowDown,
          settle: const Duration(milliseconds: 200),
        );
        await sendKey(
          tester,
          LogicalKeyboardKey.select,
          settle: const Duration(milliseconds: 200),
        );
        expect(find.byType(CategoriesScreen), findsOneWidget);
        await sendKey(
          tester,
          LogicalKeyboardKey.arrowDown,
          settle: const Duration(milliseconds: 200),
        );
        await sendKey(
          tester,
          LogicalKeyboardKey.select,
          settle: const Duration(milliseconds: 200),
        );
        await pumpUntil(
          tester,
          () => find.byType(TagScreen).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 10),
          step: const Duration(milliseconds: 100),
          reason: 'The remote opens the combined category page',
        );
        final initialCategory = client.filterRequests.last.filters.category;
        expect(initialCategory, isNotNull);
        expect(client.filterRequests.last.filters.tags, isEmpty);

        final entry = tester.widget<TvTextEntry>(
          find.descendant(
            of: find.byType(TagScreen),
            matching: find.byType(TvTextEntry),
          ),
        );
        tester.testTextInput.register();
        entry.focusNode!.requestFocus();
        await tester.pump();
        final before = client.filterRequests.length;
        await sendKey(
          tester,
          LogicalKeyboardKey.select,
          settle: const Duration(milliseconds: 200),
        );
        await tester.enterText(find.byType(TextField), '#nature, music');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await pumpUntil(
          tester,
          () => find.byType(AlertDialog).evaluate().isEmpty,
          timeout: const Duration(seconds: 10),
          step: const Duration(milliseconds: 100),
          reason:
              'The keyboard closes and applies the submitted tags in one step',
        );
        expect(client.filterRequests.length, before + 1);
        expect(client.filterRequests.last.filters.tags, ['nature', 'music']);
        expect(client.filterRequests.last.filters.category, initialCategory);
        expect(entry.controller.text, isEmpty);
        expect(entry.focusNode!.hasPrimaryFocus, isTrue);

        // Suggestions appear inside the TV keyboard dialog and apply on OK.
        await sendKey(
          tester,
          LogicalKeyboardKey.select,
          settle: const Duration(milliseconds: 200),
        );
        await tester.enterText(find.byType(TextField), 'tra');
        await tester.pump(const Duration(milliseconds: 500));
        final suggestion = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ActionChip, 'travel'),
        );
        expect(suggestion, findsOneWidget);
        await activateFocused(tester, suggestion);
        await pumpUntil(
          tester,
          () => find.byType(AlertDialog).evaluate().isEmpty,
          timeout: const Duration(seconds: 10),
          step: const Duration(milliseconds: 100),
          reason: 'Selecting a suggestion closes the keyboard dialog',
        );
        expect(client.filterRequests.last.filters.tags, [
          'nature',
          'music',
          'travel',
        ]);
        expect(entry.focusNode!.hasPrimaryFocus, isTrue);
        tester.testTextInput.unregister();

        await activateFocused(tester, find.text('Новое'));
        expect(client.filterRequests.last.filters.order, CatalogOrder.newest);
        expect(client.filterRequests.last.page, 1);
        await tester.pump(const Duration(milliseconds: 300));
        debugPrint('TV_CATALOG_FILTERS_READY');
        await tester.pump(const Duration(seconds: 2));

        await activateFocused(tester, find.text('#nature'));
        expect(client.filterRequests.last.filters.tags, ['music', 'travel']);
        expect(client.filterRequests.last.filters.category, initialCategory);
        expect(entry.focusNode!.hasPrimaryFocus, isTrue);

        await activateFocused(tester, find.text('Изменить категорию'));
        await pumpUntil(
          tester,
          () => find.text('Все категории').evaluate().isNotEmpty,
          timeout: const Duration(seconds: 10),
          step: const Duration(milliseconds: 100),
          reason: 'The category picker loads',
        );
        for (var i = 0; i < 4; i++) {
          await sendKey(
            tester,
            LogicalKeyboardKey.arrowDown,
            settle: const Duration(milliseconds: 200),
          );
        }
        expect(find.text('Музыка'), findsOneWidget);
        await sendKey(
          tester,
          LogicalKeyboardKey.select,
          settle: const Duration(milliseconds: 200),
        );
        expect(client.filterRequests.last.filters.category, 'Музыка');
        expect(client.filterRequests.last.filters.tags, ['music', 'travel']);
        expect(client.filterRequests.last.filters.order, CatalogOrder.newest);

        await activateFocused(tester, find.text('Категория: Музыка'));
        expect(client.filterRequests.last.filters.category, isNull);
        expect(client.filterRequests.last.filters.tags, ['music', 'travel']);

        final reset = find.byTooltip('Сбросить фильтры');
        await tester.ensureVisible(reset);
        final icon = find.descendant(of: reset, matching: find.byType(Icon));
        Focus.of(tester.element(icon)).requestFocus();
        await tester.pump(const Duration(milliseconds: 200));
        final beforeClear = client.filterRequests.length;
        await sendKey(
          tester,
          LogicalKeyboardKey.select,
          settle: const Duration(milliseconds: 200),
        );
        expect(client.filterRequests.length, beforeClear);
        expect(find.text('Выберите категорию или теги'), findsOneWidget);

        await sendKey(
          tester,
          LogicalKeyboardKey.escape,
          settle: const Duration(milliseconds: 200),
        );
        await pumpUntil(
          tester,
          () => find.byType(TagScreen).evaluate().isEmpty,
          timeout: const Duration(seconds: 10),
          step: const Duration(milliseconds: 100),
          reason:
              'Back finishes the route transition to the category directory',
        );
        expect(find.byType(CategoriesScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        debugPrint('TV_CATALOG_FILTERS_PASSED');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  group('TV focus card previews', () {
    testWidgets(
      'TV focus previews decode silently and stop on remote navigation',
      (tester) async {
        await DeviceProfile.initialize();
        expect(DeviceProfile.isTelevision, isTrue);
        SharedPreferences.setMockInitialValues({});
        final client = FakePornhubClient(
          onFetchVideos:
              ({
                int page = 1,
                String? category,
                String? query,
                CatalogOrder order = CatalogOrder.featured,
                String? period,
              }) async => page > 1
              ? const []
              : List.generate(
                  12,
                  (index) => createTestVideo(
                    index,
                    previewUrl: flutterSamplePreviewUrl,
                    thumbnailUrl: flutterSampleThumbUrl,
                  ),
                ),
        );
        final library = await LocalLibrary.load();
        addTearDown(() {
          client.close();
          library.dispose();
        });

        await tester.pumpWidget(
          PrnHubApp(
            client: client,
            library: library,
            disposeDependencies: false,
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        expect(find.byType(VideoPlayer), findsNothing);

        await sendKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          settle: const Duration(milliseconds: 100),
        );
        for (var i = 0; i < 4 && focusedVideoCardId() == null; i++) {
          await sendKey(
            tester,
            LogicalKeyboardKey.arrowDown,
            settle: const Duration(milliseconds: 100),
          );
        }
        final firstId = focusedVideoCardId();
        expect(firstId, isNotNull);

        final first = await waitForPlayingController(tester);
        expect(first.value.volume, 0);
        expect(first.value.isLooping, isTrue);
        expect(first.value.preventsDisplaySleepDuringVideoPlayback, isFalse);
        final position = first.value.position;
        debugPrint('TV_PREVIEW_NATIVE_READY');

        await tester.pump(const Duration(seconds: 2));
        expect(first.value.position, isNot(position));
        expect(focusedVideoCardId(), firstId);

        await sendKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          settle: const Duration(milliseconds: 100),
        );
        expect(first.value.isPlaying, isFalse);
        expect(focusedVideoCardId(), isNot(firstId));

        final second = await waitForPlayingController(tester);
        expect(identical(first, second), isFalse);
        expect(second.value.volume, 0);
        expect(find.byType(VideoPlayer), findsOneWidget);

        await sendKey(
          tester,
          LogicalKeyboardKey.escape,
          settle: const Duration(milliseconds: 100),
        );
        expect(focusedVideoCardId(), isNull);
        expect(second.value.isPlaying, isFalse);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(VideoPlayer), findsNothing);
        expect(tester.takeException(), isNull);
        debugPrint('TV_PREVIEW_NATIVE_PASSED');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
