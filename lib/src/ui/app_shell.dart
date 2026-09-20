import 'package:flutter/material.dart';

import '../data/local_library.dart';
import '../data/pornhub_client.dart';
import 'screens/browse_screens.dart';
import 'screens/shorts_screen.dart';
import 'widgets/app_navigation_bar.dart';

class AppShell extends StatefulWidget {
  const AppShell({required this.client, required this.library, super.key});

  final PornhubClient client;
  final LocalLibrary library;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  var _index = 0;
  var _shortsCreated = false;

  late final Widget _home = HomeScreen(
    client: widget.client,
    library: widget.library,
  );
  late final Widget _categories = CategoriesScreen(
    client: widget.client,
    library: widget.library,
    onNavigate: _selectDestination,
  );
  late final Widget _search = SearchScreen(
    client: widget.client,
    library: widget.library,
  );
  late final Widget _library = LibraryScreen(
    client: widget.client,
    library: widget.library,
  );

  void _selectDestination(int value) {
    if (_index != value) {
      setState(() {
        _index = value;
        if (value == 2) _shortsCreated = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index != 0) setState(() => _index = 0);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [
            _home,
            _categories,
            _shortsCreated
                ? ShortsScreen(
                    key: const ValueKey('shorts-screen'),
                    client: widget.client,
                    library: widget.library,
                    active: _index == 2,
                  )
                : const SizedBox.shrink(),
            _search,
            _library,
          ],
        ),
        bottomNavigationBar: AppNavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _selectDestination,
        ),
      ),
    );
  }
}
