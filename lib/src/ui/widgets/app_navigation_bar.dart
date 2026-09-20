import 'package:flutter/material.dart';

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
    final backgroundColor =
        theme.backgroundColor ?? colorScheme.surfaceContainer;

    return Material(
      color: backgroundColor,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: theme.height ?? 72,
          child: Row(
            children: [
              for (var index = 0; index < _destinations.length; index++)
                Expanded(
                  child: _NavigationItem(
                    destination: _destinations[index],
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

const _destinations = <_AppDestination>[
  _AppDestination(
    label: 'Главная',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
  ),
  _AppDestination(
    label: 'Категории',
    icon: Icons.grid_view_outlined,
    selectedIcon: Icons.grid_view_rounded,
  ),
  _AppDestination(
    label: 'Shorts',
    icon: Icons.video_collection_outlined,
    selectedIcon: Icons.video_collection_rounded,
  ),
  _AppDestination(
    label: 'Поиск',
    icon: Icons.search_rounded,
    selectedIcon: Icons.manage_search_rounded,
  ),
  _AppDestination(
    label: 'Моё',
    icon: Icons.bookmark_outline_rounded,
    selectedIcon: Icons.bookmark_rounded,
  ),
];

class _AppDestination {
  const _AppDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _NavigationItem extends StatelessWidget {
  const _NavigationItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _AppDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = NavigationBarTheme.of(context);
    final states = selected
        ? const <WidgetState>{WidgetState.selected}
        : const <WidgetState>{};
    final iconTheme =
        theme.iconTheme?.resolve(states) ??
        IconThemeData(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final labelStyle =
        theme.labelTextStyle?.resolve(states) ??
        Theme.of(context).textTheme.labelSmall;
    final indicatorColor = selected
        ? theme.indicatorColor ??
              Theme.of(context).colorScheme.secondaryContainer
        : Colors.transparent;
    final animationDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);

    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: Tooltip(
        message: destination.label,
        child: InkWell(
          onTap: onTap,
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: animationDuration,
                  curve: Curves.easeOutCubic,
                  width: 56,
                  height: 32,
                  decoration: ShapeDecoration(
                    color: indicatorColor,
                    shape: theme.indicatorShape ?? const StadiumBorder(),
                  ),
                  alignment: Alignment.center,
                  child: IconTheme(
                    data: iconTheme,
                    child: Icon(
                      selected ? destination.selectedIcon : destination.icon,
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
                      alignment: Alignment.center,
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: Text(
                          destination.label,
                          maxLines: 1,
                          softWrap: false,
                          style: labelStyle,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
