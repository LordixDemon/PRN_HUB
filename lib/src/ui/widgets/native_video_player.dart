import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../core/app_theme.dart';
import '../../core/native_platform.dart';
import '../../core/picture_in_picture.dart';
import '../../core/playback_navigation.dart';
import '../../core/tv_mode.dart';
import '../../data/models.dart';
import '../controllers/playback_seek_queue.dart';
import 'common.dart';
import 'native_video_player_utils.dart';
import 'tv_focus.dart';

part 'native_video_player_controls.dart';
part 'native_video_player_tv.dart';

typedef FullscreenChanged = void Function(bool fullscreen, double aspectRatio);

enum VideoInteractionMode { standard, shorts }

/// Duration of the baked-in Pornhub Community intro bumper on `intro: true`
/// videos/Shorts (~3.12–3.24 s logo + creator card across live samples).
const Duration shortsIntroSkipDuration = Duration(milliseconds: 3300);

class NativeVideoPlayer extends StatefulWidget {
  const NativeVideoPlayer({
    required this.streams,
    required this.posterUrl,
    required this.headers,
    required this.initialPosition,
    required this.onPositionChanged,
    required this.onFullscreenChanged,
    this.headersProvider,
    this.initTimeout = const Duration(seconds: 15),
    this.skipIntroDuration = Duration.zero,
    this.onRefreshStreams,
    this.onBrowseRelated,
    this.fullscreen = false,
    this.pictureInPicture = false,
    this.fill = false,
    this.interactionMode = VideoInteractionMode.standard,
    this.onVerticalNavigation,
    this.onOpenActions,
    this.autofocus = false,
    this.focusNode,
    this.favoriteListenable,
    this.isFavorite,
    this.onFavoritePressed,
    super.key,
  });

  final List<VideoStream> streams;
  final String posterUrl;
  final Map<String, String> headers;

  /// Optional dynamic headers supplier queried on every initialization/retry
  /// attempt so refreshed session cookies are sent immediately after recovery.
  final Map<String, String> Function()? headersProvider;
  final Duration initTimeout;

  /// Optional baked-in intro duration to skip on initial start / restart.
  final Duration skipIntroDuration;
  final Duration initialPosition;
  final ValueChanged<Duration> onPositionChanged;
  final FullscreenChanged onFullscreenChanged;
  final Future<List<VideoStream>> Function()? onRefreshStreams;
  final VoidCallback? onBrowseRelated;
  final bool fullscreen;
  final bool pictureInPicture;
  final bool fill;
  final VideoInteractionMode interactionMode;
  final ValueChanged<int>? onVerticalNavigation;
  final Future<void> Function(
    Future<void> Function() quality,
    Future<void> Function() speed,
  )?
  onOpenActions;
  final bool autofocus;
  final FocusNode? focusNode;
  final Listenable? favoriteListenable;
  final bool Function()? isFavorite;
  final VoidCallback? onFavoritePressed;

  @override
  State<NativeVideoPlayer> createState() => _NativeVideoPlayerState();
}

