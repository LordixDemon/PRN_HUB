import 'package:material_ui/material_ui.dart';

class PlaybackRouteObserver extends RouteObserver<PageRoute<dynamic>> {
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    // Replacement transitions keep the old page mounted briefly. Pause it
    // before the next video starts, just as when another page covers it.
    if (newRoute != null && oldRoute != null) {
      super.didPush(newRoute, oldRoute);
    }
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

/// Each app owns its observer so players can pause beneath another page.
class PlaybackNavigation extends InheritedWidget {
  const PlaybackNavigation({
    required this.observer,
    required super.child,
    super.key,
  });

  final RouteObserver<PageRoute<dynamic>> observer;

  static RouteObserver<PageRoute<dynamic>>? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PlaybackNavigation>()
      ?.observer;

  @override
  bool updateShouldNotify(PlaybackNavigation oldWidget) =>
      observer != oldWidget.observer;
}
