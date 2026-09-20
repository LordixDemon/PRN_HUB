import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../core/app_theme.dart';
import '../../core/native_platform.dart';
import '../../core/picture_in_picture.dart';
import '../../data/models.dart';
import 'common.dart';
import 'native_video_player_utils.dart';

part 'native_video_player_controls.dart';

typedef FullscreenChanged = void Function(bool fullscreen, double aspectRatio);

enum VideoInteractionMode { standard, shorts }

class NativeVideoPlayer extends StatefulWidget {
  const NativeVideoPlayer({
    required this.streams,
    required this.posterUrl,
    required this.headers,
    required this.initialPosition,
    required this.onPositionChanged,
    required this.onFullscreenChanged,
    this.fullscreen = false,
    this.pictureInPicture = false,
    this.fill = false,
    this.interactionMode = VideoInteractionMode.standard,
    super.key,
  });

  final List<VideoStream> streams;
  final String posterUrl;
  final Map<String, String> headers;
  final Duration initialPosition;
  final ValueChanged<Duration> onPositionChanged;
  final FullscreenChanged onFullscreenChanged;
  final bool fullscreen;
  final bool pictureInPicture;
  final bool fill;
  final VideoInteractionMode interactionMode;

  @override
  State<NativeVideoPlayer> createState() => _NativeVideoPlayerState();
}

class _NativeVideoPlayerState extends State<NativeVideoPlayer> {
  VideoPlayerController? _controller;
  late VideoStream _selectedStream;
  Timer? _hideControlsTimer;
  Timer? _seekFeedbackTimer;
  final _positionOverride = ValueNotifier<double?>(null);
  var _controlsVisible = true;
  var _loading = true;
  String? _error;
  var _speed = 1.0;
  var _generation = 0;
  var _seekGeneration = 0;
  var _lastReportedSecond = -1;
  var _keepScreenOn = false;
  var _scrubbing = false;
  String? _reportedPlaybackError;
  double? _pendingSeekValue;
  DateTime? _lastSurfaceTapAt;
  Offset? _lastSurfaceTapPosition;
  var _shortsPausedByUser = false;

  bool get _isShorts => widget.interactionMode == VideoInteractionMode.shorts;

  @override
  void initState() {
    super.initState();
    _selectedStream = selectDefaultVideoStream(widget.streams);
    unawaited(_initialize(_selectedStream, initial: true));
  }

