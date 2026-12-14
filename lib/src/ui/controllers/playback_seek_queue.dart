import 'dart:async';

/// Coalesces a burst of remote presses and keeps native seeks in order.
class PlaybackSeekQueue {
  PlaybackSeekQueue({
    required this.seek,
    required this.onSettled,
    required this.onError,
    this.debounce = Duration.zero,
  });

  final Future<void> Function(Duration position) seek;
  final void Function(Duration position) onSettled;
  final void Function(Object error) onError;
  final Duration debounce;
  Timer? _timer;
  Duration? _queued;
  bool _busy = false;
  bool _disposed = false;

  bool get hasPending => _busy || _queued != null;

  void request(Duration position) {
    if (_disposed) return;
    _queued = position;
    _timer?.cancel();
    _timer = Timer(debounce, () {
      _timer = null;
      unawaited(_flush());
    });
  }

  Future<void> _flush() async {
    if (_disposed || _busy || _queued == null) return;
    final position = _queued!;
    _queued = null;
    _busy = true;
    Object? failure;
    try {
      await seek(position);
    } catch (error) {
      failure = error;
    } finally {
      _busy = false;
    }
    if (_disposed) return;
    if (_queued == null) {
      if (failure == null) {
        onSettled(position);
      } else {
        onError(failure);
      }
    } else if (_timer == null) {
      unawaited(_flush());
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _queued = null;
  }
}
