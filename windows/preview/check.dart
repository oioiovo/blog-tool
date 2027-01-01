import 'dart:convert';
import 'dart:io';

import '../../lib/src/windows_renderer.dart';

// Exercise the same Dart transport and native WebView2 process used by the app.
Future<void> main(List<String> args) async {
  final renderer = WindowsRenderer(args.single);
  try {
    final light = renderer.render('flowchart LR\nA[中文] --> B');
    final dark = renderer.render(
      'sequenceDiagram\nAlice->>Bob: Hello',
      dark: true,
    );
    final svg = renderer.render(
      base64Encode(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" width="120" height="60"><rect width="60" height="60" fill="red"/><rect x="60" width="60" height="60" fill="blue"/></svg>',
        ),
      ),
      svg: true,
    );
    await File('light.png').writeAsBytes(await light);
    await File('dark.png').writeAsBytes(await dark);
    await File('svg.png').writeAsBytes(await svg);
    try {
      await renderer.render('flowchart LR\nA --> [');
      throw StateError('Malformed diagram unexpectedly rendered');
    } on FormatException catch (e) {
      print(
        'Invalid chart rejected: ${e.message.toString().split('\\n').first}',
      );
    }
    await File(
      'recovered.png',
    ).writeAsBytes(await renderer.render('flowchart TB\nFirst --> Second'));
  } finally {
    renderer.close();
  }
}
