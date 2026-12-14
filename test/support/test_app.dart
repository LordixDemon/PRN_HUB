import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/app.dart';
import 'package:prn_hub/src/core/app_theme.dart';
import 'package:prn_hub/src/core/playback_navigation.dart';
import 'package:prn_hub/src/core/tv_mode.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:prn_hub/src/ui/widgets/tv_focus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_client.dart';

/// Loads a fresh [LocalLibrary] backed by mock [SharedPreferences] and
/// schedules disposal via [addTearDown].
Future<LocalLibrary> loadEmptyLibrary({
  Map<String, Object> initialValues = const {},
}) async {
  SharedPreferences.setMockInitialValues(initialValues);
  final library = await LocalLibrary.load();
  addTearDown(library.dispose);
  return library;
}

/// Configures a test viewport [size] (at DPR 1.0) and optional [textScale],
/// automatically restoring defaults in [addTearDown].
void configureTestView(
  WidgetTester tester, {
  Size? size,
  double? textScale,
  bool disableAnimations = false,
}) {
  if (size != null) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }
  if (textScale != null) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (disableAnimations) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
}

/// Pumps [PrnHubApp] with sensible defaults and clean tearDown management.
Future<({PornhubClient client, LocalLibrary library})> pumpPrnHubApp(
  WidgetTester tester, {
  PornhubClient? client,
  LocalLibrary? library,
  bool television = false,
  Size? surfaceSize,
  bool settle = true,
}) async {
  if (surfaceSize != null) {
    await tester.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  final ownsClient = client == null;
  final resolvedClient = client ?? FakePornhubClient();
  if (ownsClient) addTearDown(resolvedClient.close);
  final resolvedLibrary = library ?? await loadEmptyLibrary();
  await tester.pumpWidget(
    PrnHubApp(
      client: resolvedClient,
      library: resolvedLibrary,
      television: television,
      disposeDependencies: false,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return (client: resolvedClient, library: resolvedLibrary);
}

/// Pumps a standalone screen or widget inside a configured [MaterialApp] with
/// theme, [TvMode], optional [tvShortcuts], [PlaybackNavigation], surface size,
/// and text scale, with automatic tearDown cleanup.
Future<void> pumpTestScreen(
  WidgetTester tester,
  Widget child, {
  bool television = false,
  bool wrapInScaffold = false,
  bool useTvShortcuts = false,
  bool includePlaybackObserver = false,
  RouteObserver<PageRoute<dynamic>>? playbackObserver,
  GlobalKey<NavigatorState>? navigatorKey,
  Size? surfaceSize,
  Size? physicalSize,
  double? textScale,
  bool disableAnimations = false,
  bool settle = false,
}) async {
  if (surfaceSize != null) {
    await tester.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  configureTestView(
    tester,
    size: physicalSize,
    textScale: textScale,
    disableAnimations: disableAnimations,
  );

  final observer =
      playbackObserver ??
      (includePlaybackObserver ? PlaybackRouteObserver() : null);

  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigatorKey,
      navigatorObservers: [?observer],
      theme: television ? AppTheme.television : AppTheme.dark,
      shortcuts: (television || useTvShortcuts) ? tvShortcuts : null,
      builder: (context, content) {
        var result = content!;
        if (observer != null) {
          result = PlaybackNavigation(observer: observer, child: result);
        }
        return TvMode(enabled: television, child: result);
      },
      home: wrapInScaffold ? Scaffold(body: child) : child,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

/// Sends a remote/keyboard key event and pumps [settleDelay] plus one frame.
Future<void> sendRemoteKey(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  Duration settleDelay = const Duration(milliseconds: 250),
}) async {
  await tester.sendKeyEvent(key);
  await tester.pump(settleDelay);
  await tester.pump();
}

/// Unmounts the current widget tree cleanly so timers/controllers dispose
/// before test tearDown finishes.
Future<void> unmountApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

/// A card sized identically to a 215px-wide catalog grid column.
class TestGridCell extends StatelessWidget {
  const TestGridCell({required this.child, this.width = 215, super.key});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: VideoCard.tileExtent(context, width),
    child: child,
  );
}
