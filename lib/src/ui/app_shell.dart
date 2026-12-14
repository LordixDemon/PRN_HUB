import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/tv_mode.dart';
import '../data/local_library.dart';
import '../data/pornhub_client.dart';
import 'screens/browse_screens.dart';
import 'screens/shorts_screen.dart';
import 'widgets/app_destinations.dart';
import 'widgets/app_navigation_bar.dart';
import 'widgets/tv_navigation_rail.dart';

class AppShell extends StatefulWidget {
  const AppShell({required this.client, required this.library, super.key});

  final PornhubClient client;
  final LocalLibrary library;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  var _index = 0;
  final _createdPages = <int>{0};
  var _menuHasFocus = true;
  final _shortsPlayerFocus = FocusNode(debugLabel: 'Video surface');
  final _settingsFocus = FocusNode(debugLabel: 'TV settings');
  final _menuNodes = List.generate(
    appDestinations.length,
    (i) => FocusNode(debugLabel: 'TV menu $i'),
  );
  final _pageScopes = List.generate(
    appDestinations.length,
    (i) => FocusScopeNode(
      debugLabel: 'Page $i',
      directionalTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
    ),
  );

  @override
  void initState() {
    super.initState();
    // Handle → on the focused menu item itself. Parent Focus.onKeyEvent is not
    // always reached for Android DPAD events once Shortcuts directional focus runs.
    for (final node in _menuNodes) {
      node.onKeyEvent = (focused, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          _enterContent();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      };
    }
  }

  @override
  void dispose() {
    _shortsPlayerFocus.dispose();
    _settingsFocus.dispose();
    for (final node in _menuNodes) {
      node.dispose();
    }
    for (final node in _pageScopes) {
      node.dispose();
    }
    super.dispose();
  }

  void _enterContent() {
    void focusPage() {
      if (!mounted) return;
      if (_index == 2) {
        if (_shortsPlayerFocus.canRequestFocus) {
          _shortsPlayerFocus.requestFocus();
          if (_shortsPlayerFocus.hasPrimaryFocus ||
              _shortsPlayerFocus.hasFocus) {
            return;
          }
        }
      }
      final scope = _pageScopes[_index];
      final current = scope.focusedChild;
      if (current != null) {
        current.requestFocus();
        return;
      }
      for (final node in scope.traversalDescendants) {
        if (node.canRequestFocus && !node.skipTraversal) {
          node.requestFocus();
          return;
        }
      }
      scope.nextFocus();
    }

    // Apply immediately — Android DPAD often does not schedule a frame by
    // itself, so a post-frame-only move never becomes visible.
    focusPage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_menuHasFocus) focusPage();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  late final Widget _home = HomeScreen(
    client: widget.client,
    library: widget.library,
  );
  late final Widget _categories = CategoriesScreen(
    client: widget.client,
    library: widget.library,
  );
  late final Widget _search = SearchScreen(
    client: widget.client,
    library: widget.library,
  );
  late final Widget _library = LibraryScreen(
    client: widget.client,
    library: widget.library,
  );

  void _selectDestination(int value, {bool enterContent = false}) {
    if (_index != value) {
      setState(() {
        _index = value;
        _createdPages.add(value);
      });
    }
    if (enterContent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _enterContent();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvMode.of(context);
    final pages = <Widget Function()>[
      () => _home,
      () => _categories,
      () => ShortsScreen(
        key: const ValueKey('shorts-screen'),
        client: widget.client,
        library: widget.library,
        active: _index == 2,
        playerFocusNode: _shortsPlayerFocus,
      ),
      () => _search,
      () => _library,
    ];
    final content = IndexedStack(
      index: _index,
      children: [
        for (var i = 0; i < pages.length; i++)
          ExcludeFocus(
            excluding: _index != i,
            child: TickerMode(
              enabled: _index == i,
              child: FocusScope(
                node: _pageScopes[i],
                child: (!tv && i != 2) || _createdPages.contains(i)
                    ? pages[i]()
                    : const SizedBox.shrink(),
              ),
            ),
          ),
      ],
    );
    return PopScope<Object?>(
      canPop: _index == 0 && (!tv || _menuHasFocus),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (tv && !_menuHasFocus) {
          _menuNodes[_index].requestFocus();
        } else {
          _selectDestination(0);
          if (tv) _menuNodes[0].requestFocus();
        }
      },
      child: Scaffold(
        body: TvOverscan(
          child: tv
              ? Row(
                  children: [
                    TvNavigationRail(
                      selectedIndex: _index,
                      focusNodes: _menuNodes,
                      onDestinationSelected: (value) =>
                          _selectDestination(value, enterContent: true),
                      onEnterContent: _enterContent,
                      settingsFocusNode: _settingsFocus,
                      onSettings: () =>
                          showAppSettings(context, widget.library),
                      onFocusChange: (value) {
                        if (mounted && _menuHasFocus != value) {
                          setState(() => _menuHasFocus = value);
                        }
                      },
                    ),
                    Expanded(child: content),
                  ],
                )
              : content,
        ),
        bottomNavigationBar: tv
            ? null
            : AppNavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _selectDestination,
              ),
      ),
    );
  }
}
