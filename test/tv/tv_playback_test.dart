import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/screens/photo_screens.dart';
import 'package:prn_hub/src/ui/screens/shorts_screen.dart';
import 'package:prn_hub/src/ui/screens/video_screen.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../support/fake_client.dart';
import '../support/fake_video_platform.dart';
import '../support/test_app.dart';

void main() {
  late FakeVideoPlayerPlatform platform;

  setUp(() {
    platform = FakeVideoPlayerPlatform.install();
  });

  group('TV Video Player', () {
    testWidgets(
      'delayed TV startup has no mobile page and controls retain focus through quality changes',
      (tester) async {
        final detailsCompleter = Completer<VideoDetails>();
        final client = FakePornhubClient(
          onFetchVideoDetails: (_) => detailsCompleter.future,
        );
        addTearDown(client.close);

        await pumpPrnHubApp(
          tester,
          client: client,
          television: true,
          surfaceSize: const Size(960, 540),
        );

        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        await tester.pump(const Duration(seconds: 1));

        final screen = find.byType(VideoScreen);
        expect(screen, findsOneWidget);
        expect(find.text('Загрузка видео…'), findsOneWidget);
        expect(
          find.descendant(of: screen, matching: find.byType(CustomScrollView)),
          findsNothing,
        );
        expect(
          find.descendant(of: screen, matching: find.byType(SliverAppBar)),
          findsNothing,
        );

        detailsCompleter.complete(
          VideoDetails(
            summary: createTestVideo(0),
            streams: defaultTestStreams,
            posterUrl: '',
            description: '',
            creator: null,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video surface');
        expect(
          tester
              .widget<VideoPlayer>(find.byType(VideoPlayer))
              .controller
              .viewType,
          VideoViewType.platformView,
        );

        final firstId = platform.latestId;
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        expect(platform.playing[firstId], isFalse);

        // Switching quality near the end must preserve position, rather than restart.
        await tester
            .widget<VideoPlayer>(find.byType(VideoPlayer))
            .controller
            .seekTo(const Duration(seconds: 115));
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowUp);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video quality');
        await tester.pump(const Duration(seconds: 5));
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video quality');

        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        expect(find.byType(AlertDialog), findsOneWidget);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        await tester.pumpAndSettle();

        expect(platform.latestId, firstId + 1);
        expect(
          platform.positions[platform.latestId],
          const Duration(seconds: 115),
        );
        expect(platform.playing[platform.latestId], isFalse);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video quality');

        // The selected quality can be confirmed again without rebuilding the decoder.
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(platform.latestId, firstId + 1);

        await sendRemoteKey(tester, LogicalKeyboardKey.arrowUp);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video surface');
        await sendRemoteKey(tester, LogicalKeyboardKey.mediaPlay);
        expect(platform.playing[platform.latestId], isTrue);

        // ExoPlayer reports isPlaying=false while a seek is buffering. Changing
        // quality during that interval must retain the user's intent to play.
        platform.events[platform.latestId]!
          ..add(VideoEvent(eventType: VideoEventType.bufferingStart))
          ..add(
            VideoEvent(
              eventType: VideoEventType.isPlayingStateUpdate,
              isPlaying: false,
            ),
          );
        await tester.pump();
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowUp);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowUp);
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(platform.latestId, firstId + 2);
        expect(platform.playing[platform.latestId], isTrue);

        await sendRemoteKey(tester, LogicalKeyboardKey.escape);
        expect(
          tester
              .widget<NativeVideoPlayer>(find.byType(NativeVideoPlayer))
              .fullscreen,
          isFalse,
        );
        expect(
          platform.latestId,
          firstId + 2,
          reason: 'Fullscreen must preserve the video controller',
        );

        await unmountApp(tester);
        expect(tester.takeException(), isNull);
      },
    );

    for (final mode in VideoInteractionMode.values) {
      testWidgets('remote pause during delayed $mode startup is respected', (
        tester,
      ) async {
        final gate = Completer<void>();
        final delayed = FakeVideoPlayerPlatform.install(
          initializationGate: gate,
        );

        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            streams: defaultTestStreams,
            posterUrl: '',
            headers: const {},
            initialPosition: Duration.zero,
            onPositionChanged: (_) {},
            onFullscreenChanged: (_, _) {},
            fullscreen: true,
            autofocus: true,
            interactionMode: mode,
          ),
          television: true,
          wrapInScaffold: true,
        );

        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.select,
          settleDelay: const Duration(milliseconds: 300),
        );
        gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(delayed.playing[delayed.latestId], isFalse);

        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.select,
          settleDelay: const Duration(milliseconds: 300),
        );
        expect(delayed.playing[delayed.latestId], isTrue);

        await unmountApp(tester);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'down opens related cards, up restores the same player, OK replaces the video',
      (tester) async {
        final relatedCompleter = Completer<List<VideoSummary>>()
          ..complete(List.generate(12, (i) => createTestVideo(100 + i)));
        final client = FakePornhubClient(
          onFetchRelated: (_) => relatedCompleter.future,
        );
        addTearDown(client.close);

        await pumpPrnHubApp(
          tester,
          client: client,
          television: true,
          surfaceSize: const Size(960, 540),
        );

        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        await tester.pumpAndSettle();

        final controller = tester
            .widget<VideoPlayer>(find.byType(VideoPlayer))
            .controller;
        final playerId = platform.latestId;

        await sendRemoteKey(tester, LogicalKeyboardKey.mediaPause);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(find.text('Похожие видео'), findsOneWidget);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'First related video',
        );
        expect(
          tester
              .widget<NativeVideoPlayer>(
                find.byType(NativeVideoPlayer, skipOffstage: false),
              )
              .fullscreen,
          isFalse,
        );
        expect(
          tester
              .widget<VideoPlayer>(
                find.byType(VideoPlayer, skipOffstage: false),
              )
              .controller,
          same(controller),
        );
        expect(platform.latestId, playerId);
        expect(platform.playing[playerId], isFalse);

        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowUp);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video surface');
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

        await sendRemoteKey(tester, LogicalKeyboardKey.mediaPlay);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowUp);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'First related video',
        );

        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        final chosen = FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<VideoCard>()!
            .video;
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        expect(
          platform.playing[playerId],
          isFalse,
          reason:
              'Replacement must pause the old video before its route transition ends',
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<VideoScreen>(find.byType(VideoScreen)).summary.id,
          chosen.id,
        );
        expect(platform.playing[playerId], isFalse);
        expect(platform.latestId, playerId + 1);

        await unmountApp(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'down while recommendations load leaves an accessible return action',
      (tester) async {
        final relatedCompleter = Completer<List<VideoSummary>>();
        final client = FakePornhubClient(
          onFetchRelated: (_) => relatedCompleter.future,
        );
        addTearDown(client.close);

        await pumpPrnHubApp(
          tester,
          client: client,
          television: true,
          surfaceSize: const Size(960, 540),
        );

        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        await tester.pumpAndSettle();

        await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'Return to video',
        );

        relatedCompleter.complete(const []);
        await tester.pump();
        expect(find.text('Похожие видео не найдены.'), findsOneWidget);

        await sendRemoteKey(tester, LogicalKeyboardKey.select);
        expect(
          tester
              .widget<NativeVideoPlayer>(find.byType(NativeVideoPlayer))
              .fullscreen,
          isTrue,
        );
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video surface');

        await unmountApp(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('remote playback, bounded seek, menus, and hidden focus', (
      tester,
    ) async {
      await pumpTestScreen(
        tester,
        NativeVideoPlayer(
          streams: defaultTestStreams,
          posterUrl: '',
          headers: const {},
          initialPosition: const Duration(seconds: 12),
          onPositionChanged: (_) {},
          onFullscreenChanged: (_, _) {},
          fullscreen: true,
        ),
        television: true,
        wrapInScaffold: true,
        surfaceSize: const Size(960, 540),
      );
      await tester.pump(const Duration(milliseconds: 500));

      final id = platform.latestId;
      expect(platform.playing[id], isTrue);
      await sendRemoteKey(tester, LogicalKeyboardKey.select);
      expect(platform.playing[id], isFalse);
      await sendRemoteKey(tester, LogicalKeyboardKey.arrowLeft);
      expect(platform.positions[id], const Duration(seconds: 2));
      await sendRemoteKey(tester, LogicalKeyboardKey.arrowLeft);
      expect(platform.positions[id], Duration.zero);
      await sendRemoteKey(tester, LogicalKeyboardKey.mediaFastForward);
      expect(platform.positions[id], const Duration(seconds: 10));
      await sendRemoteKey(tester, LogicalKeyboardKey.mediaPlay);
      expect(platform.playing[id], isTrue);

      await sendRemoteKey(tester, LogicalKeyboardKey.arrowUp);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'Video play/pause',
      );
      await tester.pump(const Duration(seconds: 4));
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'Video play/pause',
      );
      await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video surface');
      expect(find.byTooltip('Картинка в картинке'), findsNothing);

      await sendRemoteKey(tester, LogicalKeyboardKey.mediaPause);
      expect(platform.playing[id], isFalse);
      expect(tester.takeException(), isNull);
      await unmountApp(tester);
    });

    testWidgets('TV player bookmark control toggles favorites from the panel', (
      tester,
    ) async {
      final library = await loadEmptyLibrary();
      await pumpTestScreen(
        tester,
        NativeVideoPlayer(
          streams: defaultTestStreams,
          posterUrl: '',
          headers: const {},
          initialPosition: Duration.zero,
          onPositionChanged: (_) {},
          onFullscreenChanged: (_, _) {},
          fullscreen: true,
          favoriteListenable: library,
          isFavorite: () => library.isFavorite('tv-video-0'),
          onFavoritePressed: () => library.toggleFavorite(createTestVideo(0)),
        ),
        television: true,
        wrapInScaffold: true,
        surfaceSize: const Size(960, 540),
      );
      await tester.pump(const Duration(milliseconds: 500));

      await sendRemoteKey(tester, LogicalKeyboardKey.arrowUp);
      // play → forward → quality → speed → favorite
      for (var i = 0; i < 4; i++) {
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video favorite');
      expect(library.isFavorite('tv-video-0'), isFalse);

      await sendRemoteKey(tester, LogicalKeyboardKey.select);
      expect(library.isFavorite('tv-video-0'), isTrue);
      await sendRemoteKey(tester, LogicalKeyboardKey.select);
      expect(library.isFavorite('tv-video-0'), isFalse);
      expect(tester.takeException(), isNull);
      await unmountApp(tester);
    });
  });

  group('TV Shorts & Photos', () {
    testWidgets('Shorts retains remote focus when moving between videos', (
      tester,
    ) async {
      await pumpPrnHubApp(
        tester,
        television: true,
        surfaceSize: const Size(960, 540),
      );

      await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
      await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
      await sendRemoteKey(tester, LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ShortsScreen), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video surface');
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<NeverScrollableScrollPhysics>(),
      );
      expect(
        tester
            .widget<VideoPlayer>(find.byType(VideoPlayer))
            .controller
            .viewType,
        VideoViewType.platformView,
      );

      await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Действия с Shorts'), findsOneWidget);
      await sendRemoteKey(tester, LogicalKeyboardKey.select);
      expect(find.text('Действия с Shorts'), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video surface');

      await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        1,
      );
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Video surface');

      await sendRemoteKey(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        2,
      );

      await sendRemoteKey(tester, LogicalKeyboardKey.escape);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'TV menu 2');
      await unmountApp(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('failed Shorts keeps remote navigation and retry available', (
      tester,
    ) async {
      late FakePornhubClient client;
      client = FakePornhubClient(
        onFetchShortDetails: (video) async {
          if (video.id == 'tv-video-0' &&
              client.shortCalls['tv-video-0'] == 1) {
            throw StateError('offline short');
          }
          return client.defaultDetailsFor(video);
        },
      );
      final library = await loadEmptyLibrary();
      final focus = FocusNode(debugLabel: 'Short test surface');
      addTearDown(() {
        client.close();
        focus.dispose();
      });

      await pumpTestScreen(
        tester,
        ShortsScreen(
          client: client,
          library: library,
          active: true,
          playerFocusNode: focus,
        ),
        television: true,
        wrapInScaffold: true,
      );
      await tester.pump(const Duration(milliseconds: 500));
      focus.requestFocus();
      await tester.pump();
      expect(tester.takeException(), isNull);

      await sendRemoteKey(
        tester,
        LogicalKeyboardKey.select,
        settleDelay: const Duration(milliseconds: 300),
      );
      expect(client.shortCalls['tv-video-0'], 2);
      expect(find.byType(NativeVideoPlayer), findsOneWidget);

      await sendRemoteKey(
        tester,
        LogicalKeyboardKey.arrowDown,
        settleDelay: const Duration(milliseconds: 300),
      );
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        1,
      );
      expect(focus.hasPrimaryFocus, isTrue);

      await unmountApp(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'photo viewer changes pages with left/right and respects bounds',
      (tester) async {
        final client = FakePornhubClient();
        addTearDown(client.close);
        await pumpTestScreen(
          tester,
          PhotoViewerScreen(
            client: client,
            initialIndex: 0,
            photos: List.generate(2, createTestPhoto),
          ),
          television: true,
        );

        await sendRemoteKey(tester, LogicalKeyboardKey.arrowLeft);
        expect(find.text('1 / 2'), findsOneWidget);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        expect(find.text('2 / 2'), findsOneWidget);
        await sendRemoteKey(tester, LogicalKeyboardKey.arrowRight);
        expect(find.text('2 / 2'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a single photo retains focus at the bounds and zooms with OK',
      (tester) async {
        final client = FakePornhubClient(
          onFetchPhotoDetails: (_) async => throw StateError('offline photo'),
        );
        addTearDown(client.close);
        await pumpTestScreen(
          tester,
          PhotoViewerScreen(
            photos: [createTestPhoto(0, imageUrl: '', thumbnailUrl: '')],
            initialIndex: 20,
            client: client,
          ),
          television: true,
          wrapInScaffold: true,
        );

        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          settleDelay: const Duration(milliseconds: 300),
        );
        expect(find.text('1 / 1'), findsOneWidget);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Photo surface');

        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.select,
          settleDelay: const Duration(milliseconds: 300),
        );
        expect(find.byTooltip('Обычный масштаб'), findsOneWidget);

        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          settleDelay: const Duration(milliseconds: 300),
        );
        expect(find.text('1 / 1'), findsOneWidget);

        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.select,
          settleDelay: const Duration(milliseconds: 300),
        );
        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.arrowUp,
          settleDelay: const Duration(milliseconds: 300),
        );
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Photo back');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
