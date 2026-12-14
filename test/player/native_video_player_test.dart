import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/core/native_platform.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../support/fake_client.dart';
import '../support/fake_video_platform.dart';
import '../support/test_app.dart';

Widget _defaultPlayer({
  List<VideoStream> streams = defaultTestStreams,
  Future<List<VideoStream>> Function()? onRefreshStreams,
}) => NativeVideoPlayer(
  streams: streams,
  posterUrl: '',
  headers: const {},
  initialPosition: Duration.zero,
  onPositionChanged: (_) {},
  onFullscreenChanged: (_, _) {},
  fullscreen: true,
  onRefreshStreams: onRefreshStreams,
);

void main() {
  late FakeVideoPlayerPlatform platform;

  setUp(() {
    platform = FakeVideoPlayerPlatform.install();
  });

  group('Presentation & Lifecycle', () {
    testWidgets(
      'Shorts omits preview poster and renders VideoPlayer unwrapped (platformView on TV, textureView on phone)',
      (tester) async {
        final gate = Completer<void>();
        final gatedPlatform = FakeVideoPlayerPlatform.install(
          initializationGate: gate,
        );
        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            streams: const [
              VideoStream(
                url: 'https://example.com/short.m3u8',
                quality: '1080p',
                height: 1920,
                width: 1080,
                format: 'hls',
              ),
            ],
            posterUrl: 'https://example.com/poster.jpg',
            headers: const {},
            initialPosition: Duration.zero,
            onPositionChanged: (_) {},
            onFullscreenChanged: (_, _) {},
            fill: true,
            interactionMode: VideoInteractionMode.shorts,
          ),
          television: true,
          surfaceSize: const Size(960, 540),
          wrapInScaffold: true,
        );
        await tester.pump();

        // No poster preview while loading Shorts.
        expect(find.byType(CachedNetworkImage), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final video = find.byType(VideoPlayer);
        expect(video, findsOneWidget);
        expect(find.byType(CachedNetworkImage), findsNothing);
        expect(
          find.ancestor(of: video, matching: find.byType(AnimatedOpacity)),
          findsNothing,
        );
        expect(
          tester.widget<VideoPlayer>(video).controller.viewType,
          VideoViewType.platformView,
        );
        expect(gatedPlatform.playing[gatedPlatform.latestId], isTrue);
        expect(gatedPlatform.looping[gatedPlatform.latestId], isTrue);

        await unmountApp(tester);
      },
    );

    testWidgets(
      'standard video shows poster while loading and mounts VideoPlayer unwrapped once ready',
      (tester) async {
        final gate = Completer<void>();
        FakeVideoPlayerPlatform.install(initializationGate: gate);
        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            streams: defaultTestStreams,
            posterUrl: 'https://example.com/poster.jpg',
            headers: const {},
            initialPosition: Duration.zero,
            onPositionChanged: (_) {},
            onFullscreenChanged: (_, _) {},
            fullscreen: true,
          ),
          surfaceSize: const Size(411, 731),
          wrapInScaffold: true,
        );
        await tester.pump();

        expect(find.byType(CachedNetworkImage), findsOneWidget);
        expect(find.byType(VideoPlayer), findsNothing);

        gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final video = find.byType(VideoPlayer);
        expect(video, findsOneWidget);
        expect(find.byType(CachedNetworkImage), findsNothing);
        expect(
          find.ancestor(of: video, matching: find.byType(AnimatedOpacity)),
          findsNothing,
        );
        expect(
          tester.widget<VideoPlayer>(video).controller.viewType,
          VideoViewType.textureView,
        );

        await unmountApp(tester);
      },
    );

    testWidgets(
      'skipIntroDuration seeks past intro on start and loop without breaking resume or short clips',
      (tester) async {
        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            streams: defaultTestStreams,
            posterUrl: '',
            headers: const {},
            initialPosition: Duration.zero,
            skipIntroDuration: shortsIntroSkipDuration,
            onPositionChanged: (_) {},
            onFullscreenChanged: (_, _) {},
            fill: true,
            interactionMode: VideoInteractionMode.shorts,
          ),
          wrapInScaffold: true,
        );
        await tester.pump(const Duration(milliseconds: 50));

        final id = platform.latestId;
        expect(platform.positions[id], shortsIntroSkipDuration);
        expect(platform.playing[id], isTrue);
        expect(platform.looping[id], isNot(isTrue));

        // When the Short finishes, it loops back past the intro (not to 0:00).
        platform.events[id]!.add(
          VideoEvent(eventType: VideoEventType.completed),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(platform.positions[id], shortsIntroSkipDuration);
        expect(platform.playing[id], isTrue);
        await unmountApp(tester);

        // Saved resume position past intro is preserved.
        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            streams: defaultTestStreams,
            posterUrl: '',
            headers: const {},
            initialPosition: const Duration(seconds: 42),
            skipIntroDuration: shortsIntroSkipDuration,
            onPositionChanged: (_) {},
            onFullscreenChanged: (_, _) {},
            fill: true,
            interactionMode: VideoInteractionMode.shorts,
          ),
          wrapInScaffold: true,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          platform.positions[platform.latestId],
          const Duration(seconds: 42),
        );
        await unmountApp(tester);

        // Very short clips do not skip past the video.
        final shortClipPlatform = FakeVideoPlayerPlatform.install(
          defaultDuration: const Duration(seconds: 5),
        );
        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            streams: defaultTestStreams,
            posterUrl: '',
            headers: const {},
            initialPosition: Duration.zero,
            skipIntroDuration: shortsIntroSkipDuration,
            onPositionChanged: (_) {},
            onFullscreenChanged: (_, _) {},
            fill: true,
            interactionMode: VideoInteractionMode.shorts,
          ),
          wrapInScaffold: true,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          shortClipPlatform.positions[shortClipPlatform.latestId],
          Duration.zero,
        );
        await unmountApp(tester);
      },
    );

    testWidgets(
      'next player waits for outgoing controller disposal before creating a new decoder',
      (tester) async {
        final disposeGate = Completer<void>();
        addTearDown(() {
          if (!disposeGate.isCompleted) disposeGate.complete();
        });
        final gatedPlatform = FakeVideoPlayerPlatform.install(
          disposeGate: disposeGate,
        );

        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            key: const ValueKey('short-a'),
            streams: defaultTestStreams,
            posterUrl: '',
            headers: const {},
            initialPosition: Duration.zero,
            onPositionChanged: (_) {},
            onFullscreenChanged: (_, _) {},
            fill: true,
            interactionMode: VideoInteractionMode.shorts,
          ),
          television: true,
          wrapInScaffold: true,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(gatedPlatform.created, hasLength(1));

        // Mount a replacement player while the first player's dispose is still pending.
        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            key: const ValueKey('short-b'),
            streams: defaultTestStreams,
            posterUrl: '',
            headers: const {},
            initialPosition: Duration.zero,
            onPositionChanged: (_) {},
            onFullscreenChanged: (_, _) {},
            fill: true,
            interactionMode: VideoInteractionMode.shorts,
          ),
          television: true,
          wrapInScaffold: true,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          gatedPlatform.created,
          hasLength(1),
          reason:
              'Must not allocate second decoder until first finishes disposing',
        );

        disposeGate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(gatedPlatform.disposed, [1]);
        expect(gatedPlatform.created, hasLength(2));

        await unmountApp(tester);
      },
    );

    testWidgets(
      'covered player pauses and returns with the original playback intent',
      (tester) async {
        final observer = RouteObserver<PageRoute<dynamic>>();
        await pumpTestScreen(
          tester,
          _defaultPlayer(),
          television: true,
          wrapInScaffold: true,
          playbackObserver: observer,
        );
        await tester.pump(const Duration(milliseconds: 500));
        final id = platform.latestId;
        expect(platform.playing[id], isTrue);

        final navigator = Navigator.of(
          tester.element(find.byType(NativeVideoPlayer)),
        );
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Other page')),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(platform.playing[id], isFalse);

        navigator.pop();
        await tester.pump(const Duration(milliseconds: 400));
        expect(platform.playing[id], isTrue);

        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.mediaPause,
          settleDelay: const Duration(milliseconds: 300),
        );
        expect(platform.playing[id], isFalse);

        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        );
        await tester.pump(const Duration(milliseconds: 400));
        navigator.pop();
        await tester.pump(const Duration(milliseconds: 400));
        expect(platform.playing[id], isFalse);
        expect(platform.latestId, id);

        await unmountApp(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a player that initializes under another page waits until it becomes visible',
      (tester) async {
        final gate = Completer<void>();
        final delayed = FakeVideoPlayerPlatform.install(
          initializationGate: gate,
        );
        final observer = RouteObserver<PageRoute<dynamic>>();
        await pumpTestScreen(
          tester,
          _defaultPlayer(),
          television: true,
          wrapInScaffold: true,
          playbackObserver: observer,
        );
        final navigator = Navigator.of(
          tester.element(find.byType(NativeVideoPlayer)),
        );
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        );
        await tester.pump(const Duration(milliseconds: 400));

        gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(delayed.playing[delayed.latestId], isFalse);

        navigator.pop();
        await tester.pump(const Duration(milliseconds: 400));
        expect(delayed.playing[delayed.latestId], isTrue);

        await unmountApp(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('background pause and resume retain the user pause state', (
      tester,
    ) async {
      await pumpTestScreen(
        tester,
        _defaultPlayer(),
        television: true,
        wrapInScaffold: true,
      );
      await tester.pump(const Duration(milliseconds: 500));
      final id = platform.latestId;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(platform.playing[id], isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(platform.playing[id], isTrue);

      await sendRemoteKey(
        tester,
        LogicalKeyboardKey.mediaPause,
        settleDelay: const Duration(milliseconds: 300),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(platform.playing[id], isFalse);

      await unmountApp(tester);
    });

    test('wake lock survives disposal of one overlapping player', () async {
      final events = <bool>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('app.prnhub/player'), (
            call,
          ) async {
            if (call.method == 'setKeepScreenOn') {
              events.add(call.arguments as bool);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('app.prnhub/player'),
              null,
            ),
      );

      final first = Object();
      final second = Object();
      await DisplayWakeLock.setEnabled(true, owner: first);
      await DisplayWakeLock.setEnabled(true, owner: second);
      await DisplayWakeLock.setEnabled(false, owner: first);
      expect(events, [true]);
      await DisplayWakeLock.setEnabled(false, owner: second);
      expect(events, [true, false]);
    });
  });

  group('Recovery & Reliability', () {
    testWidgets(
      'times out hung init, refreshes headers, and preserves resume on error dispose',
      (tester) async {
        final hangingPlatform = FakeVideoPlayerPlatform.install(
          hangOnAttempts: const {1},
        );
        final savedPositions = <Duration>[];
        var cookieVersion = 1;

        await pumpTestScreen(
          tester,
          NativeVideoPlayer(
            streams: const [
              VideoStream(
                url: 'https://cdn.example/hung-1080.m3u8',
                quality: '1080p',
                height: 1080,
                format: 'hls',
              ),
            ],
            posterUrl: '',
            headers: const {'Cookie': 'v=1'},
            headersProvider: () => {'Cookie': 'v=$cookieVersion'},
            initTimeout: const Duration(milliseconds: 80),
            initialPosition: const Duration(seconds: 77),
            onPositionChanged: savedPositions.add,
            onFullscreenChanged: (_, _) {},
            onRefreshStreams: () async {
              cookieVersion = 2;
              return const [
                VideoStream(
                  url: 'https://cdn.example/hung-1080.m3u8',
                  quality: '1080p',
                  height: 1080,
                  format: 'hls',
                ),
              ];
            },
          ),
          wrapInScaffold: true,
        );

        // Wait past the 80ms init timeout so recovery refreshes headers & retries.
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));
        expect(hangingPlatform.seenHeaders, [
          {'Cookie': 'v=1'},
          {'Cookie': 'v=2'},
        ]);

        // Dispose while in error state: must NOT overwrite resume position with 0.
        hangingPlatform.addError(
          PlatformException(code: 'VideoError', message: 'stream broke'),
        );
        await tester.pump();
        await unmountApp(tester);
        expect(savedPositions, isNot(contains(Duration.zero)));
        expect(savedPositions.last, const Duration(seconds: 77));
      },
    );

    testWidgets(
      'all runtime stream failures stop fallback and explicit retry works',
      (tester) async {
        await pumpTestScreen(
          tester,
          _defaultPlayer(),
          television: true,
          wrapInScaffold: true,
        );
        await tester.pump(const Duration(milliseconds: 500));
        final firstId = platform.latestId;

        platform.addError(
          PlatformException(code: 'VideoError', message: 'Stream unavailable'),
          playerId: firstId,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(platform.latestId, firstId + 1);
        expect(platform.playing[platform.latestId], isTrue);

        platform.addError(
          PlatformException(
            code: 'VideoError',
            message: 'Fallback unavailable',
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(platform.latestId, firstId + 1);
        expect(find.text('Воспроизведение потока прервано.'), findsOneWidget);

        await tester.tap(find.text('Повторить'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(platform.latestId, firstId + 2);
        expect(platform.playing[platform.latestId], isTrue);

        await unmountApp(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'expired streams refresh once and keep native position and playback intent',
      (tester) async {
        var refreshes = 0;
        await pumpTestScreen(
          tester,
          _defaultPlayer(
            onRefreshStreams: () async {
              refreshes++;
              return const [
                VideoStream(
                  quality: '720p',
                  height: 720,
                  format: 'mp4',
                  url: 'https://example.com/renewed.mp4',
                ),
              ];
            },
          ),
          television: true,
          wrapInScaffold: true,
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester
            .widget<VideoPlayer>(find.byType(VideoPlayer))
            .controller
            .seekTo(const Duration(seconds: 42));

        platform.addError(
          PlatformException(code: 'VideoError', message: 'expired'),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        platform.addError(
          PlatformException(code: 'VideoError', message: 'expired fallback'),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(refreshes, 1);
        expect(
          tester
              .widget<VideoPlayer>(find.byType(VideoPlayer))
              .controller
              .dataSource,
          'https://example.com/renewed.mp4',
        );
        expect(
          platform.positions[platform.latestId],
          const Duration(seconds: 42),
        );
        expect(platform.playing[platform.latestId], isTrue);

        platform.addError(
          PlatformException(code: 'VideoError', message: 'renewal failed'),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(refreshes, 1);
        expect(find.text('Воспроизведение потока прервано.'), findsOneWidget);

        await unmountApp(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a malformed stream URI falls back without an uncaught error', (
      tester,
    ) async {
      await pumpTestScreen(
        tester,
        _defaultPlayer(
          streams: [
            defaultTestStreams.first,
            const VideoStream(
              quality: '1080p',
              height: 1080,
              format: 'mp4',
              url: 'https://[invalid',
            ),
          ],
        ),
        television: true,
        wrapInScaffold: true,
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        tester
            .widget<VideoPlayer>(find.byType(VideoPlayer))
            .controller
            .dataSource,
        defaultTestStreams.first.url,
      );
      expect(platform.playing[platform.latestId], isTrue);

      await unmountApp(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
