import 'package:flutter/material.dart';

import 'core/app_theme.dart';
import 'data/local_library.dart';
import 'data/pornhub_client.dart';
import 'ui/app_shell.dart';
import 'ui/widgets/system_navigation_inset.dart';

class PrnHubApp extends StatefulWidget {
  const PrnHubApp({required this.client, required this.library, super.key});

  final PornhubClient client;
  final LocalLibrary library;

  @override
  State<PrnHubApp> createState() => _PrnHubAppState();
}

class _PrnHubAppState extends State<PrnHubApp> {
  @override
  void dispose() {
    widget.client.close();
    widget.library.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PRN Hub',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      builder: (context, child) =>
          SystemNavigationInset(child: child ?? const SizedBox.shrink()),
      home: AppShell(client: widget.client, library: widget.library),
    );
  }
}
