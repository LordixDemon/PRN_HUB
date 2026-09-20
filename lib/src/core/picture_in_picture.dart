import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

enum PictureInPicturePhase { inactive, preparing, active }

class PictureInPictureState extends ChangeNotifier {
  PictureInPictureState._() {
    channel.setMethodCallHandler(_handleNativeCall);
  }

  static const channel = MethodChannel('app.prnhub/picture_in_picture');
  static final instance = PictureInPictureState._();

  var _phase = PictureInPicturePhase.inactive;
  Future<bool>? _entry;

  PictureInPicturePhase get phase => _phase;
  bool get active => _phase == PictureInPicturePhase.active;
  bool get videoOnly => _phase != PictureInPicturePhase.inactive;

  Future<bool> enter({required double aspectRatio}) {
    final pending = _entry;
    if (pending != null) return pending;

    late final Future<bool> operation;
    operation = _enter(aspectRatio).whenComplete(() {
      if (identical(_entry, operation)) _entry = null;
    });
    _entry = operation;
    return operation;
  }

  Future<bool> _enter(double requestedAspectRatio) async {
    if (active) return true;

    _setPhase(PictureInPicturePhase.preparing);

    // Paint the video-only layout before Android starts shrinking the activity.
    await SchedulerBinding.instance.endOfFrame;
    if (_phase != PictureInPicturePhase.preparing) return false;

    final aspectRatio = requestedAspectRatio.clamp(0.45, 2.35);
    try {
      final entered =
          await channel.invokeMethod<bool>('enterPictureInPicture', {
            'width': (aspectRatio * 1000).round(),
            'height': 1000,
          }) ??
          false;
      _setPhase(
        entered ? PictureInPicturePhase.active : PictureInPicturePhase.inactive,
      );
      return entered;
    } catch (_) {
      _setPhase(PictureInPicturePhase.inactive);
      rethrow;
    }
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method != 'pictureInPictureChanged') return;
    _setPhase(
      call.arguments == true
          ? PictureInPicturePhase.active
          : PictureInPicturePhase.inactive,
    );
  }

  void _setPhase(PictureInPicturePhase phase) {
    if (_phase == phase) return;
    _phase = phase;
    notifyListeners();
  }
}
