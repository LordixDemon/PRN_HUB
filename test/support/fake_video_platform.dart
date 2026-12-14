import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Unified deterministic [VideoPlayerPlatform] fake supporting immediate
/// initialization, gated initialization via [initializationGate], simulated
/// hung attempts via [hangOnAttempts] / [onCreate], and full event/lifecycle
/// telemetry.
class FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  FakeVideoPlayerPlatform({
    this.initializationGate,
    this.disposeGate,
    this.hangOnAttempts = const {},
    this.defaultDuration = const Duration(minutes: 2),
    this.defaultSize = const Size(1920, 1080),
    this.onCreate,
  });

  /// When non-null, [videoEventsFor] waits on this completer before delivering
  /// the initialized event (and subsequent events).
  Completer<void>? initializationGate;

  /// When non-null, [dispose] waits on this completer before finishing.
  Completer<void>? disposeGate;

  /// 1-based creation attempt numbers whose event stream stays open without
  /// emitting [VideoEventType.initialized], allowing timeout recovery tests.
  final Set<int> hangOnAttempts;

  final Duration defaultDuration;
  final Size defaultSize;
  final void Function(int id, VideoCreationOptions options)? onCreate;

  final created = <VideoCreationOptions>[];
  final seenHeaders = <Map<String, String>>[];
  final positions = <int, Duration>{};
  final playing = <int, bool>{};
  final speeds = <int, double>{};
  final volumes = <int, double>{};
  final looping = <int, bool>{};
  final starts = <int>[];
  final disposed = <int>[];
  final events = <int, StreamController<VideoEvent>>{};

  int _nextId = 1;

  int get latestId => _nextId - 1;

  /// Installs a fresh [FakeVideoPlayerPlatform] as the global platform
  /// instance and returns it.
  static FakeVideoPlayerPlatform install({
    Completer<void>? initializationGate,
    Completer<void>? disposeGate,
    Set<int> hangOnAttempts = const {},
    Duration defaultDuration = const Duration(minutes: 2),
    Size defaultSize = const Size(1920, 1080),
    void Function(int id, VideoCreationOptions options)? onCreate,
  }) {
    final platform = FakeVideoPlayerPlatform(
      initializationGate: initializationGate,
      disposeGate: disposeGate,
      hangOnAttempts: hangOnAttempts,
      defaultDuration: defaultDuration,
      defaultSize: defaultSize,
      onCreate: onCreate,
    );
    VideoPlayerPlatform.instance = platform;
    return platform;
  }

  /// Injects an error event onto [playerId]'s stream (defaults to [latestId]).
  void addError(Object error, {int? playerId}) {
    events[playerId ?? latestId]!.addError(error);
  }

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _nextId++;
    created.add(options);
    seenHeaders.add(Map<String, String>.from(options.dataSource.httpHeaders));
    positions[id] = Duration.zero;
    playing[id] = false;
    // Complete cancellation in the widget test's zone, including quality changes.
    final controller = StreamController<VideoEvent>(onCancel: () async {});
    if (!hangOnAttempts.contains(created.length)) {
      controller.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: defaultDuration,
          size: defaultSize,
        ),
      );
    }
    events[id] = controller;
    onCreate?.call(id, options);
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final gate = initializationGate;
    if (gate == null) return events[playerId]!.stream;
    return _gatedEvents(playerId, gate);
  }

  Stream<VideoEvent> _gatedEvents(int playerId, Completer<void> gate) async* {
    await gate.future;
    final controller = events[playerId];
    if (controller != null) yield* controller.stream;
  }

  @override
  Future<void> dispose(int playerId) async {
    final gate = disposeGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    disposed.add(playerId);
    unawaited(events.remove(playerId)?.close());
    playing[playerId] = false;
  }

  @override
  Future<void> play(int playerId) async {
    starts.add(playerId);
    playing[playerId] = true;
  }

  @override
  Future<void> pause(int playerId) async {
    playing[playerId] = false;
  }

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    positions[playerId] = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async => positions[playerId]!;

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {
    speeds[playerId] = speed;
  }

  @override
  Future<void> setLooping(int playerId, bool value) async {
    looping[playerId] = value;
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {
    volumes[playerId] = volume;
  }

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setAllowBackgroundPlayback(bool allowBackgroundPlayback) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Color(0xFF172329));
}
