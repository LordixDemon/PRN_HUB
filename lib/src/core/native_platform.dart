import 'package:flutter/services.dart';

const _platformChannel = MethodChannel('app.prnhub/player');

abstract final class DeviceProfile {
  static bool isTelevision = const bool.fromEnvironment('TV_MODE');

  static Future<void> initialize() async {
    if (isTelevision) return;
    try {
      isTelevision =
          await _platformChannel.invokeMethod<bool>('isTelevision') ?? false;
    } on MissingPluginException {
      // Non-Android hosts can opt in with --dart-define=TV_MODE=true.
    } on PlatformException {
      // Capability detection must not prevent startup.
    }
  }
}

abstract final class DisplayWakeLock {
  static final _owners = <Object>{};
  static final _defaultOwner = Object();

  static Future<void> setEnabled(bool enabled, {Object? owner}) async {
    final wasEnabled = _owners.isNotEmpty;
    if (enabled) {
      _owners.add(owner ?? _defaultOwner);
    } else {
      _owners.remove(owner ?? _defaultOwner);
    }
    if (wasEnabled == _owners.isNotEmpty) return;
    try {
      await _platformChannel.invokeMethod<void>(
        'setKeepScreenOn',
        _owners.isNotEmpty,
      );
    } on MissingPluginException {
      // Widget tests do not host the Android activity channel.
    } on PlatformException {
      // Display policy must not interrupt playback.
    }
  }
}

abstract final class SystemNavigation {
  static var _usesOnScreenButtons = false;

  static bool get usesOnScreenButtons => _usesOnScreenButtons;

  static Future<void> initialize() async {
    try {
      _usesOnScreenButtons =
          await _platformChannel.invokeMethod<bool>(
            'usesOnScreenNavigationButtons',
          ) ??
          false;
    } on MissingPluginException {
      // Widget tests and non-Android platforms do not host this channel.
    } on PlatformException {
      // Runs before runApp: a vendor quirk must not keep the app on splash.
    }
  }
}

abstract final class NetworkDiagnostics {
  static Future<void> record(String message) async {
    try {
      await _platformChannel.invokeMethod<void>('logNetworkEvent', message);
    } catch (_) {
      // Tests and non-Android platforms may not have a services binding.
      // Diagnostics must never interfere with the request itself.
    }
  }
}
