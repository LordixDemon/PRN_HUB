import 'package:material_ui/material_ui.dart';

class AppDestination {
  const AppDestination({
    required this.label,
    required this.icon,
    IconData? selectedIcon,
  }) : selectedIcon = selectedIcon ?? icon;

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const appDestinations = <AppDestination>[
  AppDestination(
    label: 'Главная',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
  ),
  AppDestination(
    label: 'Категории',
    icon: Icons.grid_view_outlined,
    selectedIcon: Icons.grid_view_rounded,
  ),
  AppDestination(
    label: 'Shorts',
    icon: Icons.video_collection_outlined,
    selectedIcon: Icons.video_collection_rounded,
  ),
  AppDestination(
    label: 'Поиск',
    icon: Icons.search_rounded,
    selectedIcon: Icons.manage_search_rounded,
  ),
  AppDestination(
    label: 'Моё',
    icon: Icons.bookmark_outline_rounded,
    selectedIcon: Icons.bookmark_rounded,
  ),
];
