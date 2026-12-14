import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/core/native_platform.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';
import 'package:video_player/video_player.dart';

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
    testWidgets('the poster holds the video box until the first frame', (
      tester,
    ) async {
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
        surfaceSize: const Size(411, 731),
        wrapInScaffold: true,
      );
      await tester.pump(const Duration(milliseconds: 50));

      AspectRatio boxOf(Finder child) => tester.widget<AspectRatio>(
        find.ancestor(of: child, matching: find.byType(AspectRatio)).first,
      );
      final poster = find.byType(CachedNetworkImage);
      final video = find.byType(VideoPlayer);
      double videoOpacity() => tester
          .widget<AnimatedOpacity>(
            find.ancestor(of: video, matching: find.byType(AnimatedOpacity)),
          )
          .opacity;

      // Playing, but no frame yet: the poster shows, framed like the video.
      expect(platform.playing[platform.latestId], isTrue);
      expect(poster, findsOneWidget);
      expect(boxOf(poster).aspectRatio, boxOf(video).aspectRatio);
      expect(videoOpacity(), 0);

      // The first frame arrives: the video fades in over the poster.
      platform.positions[platform.latestId] = const Duration(milliseconds: 40);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(videoOpacity(), 1);
      expect(poster, findsNothing);

      await unmountApp(tester);
    });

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
