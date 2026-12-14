import 'package:material_ui/material_ui.dart';

import 'app_destinations.dart';

class AppNavigationBar extends StatelessWidget {
  const AppNavigationBar({
    required this.selectedIndex,
    required this.onDestinationSelected,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final theme = NavigationBarTheme.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: theme.backgroundColor ?? colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: theme.height ?? 72,
          child: Row(
            children: [
              for (var index = 0; index < appDestinations.length; index++)
                Expanded(
                  child: _NavItem(
                    destination: appDestinations[index],
                    selected: selectedIndex == index,
                    onTap: () => onDestinationSelected(index),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final AppDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = NavigationBarTheme.of(context);
    final states = selected
        ? const <WidgetState>{WidgetState.selected}
        : const <WidgetState>{};
    final color =
        theme.iconTheme?.resolve(states)?.color ??
        (selected
            ? Theme.of(context).colorScheme.onSecondaryContainer
            : Theme.of(context).colorScheme.onSurfaceVariant);

    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                color: selected
                    ? theme.indicatorColor ??
                          Theme.of(context).colorScheme.secondaryContainer
                    : Colors.transparent,
                shape: theme.indicatorShape ?? const StadiumBorder(),
              ),
              child: SizedBox(
                width: 56,
                height: 32,
                child: Icon(
                  selected ? destination.selectedIcon : destination.icon,
                  color: color,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: SizedBox(
                height: 16,
                width: double.infinity,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      softWrap: false,
                      style:
                          theme.labelTextStyle?.resolve(states) ??
                          Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
