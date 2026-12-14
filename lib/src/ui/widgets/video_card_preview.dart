import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/playback_navigation.dart';
import '../../core/site_profile.dart';
import '../../core/tv_mode.dart';
import '../../data/models.dart';

/// A focused TV thumbnail plays one silent preview after a short dwell.
class VideoCardPreview extends StatefulWidget {
  const VideoCardPreview({
    required this.video,
    required this.child,
    this.headersProvider,
    super.key,
  });

  final VideoSummary video;
  final Widget child;
  final Map<String, String> Function(String pageUrl)? headersProvider;

  @override
  State<VideoCardPreview> createState() => _VideoCardPreviewState();
}

class _VideoCardPreviewState extends State<VideoCardPreview>
    with RouteAware, WidgetsBindingObserver {
  Timer? _delay;
  Timer? _loadTimeout;
  VideoPlayerController? _controller;
  RouteObserver<PageRoute<dynamic>>? _observer;
  PageRoute<dynamic>? _route;
  FocusNode? _focus;
  var _visible = false;
  var _routeActive = true;
  var _appActive = true;
  var _failed = false;
  var _showVideo = false;
  var _generation = 0;

  Uri? get _previewUri {
    final raw = widget.video.previewUrl?.trim() ?? '';
    if (raw.isEmpty) return null;
    final reference = Uri.tryParse(raw);
    if (reference == null) return null;
    final uri = SiteProfile.canonicalize(
      Uri.parse(SiteProfile.origin).resolveUri(reference),
    );
    if (!uri.hasAuthority || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    return uri;
  }

  bool get _active =>
      (_focus?.hasFocus ?? false) && _visible && _routeActive && _appActive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appActive = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final focus = Focus.maybeOf(context);
    if (focus != _focus) {
      _focus?.removeListener(_syncPreview);
      _focus = focus;
      focus?.addListener(_syncPreview);
    }
    _visible = TvMode.of(context) && TickerMode.valuesOf(context).enabled;
    final observer = PlaybackNavigation.of(context);
    final route = ModalRoute.of(context);
    if (observer != _observer || route != _route) {
      _observer?.unsubscribe(this);
      _observer = observer;
      _route = route is PageRoute<dynamic> ? route : null;
      if (_route != null) observer?.subscribe(this, _route!);
    }
    _routeActive = route?.isCurrent ?? true;
    _syncPreview();
  }

  @override
  void didUpdateWidget(VideoCardPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video.previewUrl != widget.video.previewUrl ||
        oldWidget.video.pageUrl != widget.video.pageUrl) {
      _stopPreview();
      _failed = false;
      _syncPreview();
    }
  }

  @override
  void didPushNext() {
    _routeActive = false;
    _syncPreview();
  }

  @override
  void didPopNext() {
    _routeActive = true;
    _syncPreview();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    _syncPreview();
  }

  void _syncPreview() {
    if (!_active || _previewUri == null) {
      _stopPreview();
      _failed = false;
      return;
    }
    if (_failed || _delay != null || _controller != null) return;
    _delay = Timer(const Duration(milliseconds: 500), () {
      _delay = null;
      if (_active) unawaited(_startPreview());
    });
  }

  bool _isCurrent(int generation, VideoPlayerController controller) =>
      mounted &&
      _active &&
      generation == _generation &&
      identical(_controller, controller);

  Future<void> _startPreview() async {
    final uri = _previewUri;
    if (uri == null) return;
    final generation = ++_generation;
    final headers =
        widget.headersProvider?.call(widget.video.pageUrl) ??
        SiteProfile.playerHeaders(widget.video.pageUrl);
    final controller = VideoPlayerController.networkUrl(
      uri,
      httpHeaders: headers,
      videoPlayerOptions: VideoPlayerOptions(
        mixWithOthers: true,
        preventsDisplaySleepDuringVideoPlayback: false,
      ),
    );
    _controller = controller;
    controller.addListener(_onPlayerChanged);
    // Unlike Future.timeout, this timer can also be cancelled on focus loss.
    _loadTimeout = Timer(const Duration(seconds: 10), () {
      _failed = true;
      _stopPreview();
    });
    try {
      // Apply silence before initialization, including the first native frame.
      await Future.wait([
        controller.setVolume(0),
        controller.setLooping(true),
        controller.initialize(),
      ]);
      if (!mounted || !_isCurrent(generation, controller)) return;
      _loadTimeout?.cancel();
      _loadTimeout = null;
      await controller.play();
      if (!mounted || !_isCurrent(generation, controller)) return;
      setState(() => _showVideo = true);
    } catch (_) {
      if (!mounted || !_isCurrent(generation, controller)) return;
      _failed = true;
      _stopPreview();
    }
  }

  void _onPlayerChanged() {
    if (_controller?.value.hasError != true) return;
    _failed = true;
    _stopPreview();
  }

  void _stopPreview({bool notify = true}) {
    _generation++;
    _delay?.cancel();
    _delay = null;
    _loadTimeout?.cancel();
    _loadTimeout = null;
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_onPlayerChanged);
      unawaited(_release(controller));
    }
    if (_showVideo) {
      _showVideo = false;
      if (notify && mounted) setState(() {});
    }
  }

  Future<void> _release(VideoPlayerController controller) async {
    try {
      await controller.pause();
    } catch (_) {
      // A failed or still-initializing preview still needs disposal.
    }
    try {
      await controller.dispose();
    } catch (_) {
      // Preview failures leave the original thumbnail in place.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus?.removeListener(_syncPreview);
    _observer?.unsubscribe(this);
    _stopPreview(notify: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_showVideo && controller != null)
          IgnorePointer(
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: controller.value.size.width,
                  height: controller.value.size.height,
                  child: VideoPlayer(controller),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
