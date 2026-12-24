import 'package:flutter/material.dart';

import 'ui/studio_screen.dart';
import 'ui/theme.dart';

/// On desktop the first argument is a file to open.
void main(List<String> arguments) =>
    runApp(AsciiStudioApp(openPath: arguments.firstOrNull));

class AsciiStudioApp extends StatelessWidget {
  const AsciiStudioApp({super.key, this.openPath});

  final String? openPath;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ASCII Studio',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: StudioScreen(openPath: openPath),
    );
  }
}
