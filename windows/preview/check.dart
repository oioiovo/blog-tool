import 'dart:io';

import '../../lib/src/windows_renderer.dart';

// Exercise the same Dart transport and native WebView2 process used by the app.
Future<void> main(List<String> args) async {
  final renderer = WindowsRenderer(args.single);
  final light = renderer.render('flowchart LR\nA[中文] --> B');
  final dark = renderer.render(
    'sequenceDiagram\nAlice->>Bob: Hello',
    dark: true,
  );
  await File('light.png').writeAsBytes(await light);
  await File('dark.png').writeAsBytes(await dark);
  try {
    await renderer.render('flowchart LR\nA --> [');
    throw StateError('Malformed diagram unexpectedly rendered');
  } on FormatException catch (e) {
    print('Invalid chart rejected: ${e.message.toString().split('\n').first}');
  }
  await File(
    'recovered.png',
  ).writeAsBytes(await renderer.render('flowchart TB\nFirst --> Second'));
}
