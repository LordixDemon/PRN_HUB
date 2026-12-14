import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

/// Share of the width that holds picture rather than baked-in side bars, for
/// an RGBA image of [width]×[height]. Returns 1 when there are no bars.
///
/// Vertical videos get 16:9 thumbnails with black pillars drawn into the
/// image itself, so they can only be found by looking at the pixels.
double letterboxContentFraction(Uint8List rgba, int width, int height) {
  if (width < 8 || height < 2 || rgba.length < width * height * 4) return 1;

  bool isBar(int x) {
    var dark = 0;
    for (var y = 0; y < height; y++) {
      final i = (y * width + x) * 4;
      if (rgba[i] < 28 && rgba[i + 1] < 28 && rgba[i + 2] < 28) dark++;
    }
    return dark >= height * 0.92;
  }

  var left = 0;
  while (left < width && isBar(left)) {
    left++;
  }
  if (left == width) return 1; // An all-dark frame is not letterboxed.
  var right = 0;
  while (right < width - left && isBar(width - 1 - right)) {
    right++;
  }

  final minimum = (width * 0.08).ceil();
  final symmetric = (left - right).abs() <= (width * 0.04).ceil() + 1;
  if (left < minimum || right < minimum || !symmetric) return 1;
  return (width - left - right) / width;
}

/// Shows [child] as is, or, when the thumbnail has side bars, replaces the
/// bars with a soft, darkened enlargement of the picture itself.
///
/// The "blur" is a 24px-wide decode stretched to the card: no GPU filter, so
/// it stays cheap on TV hardware.
class LetterboxAwareThumbnail extends StatefulWidget {
  const LetterboxAwareThumbnail({
    required this.imageUrl,
    required this.headers,
    required this.child,
    super.key,
  });

  final String imageUrl;
  final Map<String, String> headers;
  final Widget child;

  /// Seeds the measured content share for [url], as if it had been probed.
  @visibleForTesting
  static void debugRememberFraction(String url, double fraction) =>
      _LetterboxAwareThumbnailState._fractions[url] = fraction;

  @visibleForTesting
  static void debugResetCache() {
    _LetterboxAwareThumbnailState._fractions.clear();
    for (final job in _LetterboxAwareThumbnailState._measureQueue) {
      job.cancel();
    }
    _LetterboxAwareThumbnailState._measureQueue.clear();
  }

  @override
  State<LetterboxAwareThumbnail> createState() =>
      _LetterboxAwareThumbnailState();
}

class _QueuedMeasure {
  _QueuedMeasure({required this.image, required this.run});

  final ui.Image image;
  final Future<void> Function() run;
  var _cancelled = false;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    image.dispose();
  }
}

class _LetterboxAwareThumbnailState extends State<LetterboxAwareThumbnail> {
  static const _probeWidth = 64;
  static const _backgroundWidth = 24;
  static const _cacheLimit = 400;
  static const _maxQueuedMeasures = 12;
  static final _fractions = <String, double>{};

  ImageStream? _stream;
  ImageStreamListener? _listener;
  double? _fraction;

  @override
  void initState() {
    super.initState();
    _probe();
  }

  @override
  void didUpdateWidget(covariant LetterboxAwareThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _stopListening();
      _fraction = null;
      _probe();
    }
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  ImageProvider _provider(int width) => ResizeImage(
    CachedNetworkImageProvider(widget.imageUrl, headers: widget.headers),
    width: width,
    policy: ResizeImagePolicy.fit,
  );

  void _probe() {
    final url = widget.imageUrl;
    if (url.isEmpty) return;
    final known = _fractions[url];
    if (known != null) {
      _fraction = known;
      return;
    }
    final stream = _provider(_probeWidth).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) {
      _stopListening();
      final image = info.image.clone();
      info.dispose();
      _enqueueMeasure(
        _QueuedMeasure(image: image, run: () => _measure(url, image)),
      );
    }, onError: (_, _) => _stopListening());
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  /// Reading pixels back from the GPU stalls the raster thread; done for every
  /// card at once it pushed the 99th percentile raster time past one frame
  /// while scrolling. Measurements run one at a time, only when idle, and the
  /// queue is bounded so scrolled-past textures are released promptly.
  static final _measureQueue = <_QueuedMeasure>[];
  static var _draining = false;

  static void _enqueueMeasure(_QueuedMeasure job) {
    while (_measureQueue.length >= _maxQueuedMeasures) {
      _measureQueue.removeAt(0).cancel();
    }
    _measureQueue.add(job);
    if (_draining) return;
    _draining = true;
    unawaited(_drain());
  }

  static Future<void> _drain() async {
    try {
      while (_measureQueue.isNotEmpty) {
        final job = _measureQueue.removeAt(0);
        if (job._cancelled) continue;
        final started = await SchedulerBinding.instance
            .scheduleTask<Future<void>>(job.run, Priority.idle);
        await started;
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> _measure(String url, ui.Image image) async {
    if (!mounted || widget.imageUrl != url || _fractions.containsKey(url)) {
      image.dispose();
      return;
    }
    var fraction = 1.0;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data != null) {
        fraction = letterboxContentFraction(
          data.buffer.asUint8List(),
          image.width,
          image.height,
        );
      }
    } catch (_) {
      // Unreadable pixels: show the thumbnail as it is.
    } finally {
      image.dispose();
    }
    _fractions[url] = fraction;
    while (_fractions.length > _cacheLimit) {
      _fractions.remove(_fractions.keys.first);
    }
    if (mounted && widget.imageUrl == url) {
      setState(() => _fraction = fraction);
    }
  }

  void _stopListening() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  Widget build(BuildContext context) {
    final fraction = _fraction;
    if (fraction == null || fraction >= 0.85) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: Transform.scale(
            scale: 1 / fraction,
            child: Image(
              image: _provider(_backgroundWidth),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
            ),
          ),
        ),
        const ColoredBox(color: Color(0x73000000)),
        ClipRect(clipper: _CenterClipper(fraction), child: widget.child),
      ],
    );
  }
}

class _CenterClipper extends CustomClipper<Rect> {
  const _CenterClipper(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromCenter(
    center: size.center(Offset.zero),
    width: size.width * fraction,
    height: size.height,
  );

  @override
  bool shouldReclip(_CenterClipper oldClipper) =>
      oldClipper.fraction != fraction;
}