  @override
  void didUpdateWidget(covariant NativeVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streams != widget.streams &&
        !widget.streams.any((item) => item.url == _selectedStream.url)) {
      _selectedStream = selectDefaultVideoStream(widget.streams);
      unawaited(_initialize(_selectedStream));
    }
  }

  Future<void> _initialize(VideoStream stream, {bool initial = false}) async {
    final generation = ++_generation;
    final stopwatch = Stopwatch()..start();
    _reportedPlaybackError = null;
    _recordPlayer('PLAYER start ${describeVideoStream(stream)}');
    final previous = _controller;
    final previousValue = previous?.value;
    final position = initial
        ? widget.initialPosition
        : previousValue?.position ?? Duration.zero;
    final shouldPlay = initial ? true : previousValue?.isPlaying ?? false;

    if (previous != null) {
      previous.removeListener(_onTick);
      await previous.dispose();
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _controller = null;
      _loading = true;
      _error = null;
      _selectedStream = stream;
      _shortsPausedByUser = false;
    });
    _resetSeekFeedback();

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(stream.url),
      httpHeaders: widget.headers,
      videoPlayerOptions: VideoPlayerOptions(
        preventsDisplaySleepDuringVideoPlayback: true,
        backBufferDurationMs: 30000,
      ),
    );
    try {
      await controller.initialize();
      if (!mounted || generation != _generation) {
        await controller.dispose();
        return;
      }
      final safePosition =
          position < controller.value.duration - const Duration(seconds: 8)
          ? position
          : Duration.zero;
      if (safePosition > Duration.zero) await controller.seekTo(safePosition);
      await controller.setPlaybackSpeed(_speed);
      controller.addListener(_onTick);
      setState(() {
        _controller = controller;
        _loading = false;
      });
      stopwatch.stop();
      _recordPlayer(
        'PLAYER ready ${describeVideoStream(stream)} '
        'ms=${stopwatch.elapsedMilliseconds} '
        'duration=${controller.value.duration.inSeconds}s',
      );
      if (shouldPlay) await controller.play();
      if (!_isShorts) _showControlsTemporarily();
    } catch (error) {
      stopwatch.stop();
      _recordPlayer(
        'PLAYER init_error ${describeVideoStream(stream)} '
        'ms=${stopwatch.elapsedMilliseconds} error=${sanitizePlayerError(error)}',
      );
      await controller.dispose();
      if (!mounted || generation != _generation) return;
      _setKeepScreenOn(false);
      setState(() {
        _loading = false;
        _error = 'Не удалось запустить этот поток.';
      });
    }
  }

  void _onTick() {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    if (value.hasError) {
      final description = value.errorDescription ?? 'Неизвестная ошибка';
      if (_reportedPlaybackError != description) {
        _reportedPlaybackError = description;
        _recordPlayer(
          'PLAYER runtime_error ${describeVideoStream(_selectedStream)} '
          'error=${sanitizePlayerError(description)}',
        );
        _setKeepScreenOn(false);
        if (mounted) {
          setState(() => _error = 'Воспроизведение потока прервано.');
        }
      }
      return;
    }
    if (!value.isInitialized) return;
    _setKeepScreenOn(value.isPlaying);
    final pendingSeekValue = _pendingSeekValue;
    if (pendingSeekValue != null &&
        (controller.value.position.inMilliseconds - pendingSeekValue).abs() <=
            1200) {
      _clearSeekFeedback(_seekGeneration);
    }
    final second = controller.value.position.inSeconds;
    if (second >= 0 && (second - _lastReportedSecond).abs() >= 10) {
      _lastReportedSecond = second;
      widget.onPositionChanged(controller.value.position);
    }
  }

  void _setKeepScreenOn(bool enabled) {
    if (_keepScreenOn == enabled) return;
    _keepScreenOn = enabled;
    unawaited(DisplayWakeLock.setEnabled(enabled));
  }

  void _recordPlayer(String message) {
    unawaited(NetworkDiagnostics.record(message));
  }

  void _showControlsTemporarily() {
    _hideControlsTimer?.cancel();
    if (mounted && !_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    final controller = _controller;
    if (controller?.value.isPlaying == true) {
      _hideControlsTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _controlsVisible = false);
      });
    }
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideControlsTimer?.cancel();
      setState(() => _controlsVisible = false);
    } else {
      _showControlsTemporarily();
    }
  }

  Future<void> _togglePlayback() async {
    final controller = _controller;
    if (controller == null) return;
    if (controller.value.isPlaying) {
      await controller.pause();
      _hideControlsTimer?.cancel();
      if (mounted) setState(() => _controlsVisible = true);
    } else {
      await controller.play();
      _showControlsTemporarily();
    }
  }

  Future<void> _toggleShortsPlayback() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    if (controller.value.isPlaying) {
      final operation = controller.pause();
      if (mounted && controller == _controller) {
        setState(() => _shortsPausedByUser = true);
      }
      try {
        await operation;
      } catch (error) {
        _recordPlayer(
          'PLAYER shorts_pause_error ${sanitizePlayerError(error)}',
        );
        if (mounted && controller == _controller) {
          setState(() => _shortsPausedByUser = false);
        }
      }
      return;
    }

    final wasPausedByUser = _shortsPausedByUser;
    if (mounted && controller == _controller && wasPausedByUser) {
      setState(() => _shortsPausedByUser = false);
    }
    try {
      await controller.play();
    } catch (error) {
      _recordPlayer('PLAYER shorts_play_error ${sanitizePlayerError(error)}');
      if (mounted && controller == _controller && wasPausedByUser) {
        setState(() => _shortsPausedByUser = true);
      }
    }
  }

  Future<void> _seekRelative(int seconds) async {
    final controller = _controller;
    if (controller == null) return;
    final basePosition = _pendingSeekValue == null
        ? controller.value.position
        : Duration(milliseconds: _pendingSeekValue!.round());
    final target = basePosition + Duration(seconds: seconds);
    final bounded = target < Duration.zero
        ? Duration.zero
        : target > controller.value.duration
        ? controller.value.duration
        : target;
    await _seekTo(bounded);
  }

  void _beginScrub(double value) {
    _hideControlsTimer?.cancel();
    _seekGeneration++;
    _seekFeedbackTimer?.cancel();
    _pendingSeekValue = null;
    _scrubbing = true;
    _positionOverride.value = value;
  }

  void _updateScrub(double value) {
    _positionOverride.value = value;
  }

  void _endScrub(double value) {
    _scrubbing = false;
    unawaited(_seekTo(Duration(milliseconds: value.round())));
  }

  Future<void> _seekTo(Duration requestedPosition) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    final duration = controller.value.duration;
    final position = requestedPosition < Duration.zero
        ? Duration.zero
        : requestedPosition > duration
        ? duration
        : requestedPosition;
    final generation = ++_seekGeneration;
    final positionInMilliseconds = position.inMilliseconds.toDouble();

    _seekFeedbackTimer?.cancel();
    _pendingSeekValue = positionInMilliseconds;
    _positionOverride.value = positionInMilliseconds;
    _showControlsTemporarily();

    try {
      await controller.seekTo(position);
      if (!mounted ||
          controller != _controller ||
          generation != _seekGeneration) {
        return;
      }
      if ((controller.value.position.inMilliseconds - positionInMilliseconds)
              .abs() <=
          1200) {
        _clearSeekFeedback(generation);
      } else {
        _seekFeedbackTimer = Timer(
          const Duration(seconds: 4),
          () => _clearSeekFeedback(generation),
        );
      }
    } catch (_) {
      _clearSeekFeedback(generation);
    }
  }

  void _clearSeekFeedback(int generation) {
    if (generation != _seekGeneration || _scrubbing) return;
    _seekFeedbackTimer?.cancel();
    _seekFeedbackTimer = null;
    _pendingSeekValue = null;
    _positionOverride.value = null;
  }

  void _resetSeekFeedback() {
    _seekGeneration++;
    _seekFeedbackTimer?.cancel();
    _seekFeedbackTimer = null;
    _pendingSeekValue = null;
    _scrubbing = false;
    _positionOverride.value = null;
  }

  Future<void> _setSpeed(double speed) async {
    _speed = speed;
    await _controller?.setPlaybackSpeed(speed);
    if (mounted) setState(() {});
    _showControlsTemporarily();
  }

  Future<void> _enterPictureInPicture() async {
    try {
      final entered = await PictureInPictureState.instance.enter(
        aspectRatio: _mediaAspectRatio,
      );
      if (!entered && mounted) _showPictureInPictureError();
    } on PlatformException {
      if (mounted) _showPictureInPictureError();
    }
  }

  void _showPictureInPictureError() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PiP недоступен на этом устройстве.')),
    );
  }

  void _handleSurfaceTap(Offset position, double width) {
    if (_isShorts) {
      _lastSurfaceTapAt = null;
      _lastSurfaceTapPosition = null;
      unawaited(_toggleShortsPlayback());
      return;
    }

    final now = DateTime.now();
    final previousTime = _lastSurfaceTapAt;
    final previousPosition = _lastSurfaceTapPosition;
    final isDoubleTap =
        previousTime != null &&
        previousPosition != null &&
        now.difference(previousTime) <= const Duration(milliseconds: 320) &&
        (position - previousPosition).distanceSquared <= 72 * 72;

    if (isDoubleTap) {
      _lastSurfaceTapAt = null;
      _lastSurfaceTapPosition = null;
      unawaited(_seekRelative(position.dx < width / 2 ? -10 : 10));
      return;
    }

    _lastSurfaceTapAt = now;
    _lastSurfaceTapPosition = position;
    _toggleControls();
  }

  @override
  void dispose() {
    _generation++;
    _setKeepScreenOn(false);
    _hideControlsTimer?.cancel();
    _seekFeedbackTimer?.cancel();
    _positionOverride.dispose();
    final controller = _controller;
    if (controller != null) {
      controller.removeListener(_onTick);
      widget.onPositionChanged(controller.value.position);
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaAspectRatio = _mediaAspectRatio;
    final surface = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: widget.pictureInPicture
          ? null
          : (details) {
              final width = context.size?.width ?? 1;
              _handleSurfaceTap(details.localPosition, width);
            },
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.posterUrl.isNotEmpty &&
                (_controller == null || _loading))
              CachedNetworkImage(
                imageUrl: widget.posterUrl,
                httpHeaders: VideoCard.imageHeaders,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            if (_controller != null && _controller!.value.isInitialized)
              Center(
                child: AspectRatio(
                  aspectRatio: _controller!.value.aspectRatio == 0
                      ? 16 / 9
                      : _controller!.value.aspectRatio,
                  child: VideoPlayer(_controller!),
                ),
              ),
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: AppColors.smoke,
                        size: 36,
                      ),
                      const SizedBox(height: 10),
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () =>
                            unawaited(_initialize(_selectedStream)),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Повторить'),
                      ),
                    ],
                  ),
                ),
              ),
            if (_controller != null &&
                _error == null &&
                !widget.pictureInPicture &&
                !_isShorts)
              _buildControls(),
            if (_controller != null &&
                _error == null &&
                !widget.pictureInPicture &&
                _isShorts &&
                _shortsPausedByUser)
              _buildShortsPauseIndicator(),
          ],
        ),
      ),
    );

    if (widget.fullscreen || widget.pictureInPicture || widget.fill) {
      return surface;
    }
    return AspectRatio(
      aspectRatio: mediaAspectRatio < 1
          ? (mediaAspectRatio * 2).clamp(0.8, 2.4)
          : mediaAspectRatio.clamp(0.8, 2.4),
      child: surface,
    );
  }

  double get _mediaAspectRatio {
    final controllerRatio = _controller?.value.aspectRatio ?? 0;
    if (controllerRatio.isFinite && controllerRatio > 0) {
      return controllerRatio;
    }
    final streamRatio = _selectedStream.aspectRatio;
    return streamRatio > 0 ? streamRatio : 16 / 9;
  }

  Widget _buildControls() {
    final controller = _controller!;
    return IgnorePointer(
      ignoring: !_controlsVisible,
      child: AnimatedOpacity(
        opacity: _controlsVisible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.72),
                Colors.transparent,
                Colors.black.withValues(alpha: 0.82),
              ],
              stops: const [0, 0.45, 1],
            ),
          ),
          child: SafeArea(
            top: widget.fullscreen || widget.fill,
            bottom: widget.fullscreen || widget.fill,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      PopupMenuButton<double>(
                        tooltip: 'Скорость воспроизведения',
                        initialValue: _speed,
                        onSelected: (speed) => unawaited(_setSpeed(speed)),
                        itemBuilder: (_) => [
                          for (final speed in const [0.5, 1.0, 1.25, 1.5, 2.0])
                            PopupMenuItem(
                              value: speed,
                              child: Text('${speed}x'),
                            ),
                        ],
                        child: _TextControl(label: '${_speed}x'),
                      ),
                      const SizedBox(width: 4),
                      PopupMenuButton<VideoStream>(
                        tooltip: 'Качество видео',
                        initialValue: _selectedStream,
                        onSelected: (stream) => unawaited(_initialize(stream)),
                        itemBuilder: (_) => [
                          for (final stream in widget.streams.reversed)
                            PopupMenuItem(
                              value: stream,
                              child: Text(stream.quality),
                            ),
                        ],
                        child: _TextControl(label: _selectedStream.quality),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _buildTransportControls(controller)),
                _buildBufferingIndicator(controller),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 6, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: _PlaybackTimeline(
                          controller: controller,
                          positionOverride: _positionOverride,
                          onChangeStart: _beginScrub,
                          onChanged: _updateScrub,
                          onChangeEnd: _endScrub,
                        ),
                      ),
                      _ControlButton(
                        tooltip: 'Картинка в картинке',
                        icon: Icons.picture_in_picture_alt_rounded,
                        onPressed: _enterPictureInPicture,
                      ),
                      _ControlButton(
                        tooltip: widget.fullscreen
                            ? 'Выйти из полноэкранного режима'
                            : 'На весь экран',
                        icon: widget.fullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                        onPressed: () => widget.onFullscreenChanged(
                          !widget.fullscreen,
                          _mediaAspectRatio,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShortsPauseIndicator() {
    return IgnorePointer(
      child: Center(
        child: Semantics(
          label: 'Видео на паузе',
          child: DecoratedBox(
            key: const ValueKey('shorts-pause-indicator'),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.58),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: const SizedBox.square(
              dimension: 64,
              child: Icon(Icons.pause_rounded, color: Colors.white, size: 36),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTransportControls(VideoPlayerController controller) {
    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _ControlButton(
            tooltip: 'Назад на 10 секунд',
            icon: Icons.replay_10_rounded,
            onPressed: () => unawaited(_seekRelative(-10)),
          ),
          const SizedBox(width: 18),
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (context, value, _) => IconButton.filled(
              tooltip: value.isPlaying ? 'Пауза' : 'Воспроизвести',
              onPressed: _togglePlayback,
              style: IconButton.styleFrom(
                backgroundColor: AppColors.orange,
                foregroundColor: AppColors.ink,
                minimumSize: const Size(58, 58),
              ),
              iconSize: 34,
              icon: Icon(
                value.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
              ),
            ),
          ),
          const SizedBox(width: 18),
          _ControlButton(
            tooltip: 'Вперёд на 10 секунд',
            icon: Icons.forward_10_rounded,
            onPressed: () => unawaited(_seekRelative(10)),
          ),
        ],
      ),
    );
  }

  Widget _buildBufferingIndicator(VideoPlayerController controller) {
    return SizedBox(
      height: 2,
      child: ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, value, _) => value.isBuffering
            ? const LinearProgressIndicator(minHeight: 2)
            : const SizedBox.shrink(),
      ),
    );
  }
}
