import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/app_theme.dart';
import 'core/native_platform.dart';
import 'core/playback_navigation.dart';
import 'core/tv_mode.dart';
import 'data/local_library.dart';
import 'data/pornhub_client.dart';
import 'ui/app_shell.dart';
import 'ui/widgets/system_navigation_inset.dart';
import 'ui/widgets/tv_focus.dart';

class PrnHubApp extends StatefulWidget {
  const PrnHubApp({
    required this.client,
    required this.library,
    this.television,
    this.disposeDependencies = true,
    super.key,
  });

  final PornhubClient client;
  final LocalLibrary library;
  final bool? television;

  /// Whether this root widget owns [client] and [library] and should close/
  /// dispose them when unmounted. Set to `false` when sharing instances across
  /// app rebuilds or owning them in a caller/test tearDown.
  final bool disposeDependencies;

  @override
  State<PrnHubApp> createState() => _PrnHubAppState();
}

class _PrnHubAppState extends State<PrnHubApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _playbackObserver = PlaybackRouteObserver();

  Future<void> _goBack() async {
    final navigator = _navigatorKey.currentState;
    if (navigator != null && !await navigator.maybePop()) {
      await SystemNavigator.pop();
    }
  }

  @override
  void dispose() {
    if (widget.disposeDependencies) {
      widget.client.close();
      widget.library.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tv = widget.television ?? DeviceProfile.isTelevision;
    return MaterialApp(
      navigatorKey: _navigatorKey,
      navigatorObservers: [_playbackObserver],
      title: 'PRN Hub',
      debugShowCheckedModeBanner: false,
      theme: tv ? AppTheme.television : AppTheme.dark,
      actions: tv
          ? {
              ...WidgetsApp.defaultActions,
              TvBackIntent: CallbackAction<TvBackIntent>(
                onInvoke: (_) {
                  return _goBack();
                },
              ),
            }
          : null,
      builder: (context, child) => TvMode(
        enabled: tv,
        child: PlaybackNavigation(
          observer: _playbackObserver,
          child: Shortcuts(
            shortcuts: tv ? tvShortcuts : const {},
            child: FocusTraversalGroup(
              // Overscan is applied by AppShell / secondary pages, not here —
              // fullscreen TV video must stay edge-to-edge.
              child: tv
                  ? (child ?? const SizedBox.shrink())
                  : SystemNavigationInset(
                      child: child ?? const SizedBox.shrink(),
                    ),
            ),
          ),
        ),
      ),
      home: AppShell(client: widget.client, library: widget.library),
    );
  }
}
