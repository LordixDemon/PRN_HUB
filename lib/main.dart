import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'src/app.dart';
import 'src/core/native_platform.dart';
import 'src/data/local_library.dart';
import 'src/data/pornhub_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DeviceProfile.initialize();
  if (DeviceProfile.isTelevision) {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    // TV boxes have 1.5-2 GB of RAM shared with the video decoder. A card
    // thumbnail is ~0.8 MB decoded; 64 MB still holds about 80 of them.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;
  }
  await SystemChrome.setEnabledSystemUIMode(
    DeviceProfile.isTelevision
        ? SystemUiMode.immersiveSticky
        : SystemUiMode.edgeToEdge,
  );
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  final libraryFuture = LocalLibrary.load();
  await SystemNavigation.initialize();
  final library = await libraryFuture;
  final client = PornhubClient(
    networkLog: (message) => unawaited(NetworkDiagnostics.record(message)),
  );
  runApp(PrnHubApp(client: client, library: library));
}
