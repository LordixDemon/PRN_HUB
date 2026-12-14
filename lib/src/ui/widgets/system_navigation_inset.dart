import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/native_platform.dart';

class SystemNavigationInset extends StatelessWidget {
  const SystemNavigationInset({
    required this.child,
    this.usesOnScreenButtons,
    super.key,
  });

  final Widget child;
  final bool? usesOnScreenButtons;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final bottomInset = mediaQuery.padding.bottom;
    final shouldShow =
        (usesOnScreenButtons ?? SystemNavigation.usesOnScreenButtons) &&
        bottomInset > 0;

    if (!shouldShow) return child;

    return Column(
      children: [
        Expanded(
          child: MediaQuery(
            data: mediaQuery.removePadding(removeBottom: true),
            child: child,
          ),
        ),
        ColoredBox(
          key: const ValueKey('system-navigation-button-panel'),
          color: AppColors.graphite,
          child: SizedBox(width: double.infinity, height: bottomInset),
        ),
      ],
    );
  }
}
