import 'package:material_ui/material_ui.dart';

/// Explicit device capability; a large phone/tablet is not a television.
class TvMode extends InheritedWidget {
  const TvMode({required this.enabled, required super.child, super.key});

  final bool enabled;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TvMode>()?.enabled ?? false;

  @override
  bool updateShouldNotify(TvMode oldWidget) => enabled != oldWidget.enabled;
}

/// Keeps chrome inside the TV overscan zone without letterboxing fullscreen video.
class TvOverscan extends StatelessWidget {
  const TvOverscan({required this.child, super.key});

  final Widget child;

  static const inset = EdgeInsets.all(24);

  @override
  Widget build(BuildContext context) {
    if (!TvMode.of(context)) return child;
    return SafeArea(minimum: inset, child: child);
  }
}
