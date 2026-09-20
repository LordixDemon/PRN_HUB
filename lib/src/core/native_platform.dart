import 'package:flutter/services.dart';

const _platformChannel = MethodChannel('app.prnhub/player');

abstract final class DisplayWakeLock {
  static Future<void> setEnabled(bool enabled) async {
    try {
      await _platformChannel.invokeMethod<void>('setKeepScreenOn', enabled);
    } on MissingPluginException {
      // Widget tests do not host the Android activity channel.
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
