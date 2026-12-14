import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import 'app_destinations.dart';
import 'tv_focus.dart';

class TvNavigationRail extends StatelessWidget {
  const TvNavigationRail({
    required this.selectedIndex,
    required this.focusNodes,
    required this.onDestinationSelected,
    required this.onEnterContent,
    required this.onFocusChange,
    this.onSettings,
    this.settingsFocusNode,
    super.key,
  });

  final int selectedIndex;
  final List<FocusNode> focusNodes;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onEnterContent;
  final ValueChanged<bool> onFocusChange;

  /// Opens app info and local data from the bottom of the rail.
  final VoidCallback? onSettings;
  final FocusNode? settingsFocusNode;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onFocusChange: (focused) {
      // ← from content picks the geometrically nearest item, e.g. «Главная»
      // from the search bar. Land on the open section instead, as Back does.
      if (focused) {
        final selected = focusNodes[selectedIndex];
        if (!selected.hasPrimaryFocus) selected.requestFocus();
      }
      onFocusChange(focused);
    },
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.arrowRight) {
        onEnterContent();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: SizedBox(
      width: 196,
      child: Padding(
        padding: const EdgeInsets.only(right: 20),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(right: BorderSide(color: AppColors.line)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 8, 12, 20),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'PRN ',
                        style: TextStyle(color: AppColors.paper),
                      ),
                      TextSpan(
                        text: 'HUB',
                        style: TextStyle(color: AppColors.orange),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                  ),
                  maxLines: 1,
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(right: 12),
                  children: [
                    for (var i = 0; i < appDestinations.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TvFocusFrame(
                          child: Semantics(
                            selected: selectedIndex == i,
                            child: Material(
                              color: selectedIndex == i
                                  ? AppColors.raised
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                key: ValueKey('tv-destination-$i'),
                                focusNode: focusNodes[i],
                                autofocus: i == 0,
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => onDestinationSelected(i),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        selectedIndex == i
                                            ? appDestinations[i].selectedIcon
                                            : appDestinations[i].icon,
                                        size: 24,
                                        color: selectedIndex == i
                                            ? AppColors.orange
                                            : AppColors.smoke,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          appDestinations[i].label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: selectedIndex == i
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            color: selectedIndex == i
                                                ? AppColors.paper
                                                : AppColors.smoke,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (onSettings != null)
                Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 4),
                  child: TvFocusFrame(
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        key: const ValueKey('tv-settings'),
                        focusNode: settingsFocusNode,
                        borderRadius: BorderRadius.circular(14),
                        onTap: onSettings,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.settings_outlined,
                                size: 22,
                                color: AppColors.smoke,
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Настройки',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.smoke,
                                  ),
                                ),
                              ),
                            ],
                          ),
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
