import 'package:flutter/material.dart';

import '../core/config/app_config.dart';

/// Root widget. Shows a placeholder launch screen until features are added.
class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1F4E79)),
      home: const Scaffold(
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.construction, size: 64),
                SizedBox(height: 16),
                Text(AppConfig.appName),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
