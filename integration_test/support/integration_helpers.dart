import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/widgets/app_navigation_bar.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:video_player/video_player.dart';

/// Apple's neutral HLS sample, also listed in the official AndroidX Media3 demo.
const _appleSampleRoot =
    'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts';

const appleSampleHlsStreams = [
  VideoStream(
    quality: '360p',
    height: 360,
    format: 'hls',
    url: '$_appleSampleRoot/v3/prog_index.m3u8',
  ),
  VideoStream(
    quality: '720p',
    height: 720,
    format: 'hls',
    url: '$_appleSampleRoot/v6/prog_index.m3u8',
  ),
];

/// Neutral media used in the official Flutter and `video_player` examples.
const flutterSamplePreviewUrl =
    'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4';

const flutterSampleThumbUrl =
    'https://flutter.github.io/assets-for-api-docs/assets/widgets/owl.jpg';

// Profile builds omit debug key names; supply physical keys explicitly.
final _physicalKeys = {
  LogicalKeyboardKey.arrowRight: PhysicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.arrowLeft: PhysicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowDown: PhysicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowUp: PhysicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.select: PhysicalKeyboardKey.select,
  LogicalKeyboardKey.mediaPause: PhysicalKeyboardKey.mediaPause,
  LogicalKeyboardKey.mediaPlay: PhysicalKeyboardKey.mediaPlay,
  LogicalKeyboardKey.escape: PhysicalKeyboardKey.escape,
};

/// Sends a remote/keyboard key event with an explicit [PhysicalKeyboardKey]
/// (required in profile integration builds) and pumps [settle] plus one frame.
Future<void> sendKey(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  Duration settle = const Duration(milliseconds: 250),
}) async {
  await tester.sendKeyEvent(key, physicalKey: _physicalKeys[key]);
  await tester.pump(settle);
  await tester.pump();
}

/// Pumps frames until [condition] returns `true` or [timeout] expires.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 25),
  Duration step = const Duration(milliseconds: 200),
  String reason = 'condition',
  bool failOnException = false,
}) async {
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed < timeout) {
    if (condition()) return;
    await tester.pump(step);
    if (failOnException) {
      final exception = tester.takeException();
      if (exception != null) {
        fail(
          'Unexpected Flutter exception while waiting for $reason: $exception',
        );
      }
    }
    if (condition()) return;
  }
  expect(condition(), isTrue, reason: reason);
}

/// Ensures [label] is visible, focuses it, verifies primary focus, and sends
/// remote OK (`select`).
Future<void> activateFocused(WidgetTester tester, Finder label) async {
  await tester.ensureVisible(label);
  final node = Focus.of(tester.element(label));
  node.requestFocus();
  await tester.pump(const Duration(milliseconds: 200));
  expect(node.hasPrimaryFocus, isTrue);
  await sendKey(
    tester,
    LogicalKeyboardKey.select,
    settle: const Duration(milliseconds: 200),
  );
}

/// Returns the video ID of the currently focused [VideoCard], if any.
String? focusedVideoCardId() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<VideoCard>()
    ?.video
    .id;

/// Waits until a single [VideoPlayer] widget is mounted and actively playing,
/// returning its controller.
Future<VideoPlayerController> waitForPlayingController(
  WidgetTester tester, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed < timeout) {
    final players = find.byType(VideoPlayer);
    if (players.evaluate().length == 1) {
      final controller = tester.widget<VideoPlayer>(players).controller;
      if (controller.value.isPlaying) return controller;
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
  throw TestFailure('Focused card did not start its native preview.');
}

/// Waits until a real ExoPlayer [VideoPlayer] initializes without error and
/// advances past `Duration.zero`.
Future<void> waitForExoPlayerPlayback(
  WidgetTester tester, {
  required String label,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  var lastState = 'no VideoPlayer widget yet';
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 250));
    final exception = tester.takeException();
    if (exception != null) {
      fail('Flutter exception during playback of $label: $exception');
    }
    final players = find.byType(VideoPlayer);
    if (players.evaluate().isNotEmpty) {
      for (final element in players.evaluate()) {
        final vp = element.widget as VideoPlayer;
        final v = vp.controller.value;
        lastState =
            'init=${v.isInitialized} err=${v.hasError}(${v.errorDescription}) '
            'pos=${v.position.inMilliseconds}ms dur=${v.duration.inMilliseconds}ms '
            'playing=${v.isPlaying} buf=${v.isBuffering}';
        if (v.isInitialized &&
            !v.hasError &&
            v.duration > Duration.zero &&
            v.position > Duration.zero) {
          return;
        }
      }
    }
  }
  fail(
    'ExoPlayer failed to play "$label" within ${timeout.inSeconds}s ($lastState)',
  );
}

/// Taps a destination label in [AppNavigationBar].
Future<void> tapBottomTab(
  WidgetTester tester,
  String label, {
  Duration wait = const Duration(milliseconds: 400),
}) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AppNavigationBar),
      matching: find.text(label),
    ),
  );
  await tester.pump(wait);
}
