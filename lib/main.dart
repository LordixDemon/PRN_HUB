import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/app.dart';
import 'src/core/native_platform.dart';
import 'src/data/local_library.dart';
import 'src/data/pornhub_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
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
