import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:video_player/video_player.dart';

import '../../support/fake_client.dart';
import '../../support/fake_video_platform.dart';
import '../../support/test_app.dart';

void main() {
  late FakeVideoPlayerPlatform platform;
  late FocusNode first;
  late FocusNode second;
  late ValueNotifier<bool> visible;
  late ValueNotifier<VideoSummary> video;
  late GlobalKey<NavigatorState> navigator;

  setUp(() {
    platform = FakeVideoPlayerPlatform.install();
    first = FocusNode();
    second = FocusNode();
    visible = ValueNotifier(true);
    video = ValueNotifier(
      createTestVideo(0, previewUrl: 'https://cdn.example/preview-0.webm'),
    );
    navigator = GlobalKey<NavigatorState>();
  });

  tearDown(() {
    first.dispose();
    second.dispose();
    visible.dispose();
    video.dispose();
  });

  Future<void> open(WidgetTester tester, {bool tv = true}) async {
    await pumpTestScreen(
      tester,
      ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (_, active, _) => TickerMode(
          enabled: active,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ValueListenableBuilder<VideoSummary>(
                  valueListenable: video,
                  builder: (_, summary, _) => TestGridCell(
                    child: VideoCard(
                      video: summary,
                      focusNode: first,
                      onTap: () => navigator.currentState!.push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              const Scaffold(body: Text('Другой экран')),
                        ),
                      ),
                    ),
                  ),
                ),
                TestGridCell(
                  child: VideoCard(
                    video: createTestVideo(
                      1,
                      previewUrl: 'https://cdn.example/preview-1.webm',
                    ),
                    focusNode: second,
                    onTap: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      television: tv,
      wrapInScaffold: true,
      includePlaybackObserver: true,
      navigatorKey: navigator,
    );
    first.requestFocus();
    await tester.pump();
    addTearDown(() => unmountApp(tester));
  }

  Future<void> dwell(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  group('Startup & Dwell', () {
    testWidgets('starts at 500ms, muted and looping, without taking focus', (
      tester,
    ) async {
      await open(tester);
      await tester.pump(const Duration(milliseconds: 499));
      expect(platform.created, isEmpty);
      expect(find.byType(VideoPlayer), findsNothing);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(platform.created, hasLength(1));
      expect(
        platform.created.single.dataSource.uri,
        endsWith('preview-0.webm'),
      );
      expect(platform.created.single.videoPlayerOptions?.mixWithOthers, isTrue);
      expect(
        platform
            .created
            .single
            .videoPlayerOptions
            ?.preventsDisplaySleepDuringVideoPlayback,
        isFalse,
      );
      expect(platform.volumes[1], 0);
      expect(platform.looping[1], isTrue);
      expect(platform.playing[1], isTrue);
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(first.hasPrimaryFocus, isTrue);
    });

    testWidgets(
      'fast focus changes cancel startup and allow only one preview',
      (tester) async {
        await open(tester);
        await tester.pump(const Duration(milliseconds: 400));
        second.requestFocus();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(platform.created, isEmpty);

        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        expect(platform.created, hasLength(1));
        expect(
          platform.created.single.dataSource.uri,
          endsWith('preview-1.webm'),
        );

        first.requestFocus();
        await tester.pump();
        expect(platform.playing[1], isFalse);
        expect(platform.disposed, [1]);
        await tester.pump();
        expect(find.byType(VideoPlayer), findsNothing);

        await dwell(tester);
        expect(platform.created, hasLength(2));
        expect(
          platform.playing.values.where((playing) => playing),
          hasLength(1),
        );
      },
    );

    testWidgets('mobile and missing preview URLs never create a player', (
      tester,
    ) async {
      await open(tester, tv: false);
      await dwell(tester);
      expect(platform.created, isEmpty);

      await unmountApp(tester);
      video.value = video.value.copyWith(previewUrl: null);
      await open(tester);
      await dwell(tester);
      expect(platform.created, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('Focus & Lifecycle', () {
    testWidgets('late initialization after blur never starts playback', (
      tester,
    ) async {
      platform.initializationGate = Completer<void>();
      await open(tester);
      await dwell(tester);
      expect(platform.created, hasLength(1));

      second.requestFocus();
      await tester.pump();
      platform.initializationGate!.complete();
      await tester.pump();
      expect(platform.starts, isEmpty);
      expect(platform.disposed, [1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hidden page releases the preview and waits again on return', (
      tester,
    ) async {
      await open(tester);
      await dwell(tester);

      visible.value = false;
      await tester.pump();
      expect(platform.disposed, [1]);
      await tester.pump(const Duration(seconds: 1));
      expect(platform.created, hasLength(1));

      visible.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 499));
      expect(platform.created, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(platform.created, hasLength(2));
    });

    testWidgets('route change and app background stop the preview', (
      tester,
    ) async {
      await open(tester);
      await dwell(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Другой экран'), findsOneWidget);
      expect(platform.disposed, [1]);

      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      first.requestFocus();
      await tester.pump();
      await dwell(tester);
      expect(platform.playing[2], isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(platform.disposed, [1, 2]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    });

    testWidgets('updating a focused card cancels its old preview', (
      tester,
    ) async {
      await open(tester);
      await dwell(tester);
      video.value = video.value.copyWith(
        previewUrl: 'https://cdn.example/replacement.webm',
      );
      await tester.pump();
      expect(platform.disposed, [1]);
      await dwell(tester);
      expect(
        platform.created.last.dataSource.uri,
        endsWith('replacement.webm'),
      );
    });
  });

  group('Failure & Timeout Recovery', () {
    testWidgets(
      'failed preview keeps the thumbnail and retries on refocus only',
      (tester) async {
        await open(tester);
        await dwell(tester);

        platform.addError(
          PlatformException(code: 'preview', message: 'Unavailable'),
          playerId: 1,
        );
        await tester.pump();
        await tester.pump();
        expect(find.byType(VideoPlayer), findsNothing);
        expect(platform.disposed, [1]);

        await tester.pump(const Duration(seconds: 2));
        expect(platform.created, hasLength(1));

        second.requestFocus();
        await tester.pump();
        first.requestFocus();
        await tester.pump();
        await dwell(tester);
        expect(platform.created, hasLength(2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a stalled preview times out without restarting or playing late',
      (tester) async {
        platform.initializationGate = Completer<void>();
        await open(tester);
        await dwell(tester);

        await tester.pump(const Duration(seconds: 10));
        platform.initializationGate!.complete();
        await tester.pump();
        await tester.pump();
        expect(platform.disposed, [1]);
        expect(platform.starts, isEmpty);

        await tester.pump(const Duration(seconds: 2));
        expect(platform.created, hasLength(1));
        expect(find.byType(VideoPlayer), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