class _NativeVideoPlayerState extends State<NativeVideoPlayer>
    with RouteAware, WidgetsBindingObserver {
  /// Serializes native ExoPlayer/MediaCodec disposal across player instances so
  /// switching Shorts or replacing a video finishes tearing down the previous
  /// hardware decoder and surface before allocating the next one.
  static Future<void>? _pendingDispose;
  static Zone? _pendingDisposeZone;

  static Future<void> _enqueueDispose(VideoPlayerController controller) {
    final currentZone = Zone.current;
    final previous = identical(_pendingDisposeZone, currentZone)
        ? _pendingDispose
        : null;
    late final Future<void> next;
    final run = previous == null
        ? controller.dispose()
        : previous.catchError((Object _) {}).then((_) => controller.dispose());
    next = run.catchError((Object _) {}).whenComplete(() {
      if (identical(_pendingDispose, next)) {
        _pendingDispose = null;
        _pendingDisposeZone = null;
      }
    });
    _pendingDispose = next;
    _pendingDisposeZone = currentZone;
    return next;
  }

  static Future<void> _waitForPendingDispose() async {
    if (!identical(_pendingDisposeZone, Zone.current)) {
      _pendingDispose = null;
      _pendingDisposeZone = null;
      return;
    }
    final pending = _pendingDispose;
    if (pending == null) return;
    await pending
        .timeout(
          const Duration(seconds: 2),
          onTimeout: () {
            if (identical(_pendingDispose, pending)) {
              _pendingDispose = null;
              _pendingDisposeZone = null;
            }
          },
        )
        .catchError((Object _) {});
  }

  VideoPlayerController? _controller;
  late VideoStream _selectedStream;
  Timer? _hideControlsTimer;
  Timer? _seekFeedbackTimer;
  PlaybackSeekQueue? _seekQueue;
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
  var _restartingShort = false;
  String? _reportedPlaybackError;
  double? _pendingSeekValue;
  DateTime? _lastSurfaceTapAt;
  Offset? _lastSurfaceTapPosition;
  var _shortsPausedByUser = false;
  var _tv = false;
  var _menuOpen = false;
  var _playWhenReady = true;
  var _didRefreshStreams = false;
  late List<VideoStream> _streams;
  final _failedStreamUrls = <String>{};
  Map<String, String> _lastRequestHeaders = const {};
  RouteObserver<PageRoute<dynamic>>? _routeObserver;
  PageRoute<dynamic>? _route;
  var _routeActive = true;
  var _appActive = true;
  bool get _canPlay =>
      _routeActive &&
      (_appActive ||
          widget.pictureInPicture ||
          PictureInPictureState.instance.videoOnly);
  Duration _resumePosition = Duration.zero;
  final _ownedSurfaceFocus = FocusNode(debugLabel: 'Video surface');
  FocusNode get _surfaceFocus => widget.focusNode ?? _ownedSurfaceFocus;
  final _playFocus = FocusNode(debugLabel: 'Video play/pause');
  late final _tvControlNodes = [
    FocusNode(debugLabel: 'Video rewind'),
    _playFocus,
    FocusNode(debugLabel: 'Video forward'),
    FocusNode(debugLabel: 'Video quality'),
    FocusNode(debugLabel: 'Video speed'),
    FocusNode(debugLabel: 'Video favorite'),
    FocusNode(debugLabel: 'Video details'),
  ];

  bool get _hasFavoriteControl =>
      widget.favoriteListenable != null &&
      widget.isFavorite != null &&
      widget.onFavoritePressed != null;

  int get _detailsControlIndex => _hasFavoriteControl ? 6 : 5;

  bool get _isShorts => widget.interactionMode == VideoInteractionMode.shorts;

  Map<String, String> _resolveHeaders() => Map<String, String>.unmodifiable(
    widget.headersProvider?.call() ?? widget.headers,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PictureInPictureState.instance.addListener(_onPictureInPictureChanged);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appActive = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _resumePosition = widget.initialPosition;
    _streams = List<VideoStream>.of(widget.streams);
    _selectedStream = selectDefaultVideoStream(_streams);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tv = TvMode.of(context);
    final observer = PlaybackNavigation.of(context);
    final route = ModalRoute.of(context);
    if (observer != _routeObserver || route != _route) {
      _routeObserver?.unsubscribe(this);
      _routeObserver = observer;
      _route = route is PageRoute<dynamic> ? route : null;
      _routeActive = route?.isCurrent ?? true;
      if (_route != null) observer?.subscribe(this, _route!);
    }
    // Resolve the device mode before selecting the native video output.
    if (_generation == 0) {
      unawaited(_initialize(_selectedStream, initial: true));
    }
  }

  @override
  void didPushNext() {
    _routeActive = false;
    unawaited(_syncPlaybackVisibility());
  }

  @override
  void didPopNext() {
    _routeActive = true;
    unawaited(_syncPlaybackVisibility());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    unawaited(_syncPlaybackVisibility());
  }

  /// Closing the PiP window stops the activity before PiP mode ends, so the
  /// background check above still sees PiP and keeps playing. Re-check once
  /// the phase actually changes, or the audio would outlive the window.
  void _onPictureInPictureChanged() {
    if (mounted) unawaited(_syncPlaybackVisibility());
  }

  Future<void> _syncPlaybackVisibility() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (_canPlay && _playWhenReady) {
        await controller.play();
      } else {
        await controller.pause();
        _setKeepScreenOn(false);
        if (!controller.value.hasError) {
          _resumePosition = controller.value.position;
          widget.onPositionChanged(_resumePosition);
        }
      }
    } catch (error) {
      _recordPlayer('PLAYER visibility_error ${sanitizePlayerError(error)}');
    }
  }

  void _hideControls() {
    _hideControlsTimer?.cancel();
    if (_tv && _surfaceFocus.hasFocus) _surfaceFocus.requestFocus();
    if (mounted) setState(() => _controlsVisible = false);
  }

  void _setMenuOpen(bool open) {
    _menuOpen = open;
    if (open) _hideControlsTimer?.cancel();
  }

  void _focusControls() {
    final alreadyVisible = _controlsVisible;
    _showControlsTemporarily();
    if (alreadyVisible) {
      _playFocus.requestFocus();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controlsVisible) _playFocus.requestFocus();
    });
  }

  KeyEventResult _onRemoteKey(FocusNode node, KeyEvent event) {
    if (!_tv || widget.pictureInPicture || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (!_isShorts &&
        key == LogicalKeyboardKey.arrowDown &&
        (_surfaceFocus.hasPrimaryFocus || _error != null) &&
        widget.onBrowseRelated != null) {
      if (event is KeyDownEvent) {
        _hideControls();
        widget.onBrowseRelated!();
      }
      return KeyEventResult.handled;
    }
    if (_isShorts && _surfaceFocus.hasPrimaryFocus) {
      if (key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.arrowDown) {
        // Held keys repeat every ~50 ms; each Short would create and drop a
        // decoder, which exhausts hardware decoders on weak TVs.
        if (event is KeyDownEvent) {
          widget.onVerticalNavigation?.call(
            key == LogicalKeyboardKey.arrowUp ? -1 : 1,
          );
        }
        return KeyEventResult.handled;
      }
      // Keep the surface focused; ← leaves via the page FocusScope edge.
      if (key == LogicalKeyboardKey.arrowRight) {
        if (event is KeyDownEvent && !_menuOpen) {
          unawaited(_openShortsActions());
        }
        return KeyEventResult.handled;
      }
    }
    final activate =
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.space;
    final mediaToggle = key == LogicalKeyboardKey.mediaPlayPause;
    if (mediaToggle || (activate && _surfaceFocus.hasPrimaryFocus)) {
      if (event is KeyDownEvent) {
        if (_error != null) {
          unawaited(_retryPlayback());
        } else {
          unawaited(_isShorts ? _toggleShortsPlayback() : _togglePlayback());
        }
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause ||
        key == LogicalKeyboardKey.mediaStop) {
      if (event is KeyDownEvent) {
        final shouldPlay = key == LogicalKeyboardKey.mediaPlay;
        final value = _controller?.value;
        final playing = value == null || value.isBuffering
            ? _playWhenReady
            : value.isPlaying;
        if (playing != shouldPlay) {
          unawaited(_isShorts ? _toggleShortsPlayback() : _togglePlayback());
        }
      }
      return KeyEventResult.handled;
    }
    final seekBack =
        key == LogicalKeyboardKey.mediaRewind ||
        (!_isShorts &&
            _surfaceFocus.hasPrimaryFocus &&
            key == LogicalKeyboardKey.arrowLeft);
    final seekForward =
        key == LogicalKeyboardKey.mediaFastForward ||
        (!_isShorts &&
            _surfaceFocus.hasPrimaryFocus &&
            key == LogicalKeyboardKey.arrowRight);
    if (seekBack || seekForward) {
      unawaited(_seekRelative(seekBack ? -10 : 10));
      return KeyEventResult.handled;
    }
    if (!_isShorts &&
        _surfaceFocus.hasPrimaryFocus &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      if (event is KeyDownEvent) _focusControls();
      return KeyEventResult.handled;
    }
    if (_controlsVisible && !_isShorts) _showControlsTemporarily();
    return KeyEventResult.ignored;
  }

  Future<void> _openShortsActions() async {
    final open = widget.onOpenActions;
    if (open == null) return;
    _setMenuOpen(true);
    try {
      await open(_showTvQuality, _showTvSpeed);
    } finally {
      _setMenuOpen(false);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _surfaceFocus.requestFocus();
      }
    }
  }

  Future<void> _retryPlayback() async {
    _didRefreshStreams = false;
    await _initialize(_selectedStream);
  }

  @override
  void didUpdateWidget(covariant NativeVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pictureInPicture != widget.pictureInPicture) {
      unawaited(_syncPlaybackVisibility());
    }
    if (oldWidget.streams != widget.streams) {
      _streams = List<VideoStream>.of(widget.streams);
      _didRefreshStreams = false;
      if (!_streams.any((item) => item.url == _selectedStream.url)) {
        _selectedStream = selectDefaultVideoStream(_streams);
        unawaited(_initialize(_selectedStream));
      }
    }
  }

  Future<void> _initialize(
    VideoStream stream, {
    bool initial = false,
    bool recovery = false,
  }) async {
    final generation = ++_generation;
    if (!recovery) _failedStreamUrls.clear();
    _reportedPlaybackError = null;
    final previous = _controller;
    final previousValue = previous?.value;
    final position = _pendingSeekValue != null
        ? Duration(milliseconds: _pendingSeekValue!.round())
        : previousValue == null ||
              !previousValue.isInitialized ||
              previousValue.hasError
        ? _resumePosition
        : previousValue.position;
    _resumePosition = position;
    _playWhenReady = initial
        ? _playWhenReady
        : !_canPlay ||
              previousValue?.isBuffering == true ||
              previousValue?.hasError == true
        ? _playWhenReady
        : previousValue?.isPlaying ?? _playWhenReady;
    previous?.removeListener(_onTick);
    _seekQueue?.dispose();
    _seekQueue = null;
    _restartingShort = false;
    _resetSeekFeedback();
    setState(() {
      _controller = null;
      _loading = true;
      _error = null;
      _selectedStream = stream;
      _shortsPausedByUser = _isShorts && !_playWhenReady;
    });
    // Finish releasing the previous controller (and any outgoing player from
    // another Short/video route) before allocating a new hardware decoder.
    // Yield one microtask first so BuildOwner.finalizeTree() runs dispose() on
    // any outgoing widget replaced in the same frame before we check the gate.
    if (previous != null) await _enqueueDispose(previous);
    await Future<void>.microtask(() {});
    await _waitForPendingDispose();
    if (!mounted || generation != _generation) return;

    final candidates = streamFallbackOrder(
      stream,
      _streams,
    ).where((candidate) => !_failedStreamUrls.contains(candidate.url)).toList();
    Object? lastError;
    for (var attempt = 0; attempt < candidates.length; attempt++) {
      if (!mounted || generation != _generation) return;
      final candidate = candidates[attempt];
      final stopwatch = Stopwatch()..start();
      if (mounted) {
        setState(() {
          _selectedStream = candidate;
          _loading = true;
          _error = null;
        });
      }
      _recordPlayer(
        'PLAYER start ${describeVideoStream(candidate)} '
        'attempt=${attempt + 1}/${candidates.length}',
      );
      VideoPlayerController? failedController;
      try {
        final requestHeaders = _resolveHeaders();
        _lastRequestHeaders = requestHeaders;
        final controller = VideoPlayerController.networkUrl(
          Uri.parse(candidate.url),
          httpHeaders: requestHeaders,
          // On Android TV (notably 32-bit MediaTek BRAVIA), textureView forces
          // per-frame GPU detiling + EGLImage blitting (stuttering 1080p
          // 30/60fps Shorts and stalling HLS seeks). Native SurfaceView keeps
          // both standard TV videos and TV Shorts on the hardware video plane.
          viewType: _tv
              ? VideoViewType.platformView
              : VideoViewType.textureView,
          videoPlayerOptions: VideoPlayerOptions(
            preventsDisplaySleepDuringVideoPlayback: true,
            backBufferDurationMs: _isShorts ? 0 : 30000,
          ),
        );
        failedController = controller;
        final attemptTimeout =
            !candidate.isHls &&
                widget.initTimeout == const Duration(seconds: 15)
            ? const Duration(seconds: 30)
            : widget.initTimeout;
        await controller.initialize().timeout(attemptTimeout);
        if (!mounted || generation != _generation) {
          await _enqueueDispose(controller);
          return;
        }
        final duration = controller.value.duration;
        final startOffset = _effectiveStartPosition(duration);
        final safePosition =
            initial && position >= duration - const Duration(seconds: 8)
            ? startOffset
            : position > duration
            ? duration
            : position < startOffset
            ? startOffset
            : position;
        if (safePosition > Duration.zero) {
          await controller.seekTo(safePosition);
        }
        if (_isShorts && startOffset == Duration.zero) {
          await controller.setLooping(true);
        }
        await controller.setPlaybackSpeed(_speed);
        if (!mounted || generation != _generation) {
          await _enqueueDispose(controller);
          return;
        }
        _seekQueue = PlaybackSeekQueue(
          debounce: _tv ? const Duration(milliseconds: 180) : Duration.zero,
          seek: (position) async {
            if (controller != _controller) return;
            _recordPlayer('PLAYER seek target=${position.inSeconds}s');
            await controller.seekTo(position);
          },
          onSettled: (position) {
            if (!mounted || controller != _controller) return;
            _resumePosition = position;
            // Keep the preview until a playback tick confirms the new position.
            final seekGeneration = _seekGeneration;
            _seekFeedbackTimer?.cancel();
            _seekFeedbackTimer = Timer(
              const Duration(seconds: 8),
              () => _clearSeekFeedback(seekGeneration),
            );
          },
          onError: (error) {
            if (!mounted || controller != _controller) return;
            _recordPlayer('PLAYER seek_error ${sanitizePlayerError(error)}');
            _clearSeekFeedback(_seekGeneration);
          },
        );
        controller.addListener(_onTick);
        setState(() {
          _controller = controller;
          _loading = false;
          _error = null;
        });
        stopwatch.stop();
        if (attempt > 0) {
          _recordPlayer(
            'PLAYER fallback_ok from=${stream.quality} '
            'to=${candidate.quality}',
          );
        }
        _recordPlayer(
          'PLAYER ready ${describeVideoStream(candidate)} '
          'ms=${stopwatch.elapsedMilliseconds} '
          'duration=${controller.value.duration.inSeconds}s',
        );
        if (_playWhenReady && _canPlay) await controller.play();
        if (!mounted || generation != _generation) return;
        if (_tv &&
            ((initial && !_isShorts && widget.fullscreen) ||
                widget.autofocus)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                ModalRoute.of(context)?.isCurrent == true &&
                (widget.fullscreen ||
                    _surfaceFocus.enclosingScope?.hasFocus == true)) {
              _surfaceFocus.requestFocus();
            }
          });
          WidgetsBinding.instance.ensureVisualUpdate();
        }
        if (!_isShorts) _showControlsTemporarily();
        return;
      } catch (error) {
        stopwatch.stop();
        if (!mounted || generation != _generation) {
          if (failedController != null) await _enqueueDispose(failedController);
          return;
        }
        if (failedController == _controller) {
          _controller?.removeListener(_onTick);
          _controller = null;
          _seekQueue?.dispose();
          _seekQueue = null;
        }
        lastError = error;
        _failedStreamUrls.add(candidate.url);
        _recordPlayer(
          'PLAYER init_error ${describeVideoStream(candidate)} '
          'ms=${stopwatch.elapsedMilliseconds} '
          'error=${sanitizePlayerError(error)}',
        );
        if (failedController != null) await _enqueueDispose(failedController);
      }
    }

    if (!mounted || generation != _generation) return;
    if (await _tryRefreshStreams(generation)) return;
    _setKeepScreenOn(false);
    final tried = candidates.map((item) => item.quality).join('/');
    setState(() {
      _controller = null;
      _loading = false;
      _error =
          'Не удалось запустить поток ($tried). '
          '${lastError == null ? '' : 'Проверьте сеть или выберите другое качество.'}';
    });
  }

  Future<bool> _tryRefreshStreams(int generation) async {
    final refresh = widget.onRefreshStreams;
    if (_didRefreshStreams || refresh == null) return false;
    _didRefreshStreams = true;
    _recordPlayer('PLAYER refresh_streams');
    try {
      final previousHeaders = _lastRequestHeaders;
      final fresh = await refresh();
      if (!mounted || generation != _generation || fresh.isEmpty) return false;
      final urls = _streams.map((stream) => stream.url).toSet();
      final hasNewStream = fresh.any((stream) => !urls.contains(stream.url));
      final nextHeaders = _resolveHeaders();
      final headersChanged = !mapEquals(previousHeaders, nextHeaders);
      if (!hasNewStream && !headersChanged) return false;
      _streams = List<VideoStream>.of(fresh);
      if (headersChanged) _failedStreamUrls.clear();
      final untried = _streams
          .where((stream) => !_failedStreamUrls.contains(stream.url))
          .toList(growable: false);
      if (untried.isEmpty) return false;
      final next = selectDefaultVideoStream(untried);
      await _initialize(next, recovery: true);
      return true;
    } catch (error) {
      _recordPlayer(
        'PLAYER refresh_streams_error ${sanitizePlayerError(error)}',
      );
      return false;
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
        _failedStreamUrls.add(_selectedStream.url);
        final fallback = streamFallbackOrder(_selectedStream, _streams)
            .where((stream) => !_failedStreamUrls.contains(stream.url))
            .firstOrNull;
        if (fallback != null) {
          _recordPlayer('PLAYER runtime_fallback to=${fallback.quality}');
          unawaited(_initialize(fallback, recovery: true));
          return;
        }
        final generation = _generation;
        unawaited(() async {
          if (await _tryRefreshStreams(generation)) return;
          _setKeepScreenOn(false);
          if (mounted && generation == _generation) {
            setState(() => _error = 'Воспроизведение потока прервано.');
          }
        }());
      }
      return;
    }
    if (!value.isInitialized) return;
    _resumePosition = value.position;
    _setKeepScreenOn(value.isPlaying && _canPlay);
    if (_isShorts &&
        value.isCompleted &&
        _playWhenReady &&
        _canPlay &&
        !_restartingShort) {
      final startOffset = _effectiveStartPosition(value.duration);
      _restartingShort = true;
      unawaited(_restartShortAt(controller, startOffset));
    }
    final pendingSeekValue = _pendingSeekValue;
    if (pendingSeekValue != null &&
        _seekQueue?.hasPending != true &&
        !value.isBuffering &&
        (controller.value.position.inMilliseconds - pendingSeekValue).abs() <=
            1200) {
      _clearSeekFeedback(_seekGeneration);
    }
    final second = controller.value.position.inSeconds;
    if (second >= 0 && (second - _lastReportedSecond).abs() >= 10) {
      _resumePosition = controller.value.position;
      _lastReportedSecond = second;
      widget.onPositionChanged(controller.value.position);
    }
  }

  void _setKeepScreenOn(bool enabled) {
    if (_keepScreenOn == enabled) return;
    _keepScreenOn = enabled;
    unawaited(DisplayWakeLock.setEnabled(enabled, owner: this));
  }

  void _recordPlayer(String message) {
    unawaited(NetworkDiagnostics.record(message));
  }

  void _showControlsTemporarily() {
    if (!mounted) return;
    _hideControlsTimer?.cancel();
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    final controller = _controller;
    if (controller?.value.isPlaying == true && !_menuOpen && !_scrubbing) {
      _hideControlsTimer = Timer(const Duration(seconds: 3), () {
        if (_tv && _tvControlNodes.any((node) => node.hasFocus)) return;
        if (mounted) _hideControls();
      });
    }
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideControls();
    } else {
      _showControlsTemporarily();
    }
  }

  Future<void> _togglePlayback() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.hasError) {
      _playWhenReady = !_playWhenReady;
      return;
    }
    try {
      if (controller.value.isPlaying ||
          (controller.value.isBuffering && _playWhenReady)) {
        _playWhenReady = false;
        await controller.pause();
        if (!mounted) return;
        _hideControlsTimer?.cancel();
        setState(() => _controlsVisible = true);
      } else {
        _playWhenReady = true;
        if (_canPlay) await controller.play();
        if (!mounted) return;
        _showControlsTemporarily();
      }
    } catch (error) {
      _recordPlayer('PLAYER toggle_error ${sanitizePlayerError(error)}');
    }
  }

  Future<void> _toggleShortsPlayback() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.hasError) {
      _playWhenReady = !_playWhenReady;
      if (mounted) setState(() => _shortsPausedByUser = !_playWhenReady);
      return;
    }

    if (controller.value.isPlaying) {
      _playWhenReady = false;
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
      _playWhenReady = true;
      if (_canPlay) {
        final value = controller.value;
        if (value.isCompleted ||
            (value.duration > Duration.zero &&
                value.position >= value.duration)) {
          final startOffset = _effectiveStartPosition(value.duration);
          if (startOffset > Duration.zero) {
            await controller.seekTo(startOffset);
          }
        }
        await controller.play();
      }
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
    ++_seekGeneration;
    final positionInMilliseconds = position.inMilliseconds.toDouble();

    _seekFeedbackTimer?.cancel();
    _pendingSeekValue = positionInMilliseconds;
    _positionOverride.value = positionInMilliseconds;
    _showControlsTemporarily();

    _seekQueue?.request(position);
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
    try {
      await _controller?.setPlaybackSpeed(speed);
    } catch (error) {
      _recordPlayer('PLAYER speed_error ${sanitizePlayerError(error)}');
    }
    if (!mounted) return;
    setState(() {});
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
    WidgetsBinding.instance.removeObserver(this);
    PictureInPictureState.instance.removeListener(_onPictureInPictureChanged);
    _routeObserver?.unsubscribe(this);
    _generation++;
    _setKeepScreenOn(false);
    _hideControlsTimer?.cancel();
    _seekFeedbackTimer?.cancel();
    _seekQueue?.dispose();
    _positionOverride.dispose();
    _ownedSurfaceFocus.dispose();
    for (final node in _tvControlNodes) {
      node.dispose();
    }
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_onTick);
      final value = controller.value;
      if (value.isInitialized && !value.hasError) {
        widget.onPositionChanged(value.position);
      } else if (_resumePosition > Duration.zero) {
        widget.onPositionChanged(_resumePosition);
      }
      unawaited(_enqueueDispose(controller));
    } else if (_resumePosition > Duration.zero) {
      widget.onPositionChanged(_resumePosition);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaAspectRatio = _mediaAspectRatio;
    final surface = Focus(
      focusNode: _surfaceFocus,
      canRequestFocus: _tv && !widget.pictureInPicture,
      autofocus: _tv && (!_isShorts || widget.autofocus),
      onKeyEvent: _onRemoteKey,
      child: GestureDetector(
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
              // Always paint the initialized VideoPlayer directly (never wrap
              // in opacity: 0, which skips painting TextureLayer/SurfaceView
              // and can stall frames so audio plays with no video).
              if (_controller != null && _controller!.value.isInitialized)
                ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: _controller!,
                  builder: (context, value, child) {
                    final ratio =
                        value.aspectRatio.isFinite && value.aspectRatio > 0
                        ? value.aspectRatio
                        : _selectedStream.aspectRatio > 0
                        ? _selectedStream.aspectRatio
                        : 16 / 9;
                    return Center(
                      child: AspectRatio(aspectRatio: ratio, child: child),
                    );
                  },
                  child: VideoPlayer(_controller!, key: ValueKey(_controller)),
                )
              else if (widget.posterUrl.isNotEmpty && !_isShorts)
                Center(
                  child: AspectRatio(
                    aspectRatio: mediaAspectRatio,
                    child: CachedNetworkImage(
                      imageUrl: widget.posterUrl,
                      httpHeaders: VideoCard.imageHeaders,
                      fit: BoxFit.cover,
                      fadeInDuration: Duration.zero,
                      errorWidget: (_, _, _) => const SizedBox.shrink(),
                    ),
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
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              autofocus: _tv,
                              onPressed: () => unawaited(_retryPlayback()),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Повторить'),
                            ),
                            if (_tv && _streams.length > 1)
                              FilledButton.tonalIcon(
                                onPressed: () => unawaited(_showTvQuality()),
                                icon: const Icon(Icons.high_quality_outlined),
                                label: const Text('Качество'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              if (_controller != null &&
                  _error == null &&
                  !widget.pictureInPicture &&
                  !_isShorts)
                _tv ? _buildTvControls() : _buildPhoneControls(),
              if (_controller != null &&
                  _error == null &&
                  !widget.pictureInPicture &&
                  _isShorts &&
                  _shortsPausedByUser)
                _buildShortsPauseIndicator(),
            ],
          ),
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

  Duration _effectiveStartPosition(Duration duration) {
    final skip = widget.skipIntroDuration;
    if (skip <= Duration.zero) return Duration.zero;
    if (duration <= skip + const Duration(seconds: 3)) return Duration.zero;
    return skip;
  }

  Future<void> _restartShortAt(
    VideoPlayerController controller,
    Duration target,
  ) async {
    try {
      // Let video_player's completion handler finish its internal pause/seek first.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted ||
          !identical(controller, _controller) ||
          !_playWhenReady ||
          !_canPlay) {
        return;
      }
      await controller.seekTo(target);
      if (!mounted ||
          !identical(controller, _controller) ||
          !_playWhenReady ||
          !_canPlay) {
        return;
      }
      await controller.play();
    } catch (error) {
      _recordPlayer('PLAYER shorts_loop_error ${sanitizePlayerError(error)}');
    } finally {
      if (identical(controller, _controller)) {
        _restartingShort = false;
      }
    }
  }

  double get _mediaAspectRatio {
    final controllerRatio = _controller?.value.aspectRatio ?? 0;
    if (controllerRatio.isFinite && controllerRatio > 0) {
      return controllerRatio;
    }
    final streamRatio = _selectedStream.aspectRatio;
    return streamRatio > 0 ? streamRatio : 16 / 9;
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
}
