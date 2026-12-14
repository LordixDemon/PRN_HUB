import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/core/picture_in_picture.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/controllers/playback_seek_queue.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stream Selection & Diagnostics', () {
    test('selects the highest available quality by default', () {
      const streams = <VideoStream>[
        VideoStream(
          url: 'https://cdn.example/video-720.m3u8',
          quality: '720p',
          height: 720,
          format: 'hls',
        ),
        VideoStream(
          url: 'https://cdn.example/video-1080.m3u8',
          quality: '1080p',
          height: 1080,
          format: 'hls',
        ),
        VideoStream(
          url: 'https://cdn.example/video-240.mp4',
          quality: '240p',
          height: 240,
          format: 'mp4',
        ),
      ];

      expect(selectDefaultVideoStream(streams), same(streams[1]));
    });

    test('requires at least one stream', () {
      expect(
        () => selectDefaultVideoStream(const <VideoStream>[]),
        throwsArgumentError,
      );
    });

    test('fallback order prefers lower qualities after the failed stream', () {
      const streams = <VideoStream>[
        VideoStream(
          url: 'https://cdn.example/240.m3u8',
          quality: '240p',
          height: 240,
          format: 'hls',
        ),
        VideoStream(
          url: 'https://cdn.example/720.m3u8',
          quality: '720p',
          height: 720,
          format: 'hls',
        ),
        VideoStream(
          url: 'https://cdn.example/1080.m3u8',
          quality: '1080p',
          height: 1080,
          format: 'hls',
        ),
      ];

      final order = streamFallbackOrder(streams[2], streams);
      expect(order.map((item) => item.quality).toList(), [
        '1080p',
        '720p',
        '240p',
      ]);
    });

    test(
      'streamFallbackOrder prefers HLS over MP4 at the same tier and keeps MP4 fallback',
      () {
        const hls1080 = VideoStream(
          url: 'https://cdn.example/1080.m3u8',
          quality: '1080p',
          height: 1920,
          width: 1080,
          qualityRank: 1080,
          format: 'hls',
        );
        const mp41080 = VideoStream(
          url: 'https://em.phncdn.com/1080.mp4',
          quality: '1080p',
          height: 1920,
          width: 1080,
          qualityRank: 1080,
          format: 'mp4',
        );
        const hls720 = VideoStream(
          url: 'https://cdn.example/720.m3u8',
          quality: '720p',
          height: 1280,
          width: 720,
          qualityRank: 720,
          format: 'hls',
        );
        final streams = [hls720, mp41080, hls1080];
        expect(selectDefaultVideoStream(streams), same(hls1080));
        expect(
          streamFallbackOrder(hls1080, streams).map((s) => s.url).toList(),
          [hls1080.url, mp41080.url, hls720.url],
        );
      },
    );

    test('player diagnostics do not expose signed URLs', () {
      const stream = VideoStream(
        url: 'https://cdn.example/path/master.m3u8?token=secret',
        quality: '1080p',
        height: 1080,
        format: 'hls',
      );

      expect(
        describeVideoStream(stream),
        'host=cdn.example endpoint=master.m3u8 quality=1080p format=hls',
      );

      final sanitized = sanitizePlayerError(
        Exception('failed https://cdn.example/master.m3u8?token=secret'),
      );
      expect(sanitized, contains('<url>'));
      expect(sanitized, isNot(contains('secret')));
      expect(sanitized, isNot(contains('https://')));
    });
  });

  group('PlaybackSeekQueue', () {
    testWidgets('a remote burst seeks only to the final requested position', (
      tester,
    ) async {
      final calls = <Duration>[];
      final queue = PlaybackSeekQueue(
        debounce: const Duration(milliseconds: 180),
        seek: (position) async => calls.add(position),
        onSettled: (_) {},
        onError: (error) => fail('$error'),
      );
      addTearDown(queue.dispose);
      for (var i = 1; i <= 6; i++) {
        queue.request(Duration(seconds: i * 10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(calls, isEmpty);
      await tester.pump(const Duration(milliseconds: 180));
      expect(calls, [const Duration(seconds: 60)]);
      expect(queue.hasPending, isFalse);
    });

    testWidgets(
      'a slow native seek finishes before the latest queued seek starts',
      (tester) async {
        final calls = <Duration>[];
        final settled = <Duration>[];
        final first = Completer<void>();
        final last = Completer<void>();
        final queue = PlaybackSeekQueue(
          seek: (position) {
            calls.add(position);
            return calls.length == 1 ? first.future : last.future;
          },
          onSettled: settled.add,
          onError: (error) => fail('$error'),
        );
        addTearDown(queue.dispose);
        queue.request(const Duration(seconds: 10));
        await tester.pump(const Duration(milliseconds: 1));
        queue.request(const Duration(seconds: 20));
        await tester.pump(const Duration(milliseconds: 1));
        queue.request(const Duration(seconds: 40));
        await tester.pump(const Duration(milliseconds: 1));
        expect(calls, [const Duration(seconds: 10)]);
        first.complete();
        await tester.pump(const Duration(milliseconds: 1));
        expect(calls, [
          const Duration(seconds: 10),
          const Duration(seconds: 40),
        ]);
        expect(settled, isEmpty);
        last.complete();
        await tester.pump(const Duration(milliseconds: 1));
        expect(settled, [const Duration(seconds: 40)]);
        expect(queue.hasPending, isFalse);
      },
    );

    testWidgets('disposing during a seek cancels queued work and callbacks', (
      tester,
    ) async {
      final pending = Completer<void>();
      var calls = 0;
      final queue = PlaybackSeekQueue(
        seek: (_) {
          calls++;
          return pending.future;
        },
        onSettled: (_) => fail('Disposed queue called back'),
        onError: (_) => fail('Disposed queue called back'),
      );
      queue.request(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 1));
      queue.request(const Duration(seconds: 30));
      queue.dispose();
      pending.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
    });

    testWidgets('a failed seek does not block subsequent requests', (
      tester,
    ) async {
      final errors = <Object>[];
      final settled = <Duration>[];
      var calls = 0;
      final queue = PlaybackSeekQueue(
        seek: (_) async {
          if (++calls == 1) throw StateError('seek failed');
        },
        onSettled: settled.add,
        onError: errors.add,
      );
      addTearDown(queue.dispose);
      queue.request(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 1));
      queue.request(const Duration(seconds: 20));
      await tester.pump(const Duration(milliseconds: 1));
      expect(errors, hasLength(1));
      expect(settled, [const Duration(seconds: 20)]);
    });
  });

  group('PictureInPictureState', () {
    testWidgets('paints video-only state before requesting native PiP', (
      tester,
    ) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var nativeRequestReceived = false;
      messenger.setMockMethodCallHandler(PictureInPictureState.channel, (
        call,
      ) async {
        nativeRequestReceived = true;
        expectSync(call.method, 'enterPictureInPicture');
        expectSync(call.arguments, {'width': 1778, 'height': 1000});
        return true;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          PictureInPictureState.channel,
          null,
        ),
      );

      final state = PictureInPictureState.instance;
      final entry = state.enter(aspectRatio: 16 / 9);

      expect(state.phase, PictureInPicturePhase.preparing);
      expect(state.videoOnly, isTrue);
      expect(nativeRequestReceived, isFalse);

      await tester.pump();
      expect(await entry, isTrue);
      expect(nativeRequestReceived, isTrue);
      expect(state.phase, PictureInPicturePhase.active);

      await messenger.handlePlatformMessage(
        PictureInPictureState.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('pictureInPictureChanged', false),
        ),
        (_) {},
      );
      expect(state.phase, PictureInPicturePhase.inactive);
    });
  });
}
